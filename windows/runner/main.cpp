#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <propkey.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr wchar_t kAppUserModelId[] = L"com.beatboss.app";

// Registers an explicit AppUserModelID and HKCU DisplayName/IconUri so Windows
// SMTC (volume flyout / media controls) shows "BeatBoss" instead of "Unknown app".
void RegisterWindowsAppIdentity() {
  ::SetCurrentProcessExplicitAppUserModelID(kAppUserModelId);

  wchar_t exe_path[MAX_PATH] = {};
  const DWORD len = ::GetModuleFileNameW(nullptr, exe_path, MAX_PATH);

  HKEY key = nullptr;
  const LONG status = ::RegCreateKeyExW(
      HKEY_CURRENT_USER,
      L"Software\\Classes\\AppUserModelId\\com.beatboss.app",
      0,
      nullptr,
      REG_OPTION_NON_VOLATILE,
      KEY_SET_VALUE,
      nullptr,
      &key,
      nullptr);
  if (status == ERROR_SUCCESS && key != nullptr) {
    constexpr wchar_t kDisplayName[] = L"BeatBoss";
    ::RegSetValueExW(
        key,
        L"DisplayName",
        0,
        REG_SZ,
        reinterpret_cast<const BYTE*>(kDisplayName),
        static_cast<DWORD>(sizeof(kDisplayName)));
    if (len > 0 && len < MAX_PATH) {
      std::wstring icon_uri = std::wstring(exe_path) + L",0";
      ::RegSetValueExW(
          key,
          L"IconUri",
          0,
          REG_SZ,
          reinterpret_cast<const BYTE*>(icon_uri.c_str()),
          static_cast<DWORD>((icon_uri.size() + 1) * sizeof(wchar_t)));
    }
    constexpr wchar_t kBgColor[] = L"0";
    ::RegSetValueExW(
        key,
        L"IconBackgroundColor",
        0,
        REG_SZ,
        reinterpret_cast<const BYTE*>(kBgColor),
        static_cast<DWORD>(sizeof(kBgColor)));
    ::RegCloseKey(key);
  }

  // Windows 11 SMTC also resolves unpackaged Win32 app names from a Start Menu
  // shortcut carrying System.AppUserModel.ID.
  if (len > 0 && len < MAX_PATH) {
    PWSTR programs_path = nullptr;
    if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_Programs, 0, nullptr,
                                         &programs_path)) &&
        programs_path != nullptr) {
      std::wstring shortcut_path =
          std::wstring(programs_path) + L"\\BeatBoss.lnk";
      ::CoTaskMemFree(programs_path);

      IShellLinkW* shell_link = nullptr;
      if (SUCCEEDED(::CoCreateInstance(CLSID_ShellLink, nullptr,
                                       CLSCTX_INPROC_SERVER, IID_IShellLinkW,
                                       reinterpret_cast<void**>(&shell_link))) &&
          shell_link != nullptr) {
        shell_link->SetPath(exe_path);
        shell_link->SetIconLocation(exe_path, 0);

        IPropertyStore* prop_store = nullptr;
        if (SUCCEEDED(shell_link->QueryInterface(
                IID_IPropertyStore, reinterpret_cast<void**>(&prop_store))) &&
            prop_store != nullptr) {
          PROPVARIANT pv;
          ::PropVariantInit(&pv);
          pv.vt = VT_LPWSTR;
          pv.pwszVal = const_cast<LPWSTR>(kAppUserModelId);
          prop_store->SetValue(PKEY_AppUserModel_ID, pv);
          prop_store->Commit();
          prop_store->Release();
        }

        IPersistFile* persist_file = nullptr;
        if (SUCCEEDED(shell_link->QueryInterface(
                IID_IPersistFile, reinterpret_cast<void**>(&persist_file))) &&
            persist_file != nullptr) {
          persist_file->Save(shortcut_path.c_str(), TRUE);
          persist_file->Release();
        }
        shell_link->Release();
      }
    }
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  RegisterWindowsAppIdentity();

  flutter::DartProject project(L"data");

  // Disable Impeller on Windows to avoid ANGLE EGL_CONTEXT_LOST crashes in
  // gpu_surface_gl_impeller when resizing windows or rendering video textures.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"BeatBoss", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
