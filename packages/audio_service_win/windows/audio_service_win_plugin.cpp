#include "audio_service_win_plugin.h"

// This must be included before many other Windows headers.
#include <windows.h>

// For getPlatformVersion; remove unless needed for your plugin implementation.
#include <VersionHelpers.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <shcore.h>
#include <shlwapi.h>

#include <winrt/Windows.Media.h>
#include <winrt/Windows.Media.Playback.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/base.h>

#include <algorithm>
#include <cctype>
#include <memory>
#include <sstream>
#include <iostream>
#include <vector>

static winrt::Windows::Media::Playback::MediaPlayer mediaPlayer{nullptr};
static winrt::Windows::Media::SystemMediaTransportControls smtc{nullptr};
static winrt::Windows::Media::SystemMediaTransportControlsDisplayUpdater updater{nullptr};
static winrt::Windows::Storage::Streams::IRandomAccessStream currentThumbnailStream{nullptr};
static std::unique_ptr<flutter::MethodChannel<>> channel;
static std::string appId;

namespace {

std::string UrlDecodeUtf8(const std::string& input) {
  std::string out;
  out.reserve(input.size());
  for (size_t i = 0; i < input.size(); ++i) {
    if (input[i] == '%' && i + 2 < input.size() &&
        std::isxdigit(static_cast<unsigned char>(input[i + 1])) &&
        std::isxdigit(static_cast<unsigned char>(input[i + 2]))) {
      const int val = std::stoi(input.substr(i + 1, 2), nullptr, 16);
      out.push_back(static_cast<char>(val));
      i += 2;
    } else {
      out.push_back(input[i]);
    }
  }
  return out;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int needed = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return {};
  std::wstring wide(needed, L'\0');
  ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(), needed);
  return wide;
}

bool TryCreateThumbnailFromLocalFile(
    const std::string& artUri,
    winrt::Windows::Storage::Streams::RandomAccessStreamReference& outRef) {
  std::string path = artUri;
  if (path.rfind("file:///", 0) == 0) {
    path = path.substr(8);
  } else if (path.rfind("file://", 0) == 0) {
    path = path.substr(7);
  } else if (path.find("://") != std::string::npos) {
    return false;
  }

  path = UrlDecodeUtf8(path);
  std::replace(path.begin(), path.end(), '/', '\\');
  const std::wstring wpath = Utf8ToWide(path);
  if (wpath.empty()) return false;

  HANDLE file = ::CreateFileW(
      wpath.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;

  LARGE_INTEGER fileSize{};
  if (!::GetFileSizeEx(file, &fileSize) || fileSize.QuadPart <= 0 ||
      fileSize.QuadPart > 16 * 1024 * 1024) {
    ::CloseHandle(file);
    return false;
  }

  std::vector<uint8_t> bytes(static_cast<size_t>(fileSize.QuadPart));
  DWORD totalRead = 0;
  while (totalRead < bytes.size()) {
    DWORD chunk = 0;
    if (!::ReadFile(file, bytes.data() + totalRead,
                    static_cast<DWORD>(bytes.size() - totalRead), &chunk, nullptr) ||
        chunk == 0) {
      break;
    }
    totalRead += chunk;
  }
  ::CloseHandle(file);
  if (totalRead != bytes.size()) return false;

  winrt::com_ptr<IStream> memStream;
  memStream.attach(::SHCreateMemStream(bytes.data(), static_cast<UINT>(bytes.size())));
  if (!memStream) return false;

  winrt::Windows::Storage::Streams::IRandomAccessStream ras{nullptr};
  const HRESULT hr = ::CreateRandomAccessStreamOverStream(
      memStream.get(),
      BSOS_DEFAULT,
      winrt::guid_of<winrt::Windows::Storage::Streams::IRandomAccessStream>(),
      winrt::put_abi(ras));
  if (FAILED(hr) || !ras) return false;

  currentThumbnailStream = ras;
  outRef = winrt::Windows::Storage::Streams::RandomAccessStreamReference::CreateFromStream(ras);
  return true;
}

}  // namespace

namespace audio_service_win
{

  // static
  void AudioServiceWinPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarWindows *registrar)
  {
    channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        registrar->messenger(), "audio_service_win",
        &flutter::StandardMethodCodec::GetInstance());

    auto plugin = std::make_unique<AudioServiceWinPlugin>();

    channel->SetMethodCallHandler(
        [plugin_pointer = plugin.get()](const auto &call, auto result)
        {
          plugin_pointer->HandleMethodCall(call, std::move(result));
        });

    registrar->AddPlugin(std::move(plugin));
  }

  AudioServiceWinPlugin::AudioServiceWinPlugin() {}

  AudioServiceWinPlugin::~AudioServiceWinPlugin() {}

  // Function to setup System Media Transport Controls (SMTC)
  static void SetupSMTC()
  {
    if (mediaPlayer == nullptr)
    {
      mediaPlayer = winrt::Windows::Media::Playback::MediaPlayer();
      smtc = mediaPlayer.SystemMediaTransportControls();
      updater = smtc.DisplayUpdater();
      updater.AppMediaId(winrt::to_hstring(appId));

      smtc.IsPlayEnabled(true);
      smtc.IsPauseEnabled(true);
      smtc.IsNextEnabled(true);
      smtc.IsPreviousEnabled(true);
      smtc.IsEnabled(false); // Keep disabled until setMediaItem

      std::cout << "SMTC initialized with appid: " << appId << std::endl;

      smtc.ButtonPressed([](auto const &, winrt::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs const &args)
        {
          std::string* method = new std::string;
          switch (args.Button()) {
          case winrt::Windows::Media::SystemMediaTransportControlsButton::Play:
            *method = "play";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::Pause:
            *method = "pause";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::Next:
            *method = "next";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::Previous:
            *method = "previous";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::Stop:
            *method = "stop";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::FastForward:
            *method = "fastForward";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::Rewind:
            *method = "rewind";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::Record:
            *method = "record";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::ChannelUp:
            *method = "channelUp";
            break;
          case winrt::Windows::Media::SystemMediaTransportControlsButton::ChannelDown:
            *method = "channelDown";
            break;
          default:
            *method = "other";
            break;
          }
          channel->InvokeMethod(
            "onSMTCButtonPressed",
            std::make_unique<flutter::EncodableValue>(*method)
          );
          delete method; // Clean up the dynamically allocated string
        });
    }
  }

} // namespace audio_service_win

namespace audio_service_win
{

void AudioServiceWinPlugin::HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue> &method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result)
  {

    // Initialize System Media Transport Controls (SMTC) but do NOT enable or update notification yet
    if (method_call.method_name().compare("initializeSMTC") == 0)
    {
      std::cout << "Starting SMTC..." << std::endl;

      // Extract the appid argument from the method call
      const auto *arguments = std::get_if<flutter::EncodableMap>(method_call.arguments());
      if (arguments && arguments->find(flutter::EncodableValue("appid")) != arguments->end())
      {
        appId = std::get<std::string>(arguments->at(flutter::EncodableValue("appid")));

        
        result->Success();
      }
      else
      {
        result->Error("InvalidArguments", "appid is required");
      }
    }

    // Set/Update new Media metadata
    else if (method_call.method_name().compare("setMediaItem") == 0)
    {
      const auto *arguments = std::get_if<flutter::EncodableMap>(method_call.arguments());
      if (arguments && arguments->find(flutter::EncodableValue("title")) != arguments->end() &&
          arguments->find(flutter::EncodableValue("artist")) != arguments->end() &&
          arguments->find(flutter::EncodableValue("album")) != arguments->end())
      {
        auto title = std::get<std::string>(arguments->at(flutter::EncodableValue("title")));
        auto artist = std::get<std::string>(arguments->at(flutter::EncodableValue("artist")));
        auto album = std::get<std::string>(arguments->at(flutter::EncodableValue("album")));

        // Ensure SMTC is initialized
        if (!smtc)
        {
          SetupSMTC();
        }

        std::string artUri;
        if (arguments->find(flutter::EncodableValue("artUri")) != arguments->end())
        {
          const auto& artUriValue = arguments->at(flutter::EncodableValue("artUri"));
          if (!artUriValue.IsNull() && std::holds_alternative<std::string>(artUriValue))
          {
            artUri = std::get<std::string>(artUriValue);
          }
        }

        if (updater)
        {
          smtc.IsEnabled(true);
          updater.ClearAll();
          updater.Type(winrt::Windows::Media::MediaPlaybackType::Music);
          updater.MusicProperties().Title(winrt::to_hstring(title));
          updater.MusicProperties().Artist(winrt::to_hstring(artist));
          updater.MusicProperties().AlbumTitle(winrt::to_hstring(album));

          currentThumbnailStream = nullptr;
          if (!artUri.empty())
          {
            try
            {
              winrt::Windows::Storage::Streams::RandomAccessStreamReference thumbRef{nullptr};
              if (!TryCreateThumbnailFromLocalFile(artUri, thumbRef))
              {
                winrt::Windows::Foundation::Uri uri(winrt::to_hstring(artUri));
                thumbRef = winrt::Windows::Storage::Streams::RandomAccessStreamReference::CreateFromUri(uri);
              }
              if (thumbRef)
              {
                updater.Thumbnail(thumbRef);
              }
            }
            catch (...)
            {
              // If thumbnail fails, continue without it
              std::cerr << "Failed to set thumbnail in Notification: " << artUri << std::endl;
            }
          }
          updater.Update();
        }
        result->Success();
      }
      else
      {
        result->Error("InvalidArguments", "title, artist, and album are required");
      }
    }


    // Update State
    else if (method_call.method_name().compare("updateState") == 0)
    {
      const auto *arguments = std::get_if<flutter::EncodableMap>(method_call.arguments());
      if (arguments && arguments->find(flutter::EncodableValue("state")) != arguments->end())
      {
        int32_t state = std::get<int32_t>(arguments->at(flutter::EncodableValue("state")));
        if (smtc)
        {
          smtc.IsEnabled(true);
          switch (state)
          {
          case 0: // Playing
            smtc.PlaybackStatus(winrt::Windows::Media::MediaPlaybackStatus::Playing);
            break;
          case 1: // Paused
            smtc.PlaybackStatus(winrt::Windows::Media::MediaPlaybackStatus::Paused);
            break;
          case 2: // Stopped
            smtc.PlaybackStatus(winrt::Windows::Media::MediaPlaybackStatus::Stopped);
            smtc.IsEnabled(false);
            currentThumbnailStream = nullptr;
            updater.ClearAll();
            updater.Update();
            break;
          default:
            result->Error("InvalidArguments", "Invalid playback state");
            return;
          }
        }
        result->Success();
      }
      else
      {
        result->Error("InvalidArguments", "state is required");
      }
    }

    else
    {
      result->NotImplemented();
    }
  }

} // namespace audio_service_win
