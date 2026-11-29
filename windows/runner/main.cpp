#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shobjidl.h>
#include <windows.h>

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
      ::RegSetValueExW(
          key,
          L"IconUri",
          0,
          REG_SZ,
          reinterpret_cast<const BYTE*>(exe_path),
          static_cast<DWORD>((len + 1) * sizeof(wchar_t)));
    }
    ::RegCloseKey(key);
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
