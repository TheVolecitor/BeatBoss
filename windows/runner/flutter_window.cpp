#include "flutter_window.h"

#include <d3d11.h>
#include <optional>
#include <string>

#include <windows_gpu_recovery/gpu_recovery_message.h>

#include "flutter/generated_plugin_registrant.h"

namespace {

void WriteGpuRecoveryMarker() {
  wchar_t exe_path[MAX_PATH] = {};
  const DWORD len = ::GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) return;
  std::wstring path(exe_path, len);
  const size_t slash = path.find_last_of(L"\\/");
  if (slash == std::wstring::npos) return;
  const std::wstring marker_path =
      path.substr(0, slash + 1) + L"gpu_recovery.marker";
  HANDLE file = ::CreateFileW(marker_path.c_str(), GENERIC_WRITE, 0, nullptr,
                              CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file != INVALID_HANDLE_VALUE) {
    ::CloseHandle(file);
  }
}

void WaitForGpuReady() {
  HMODULE d3d11 = ::LoadLibraryW(L"d3d11.dll");
  if (!d3d11) {
    ::Sleep(2000);
    return;
  }
  using PFN_D3D11CreateDevice = HRESULT(WINAPI*)(
      void*, D3D_DRIVER_TYPE, HMODULE, UINT, const D3D_FEATURE_LEVEL*, UINT,
      UINT, ID3D11Device**, D3D_FEATURE_LEVEL*, ID3D11DeviceContext**);
  auto create_device = reinterpret_cast<PFN_D3D11CreateDevice>(
      ::GetProcAddress(d3d11, "D3D11CreateDevice"));
  if (!create_device) {
    ::FreeLibrary(d3d11);
    ::Sleep(2000);
    return;
  }

  for (int i = 0; i < 50; ++i) {
    ID3D11Device* dev = nullptr;
    ID3D11DeviceContext* ctx = nullptr;
    const HRESULT hr = create_device(
        nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0, nullptr, 0,
        D3D11_SDK_VERSION, &dev, nullptr, &ctx);
    if (SUCCEEDED(hr) && dev != nullptr) {
      if (ctx) ctx->Release();
      dev->Release();
      break;
    }
    ::Sleep(200);
  }
  ::FreeLibrary(d3d11);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Handle GPU device-loss recovery before Flutter's dead message dispatch.
  if (message == WM_GPU_RECOVERY) {
    WriteGpuRecoveryMarker();
    flutter_controller_.reset();
    WaitForGpuReady();

    RECT frame = GetClientArea();
    flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
        frame.right - frame.left, frame.bottom - frame.top, project_);
    if (flutter_controller_->engine() && flutter_controller_->view()) {
      RegisterPlugins(flutter_controller_->engine());
      SetChildContent(flutter_controller_->view()->GetNativeWindow());
      flutter_controller_->ForceRedraw();
    }
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
