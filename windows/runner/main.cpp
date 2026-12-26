#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <dxgi.h>
#include <propkey.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <windows.h>

#include <cstdio>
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

  // Register beatboss:// URL protocol for current user so deep links work in
  // both installed and portable/debug builds.
  if (len > 0 && len < MAX_PATH) {
    HKEY proto_key = nullptr;
    if (::RegCreateKeyExW(
            HKEY_CURRENT_USER, L"Software\\Classes\\beatboss", 0, nullptr,
            REG_OPTION_NON_VOLATILE, KEY_SET_VALUE, nullptr, &proto_key,
            nullptr) == ERROR_SUCCESS &&
        proto_key != nullptr) {
      constexpr wchar_t kProtoDesc[] = L"URL:BeatBoss Protocol";
      constexpr wchar_t kEmpty[] = L"";
      ::RegSetValueExW(proto_key, nullptr, 0, REG_SZ,
                       reinterpret_cast<const BYTE*>(kProtoDesc),
                       sizeof(kProtoDesc));
      ::RegSetValueExW(proto_key, L"URL Protocol", 0, REG_SZ,
                       reinterpret_cast<const BYTE*>(kEmpty), sizeof(kEmpty));
      ::RegCloseKey(proto_key);
    }

    HKEY cmd_key = nullptr;
    if (::RegCreateKeyExW(
            HKEY_CURRENT_USER,
            L"Software\\Classes\\beatboss\\shell\\open\\command", 0, nullptr,
            REG_OPTION_NON_VOLATILE, KEY_SET_VALUE, nullptr, &cmd_key,
            nullptr) == ERROR_SUCCESS &&
        cmd_key != nullptr) {
      const std::wstring cmd = L"\"" + std::wstring(exe_path) + L"\" \"%1\"";
      ::RegSetValueExW(
          cmd_key, nullptr, 0, REG_SZ,
          reinterpret_cast<const BYTE*>(cmd.c_str()),
          static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t)));
      ::RegCloseKey(cmd_key);
    }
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

      if (::GetFileAttributesW(shortcut_path.c_str()) ==
          INVALID_FILE_ATTRIBUTES) {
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
}

LONG WINAPI BeatBossUnhandledExceptionFilter(EXCEPTION_POINTERS* info) {
  if (info != nullptr && info->ExceptionRecord != nullptr) {
    wchar_t local_app_data[MAX_PATH] = {};
    if (SUCCEEDED(::SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0,
                                     local_app_data))) {
      std::wstring dir = std::wstring(local_app_data) + L"\\BeatBoss";
      ::CreateDirectoryW(dir.c_str(), nullptr);
      std::wstring log_path = dir + L"\\native_crash.log";

      HMODULE mod = nullptr;
      wchar_t mod_name[MAX_PATH] = L"unknown";
      DWORD_PTR offset = 0;
      PVOID addr = info->ExceptionRecord->ExceptionAddress;
      if (::GetModuleHandleExW(
              GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                  GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
              reinterpret_cast<LPCWSTR>(addr), &mod) &&
          mod != nullptr) {
        ::GetModuleFileNameW(mod, mod_name, MAX_PATH);
        offset = reinterpret_cast<DWORD_PTR>(addr) -
                 reinterpret_cast<DWORD_PTR>(mod);
      }

      FILE* f = nullptr;
      if (_wfopen_s(&f, log_path.c_str(), L"a, ccs=UTF-8") == 0 && f != nullptr) {
        SYSTEMTIME st;
        ::GetLocalTime(&st);
        fwprintf(f,
                 L"[%04d-%02d-%02d %02d:%02d:%02d] code=0x%08lX addr=0x%p "
                 L"module=%s+0x%llX\n",
                 st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond,
                 info->ExceptionRecord->ExceptionCode, addr, mod_name,
                 static_cast<unsigned long long>(offset));
        fclose(f);
      }
    }
  }
  return EXCEPTION_CONTINUE_SEARCH;
}

bool HasPreviousIntelDriverCrash() {
  wchar_t local_app_data[MAX_PATH] = {};
  if (FAILED(::SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0,
                                local_app_data))) {
    return false;
  }
  std::wstring log_path =
      std::wstring(local_app_data) + L"\\BeatBoss\\native_crash.log";
  FILE* f = nullptr;
  if (_wfopen_s(&f, log_path.c_str(), L"r, ccs=UTF-8") != 0 || f == nullptr) {
    return false;
  }
  wchar_t buf[1024];
  bool found = false;
  while (fgetws(buf, 1024, f) != nullptr) {
    std::wstring line(buf);
    if (line.find(L"igd10") != std::wstring::npos ||
        line.find(L"igxelpicd") != std::wstring::npos ||
        line.find(L"igdumdim") != std::wstring::npos) {
      found = true;
      break;
    }
  }
  fclose(f);
  return found;
}

bool HasIntelArcIntegratedGpu() {
  HMODULE dxgi = ::LoadLibraryW(L"dxgi.dll");
  if (dxgi == nullptr) return false;

  using CreateDXGIFactory1Fn = HRESULT(WINAPI*)(REFIID, void**);
  auto create_factory = reinterpret_cast<CreateDXGIFactory1Fn>(
      ::GetProcAddress(dxgi, "CreateDXGIFactory1"));
  if (create_factory == nullptr) {
    ::FreeLibrary(dxgi);
    return false;
  }

  IDXGIFactory1* factory = nullptr;
  bool match = false;
  if (SUCCEEDED(create_factory(__uuidof(IDXGIFactory1),
                               reinterpret_cast<void**>(&factory))) &&
      factory != nullptr) {
    IDXGIAdapter1* adapter = nullptr;
    for (UINT i = 0; factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND;
         ++i) {
      DXGI_ADAPTER_DESC1 desc = {};
      if (SUCCEEDED(adapter->GetDesc1(&desc))) {
        std::wstring name(desc.Description);
        // Intel integrated GPUs (Arc / UHD / Iris) can crash in igd10iumd64.dll
        // or igd10umt64xe.DLL under ANGLE D3D11.
        if (desc.VendorId == 0x8086 &&
            (name.find(L"Arc") != std::wstring::npos ||
             name.find(L"UHD") != std::wstring::npos ||
             name.find(L"Iris") != std::wstring::npos ||
             name.find(L"140V") != std::wstring::npos ||
             name.find(L"130V") != std::wstring::npos)) {
          match = true;
          adapter->Release();
          break;
        }
      }
      adapter->Release();
    }
    factory->Release();
  }
  ::FreeLibrary(dxgi);
  return match;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Enforce a single running BeatBoss instance on Windows so multiple copies
  // can't pile up in the tray or contend over Hive/cache files.
  HANDLE single_instance_mutex =
      ::CreateMutexW(nullptr, TRUE, L"Local\\BeatBossSingleInstanceMutex");
  if (single_instance_mutex != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing_window =
        ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"BeatBoss");
    if (existing_window != nullptr) {
      ::ShowWindow(existing_window, SW_SHOW);
      if (::IsIconic(existing_window)) {
        ::ShowWindow(existing_window, SW_RESTORE);
      }
      ::SetForegroundWindow(existing_window);
      if (command_line != nullptr &&
          wcsstr(command_line, L"beatboss://") != nullptr) {
        std::wstring cmd(command_line);
        const size_t pos = cmd.find(L"beatboss://");
        if (pos != std::wstring::npos) {
          size_t end = cmd.find_first_of(L" \t\r\n\"", pos);
          std::wstring url =
              (end == std::wstring::npos) ? cmd.substr(pos)
                                          : cmd.substr(pos, end - pos);
          COPYDATASTRUCT cds{};
          cds.dwData = 0x42424C4B;  // 'BBLK'
          cds.cbData = static_cast<DWORD>((url.size() + 1) * sizeof(wchar_t));
          cds.lpData = const_cast<wchar_t*>(url.c_str());
          ::SendMessageW(existing_window, WM_COPYDATA, 0,
                         reinterpret_cast<LPARAM>(&cds));
        }
      }
    }
    ::CloseHandle(single_instance_mutex);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::SetUnhandledExceptionFilter(BeatBossUnhandledExceptionFilter);
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  RegisterWindowsAppIdentity();

  flutter::DartProject project(L"data");

  // Disable Impeller on Windows to avoid ANGLE EGL_CONTEXT_LOST crashes in
  // gpu_surface_gl_impeller when resizing windows or rendering video textures.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  if (HasPreviousIntelDriverCrash() || HasIntelArcIntegratedGpu()) {
    // Flutter Windows ignores --enable-software-rendering; ANGLE honors
    // ANGLE_DEFAULT_PLATFORM=warp to use Microsoft's D3D11 WARP software
    // rasterizer instead of crashing inside Intel's igd10umt64xe.DLL.
    ::SetEnvironmentVariableW(L"ANGLE_DEFAULT_PLATFORM", L"warp");
    std::printf("[BeatBoss] ANGLE_DEFAULT_PLATFORM=warp\n");
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"BeatBoss", origin, size)) {
    if (single_instance_mutex != nullptr) {
      ::ReleaseMutex(single_instance_mutex);
      ::CloseHandle(single_instance_mutex);
    }
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (single_instance_mutex != nullptr) {
    ::ReleaseMutex(single_instance_mutex);
    ::CloseHandle(single_instance_mutex);
  }
  return EXIT_SUCCESS;
}
