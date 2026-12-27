#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN

#include <windows.h>
#include <objbase.h>
#include <gdiplus.h>
#include <shlobj.h>
#include <shellapi.h>
#include <dwmapi.h>

#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <thread>

#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "dwmapi.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")

using namespace Gdiplus;

namespace {

constexpr int kWinW = 640;
constexpr int kWinH = 380;
constexpr float kLeftW = 232.0f;
constexpr UINT WM_INSTALL_DONE = WM_APP + 1;

enum class Stage { Welcome, Installing, Finished, Error };

struct AppState {
  HWND hwnd = nullptr;
  Stage stage = Stage::Welcome;
  bool showEdit = false;
  bool licenseAccepted = true;
  bool desktopShortcut = true;
  bool associateFiles = true;
  bool hoverPrimary = false;
  bool hoverClose = false;
  bool hoverMin = false;
  bool hoverEdit = false;
  bool hoverBrowse = false;
  bool hoverLicenseLink = false;
  float progress = 0.0f;
  std::wstring installDir;
  std::wstring statusText = L"Preparing assets...";
  std::wstring errorText;
  HICON appIcon = nullptr;
  Bitmap* logoPng = nullptr;
  PrivateFontCollection* fontCollection = nullptr;
  float dpiScale = 1.0f;
} g_state;

void LoadMemoryFontResource(PrivateFontCollection* pfc, int resId) {
  if (!pfc) return;
  HRSRC res = ::FindResourceW(nullptr, MAKEINTRESOURCEW(resId), RT_RCDATA);
  if (!res) return;
  HGLOBAL loaded = ::LoadResource(nullptr, res);
  if (!loaded) return;
  DWORD size = ::SizeofResource(nullptr, res);
  const void* data = ::LockResource(loaded);
  if (data && size > 0) {
    pfc->AddMemoryFont(data, static_cast<INT>(size));
  }
}

void EnableDpiAwareness() {
  HMODULE u32 = ::GetModuleHandleW(L"user32.dll");
  if (u32) {
    using SetDpiCtxFn = BOOL(WINAPI*)(HANDLE);
    auto fn = reinterpret_cast<SetDpiCtxFn>(
        ::GetProcAddress(u32, "SetProcessDpiAwarenessContext"));
    if (fn && fn(reinterpret_cast<HANDLE>(-4))) return;
    using SetDpiAwareFn = BOOL(WINAPI*)();
    auto fnOld = reinterpret_cast<SetDpiAwareFn>(
        ::GetProcAddress(u32, "SetProcessDPIAware"));
    if (fnOld) fnOld();
  }
}

float QueryDpiScale(HWND hwnd) {
  HMODULE u32 = ::GetModuleHandleW(L"user32.dll");
  if (u32 && hwnd) {
    using GetDpiForWinFn = UINT(WINAPI*)(HWND);
    auto fn = reinterpret_cast<GetDpiForWinFn>(
        ::GetProcAddress(u32, "GetDpiForWindow"));
    if (fn) {
      UINT dpi = fn(hwnd);
      if (dpi >= 96) return static_cast<float>(dpi) / 96.0f;
    }
  }
  HDC hdc = ::GetDC(nullptr);
  int dpi = hdc ? ::GetDeviceCaps(hdc, LOGPIXELSX) : 96;
  if (hdc) ::ReleaseDC(nullptr, hdc);
  return dpi >= 96 ? static_cast<float>(dpi) / 96.0f : 1.0f;
}

Bitmap* LoadPngResource(int resId) {
  HRSRC res = ::FindResourceW(nullptr, MAKEINTRESOURCEW(resId), RT_RCDATA);
  if (!res) return nullptr;
  HGLOBAL loaded = ::LoadResource(nullptr, res);
  if (!loaded) return nullptr;
  DWORD size = ::SizeofResource(nullptr, res);
  const void* data = ::LockResource(loaded);
  if (!data || size == 0) return nullptr;

  HGLOBAL hMem = ::GlobalAlloc(GMEM_MOVEABLE, size);
  if (!hMem) return nullptr;
  void* dst = ::GlobalLock(hMem);
  if (!dst) {
    ::GlobalFree(hMem);
    return nullptr;
  }
  std::memcpy(dst, data, size);
  ::GlobalUnlock(hMem);

  IStream* stream = nullptr;
  if (FAILED(::CreateStreamOnHGlobal(hMem, TRUE, &stream)) || !stream) {
    ::GlobalFree(hMem);
    return nullptr;
  }
  Bitmap* bmp = Bitmap::FromStream(stream, FALSE);
  stream->Release();
  if (bmp && bmp->GetLastStatus() != Ok) {
    delete bmp;
    return nullptr;
  }
  return bmp;
}

RectF R(float x, float y, float w, float h) { return RectF(x, y, w, h); }

void AddRoundRect(GraphicsPath& path, RectF r, float rad) {
  float d = rad * 2.0f;
  if (d > r.Width) d = r.Width;
  if (d > r.Height) d = r.Height;
  path.AddArc(r.X, r.Y, d, d, 180, 90);
  path.AddArc(r.X + r.Width - d, r.Y, d, d, 270, 90);
  path.AddArc(r.X + r.Width - d, r.Y + r.Height - d, d, d, 0, 90);
  path.AddArc(r.X, r.Y + r.Height - d, d, d, 90, 90);
  path.CloseFigure();
}

void FillRoundRect(Graphics& g, Brush* b, RectF r, float rad) {
  if (rad <= 0.5f) {
    g.FillRectangle(b, r);
    return;
  }
  GraphicsPath p;
  AddRoundRect(p, r, rad);
  g.FillPath(b, &p);
}

std::wstring DefaultInstallDir() {
  wchar_t buf[MAX_PATH] = {};
  if (SUCCEEDED(::SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0, buf))) {
    return std::wstring(buf) + L"\\Programs\\BeatBoss";
  }
  return L"C:\\BeatBoss";
}

bool ExtractAssetsTo(const std::wstring& outPath) {
  HRSRC res = ::FindResourceW(nullptr, MAKEINTRESOURCEW(102), RT_RCDATA);
  if (!res) return false;
  HGLOBAL loaded = ::LoadResource(nullptr, res);
  if (!loaded) return false;
  DWORD size = ::SizeofResource(nullptr, res);
  const void* data = ::LockResource(loaded);
  if (!data || size == 0) return false;

  HANDLE hf = ::CreateFileW(outPath.c_str(), GENERIC_WRITE, 0, nullptr,
                            CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (hf == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  BOOL ok = ::WriteFile(hf, data, size, &written, nullptr);
  ::CloseHandle(hf);
  return ok && written == size;
}

void ShowLicenseDialog(HWND parent) {
  HRSRC res = ::FindResourceW(nullptr, MAKEINTRESOURCEW(101), RT_RCDATA);
  std::wstring msg = L"BeatBoss is licensed under the GNU Affero General Public License v3.0 (AGPLv3).\n"
                     L"https://www.gnu.org/licenses/agpl-3.0.html";
  if (res) {
    HGLOBAL loaded = ::LoadResource(nullptr, res);
    DWORD size = ::SizeofResource(nullptr, res);
    const char* raw = static_cast<const char*>(::LockResource(loaded));
    if (raw && size > 0) {
      int wlen = ::MultiByteToWideChar(CP_UTF8, 0, raw, size, nullptr, 0);
      if (wlen > 0) {
        msg.resize(wlen);
        ::MultiByteToWideChar(CP_UTF8, 0, raw, size, &msg[0], wlen);
      }
    }
  }
  ::MessageBoxW(parent, msg.c_str(), L"BeatBoss License (AGPLv3)",
                MB_OK | MB_ICONINFORMATION);
}

void BrowseFolder(HWND parent) {
  BROWSEINFOW bi = {};
  bi.hwndOwner = parent;
  bi.lpszTitle = L"Select BeatBoss Install Folder";
  bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
  PIDLIST_ABSOLUTE pidl = ::SHBrowseForFolderW(&bi);
  if (pidl) {
    wchar_t path[MAX_PATH] = {};
    if (::SHGetPathFromIDListW(pidl, path)) {
      g_state.installDir = std::wstring(path) + L"\\BeatBoss";
      ::InvalidateRect(parent, nullptr, FALSE);
    }
    ::CoTaskMemFree(pidl);
  }
}

void StartInstallThread() {
  g_state.stage = Stage::Installing;
  g_state.progress = 0.08f;
  g_state.statusText = L"Preparing assets...";
  ::SetTimer(g_state.hwnd, 1, 55, nullptr);
  ::InvalidateRect(g_state.hwnd, nullptr, FALSE);

  std::wstring dir = g_state.installDir;
  bool desk = g_state.desktopShortcut;
  bool assoc = g_state.associateFiles;

  std::thread([dir, desk, assoc]() {
    wchar_t tmpDir[MAX_PATH] = {};
    ::GetTempPathW(MAX_PATH, tmpDir);
    std::wstring setupExe = std::wstring(tmpDir) + L"BeatBoss-setup-assets.exe";

    if (!ExtractAssetsTo(setupExe)) {
      wchar_t selfPath[MAX_PATH] = {};
      ::GetModuleFileNameW(nullptr, selfPath, MAX_PATH);
      std::wstring selfDir(selfPath);
      size_t slash = selfDir.find_last_of(L"\\/");
      if (slash != std::wstring::npos) {
        setupExe = selfDir.substr(0, slash + 1) + L"BeatBoss-win64-2.1.0.exe";
      }
    }

    std::wstring tasks;
    if (desk) tasks += L"desktopicon";
    if (assoc) {
      if (!tasks.empty()) tasks += L",";
      tasks += L"associatefiles";
    }

    std::wstring cmd = L"\"" + setupExe +
        L"\" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR=\"" + dir + L"\"";
    if (!tasks.empty()) cmd += L" /TASKS=\"" + tasks + L"\"";

    STARTUPINFOW si = {};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi = {};
    DWORD exitCode = 1;
    if (::CreateProcessW(nullptr, &cmd[0], nullptr, nullptr, FALSE,
                         CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
      ::WaitForSingleObject(pi.hProcess, INFINITE);
      ::GetExitCodeProcess(pi.hProcess, &exitCode);
      ::CloseHandle(pi.hProcess);
      ::CloseHandle(pi.hThread);
    }

    if (setupExe.find(tmpDir) == 0) {
      ::DeleteFileW(setupExe.c_str());
    }

    ::PostMessageW(g_state.hwnd, WM_INSTALL_DONE, static_cast<WPARAM>(exitCode), 0);
  }).detach();
}

constexpr float kRX = kLeftW + 34.0f;
constexpr float kRW = kWinW - kLeftW - 68.0f;

RectF CloseBtnRect() { return R(kWinW - 38, 12, 26, 26); }
RectF MinBtnRect() { return R(kWinW - 68, 12, 26, 26); }
RectF EditToggleRect() {
  return g_state.showEdit ? R(kWinW - 76, 128, 42, 22)
                          : R(kWinW - 64, 152, 28, 28);
}
RectF BrowseBtnRect() { return R(kWinW - 112, 156, 78, 32); }
RectF DesktopCheckRect() { return R(kRX, 202, 150, 22); }
RectF AssocCheckRect() { return R(kRX + 158, 202, 190, 22); }
RectF LicenseCheckRect() { return R(kRX, 234, 210, 22); }
RectF LicenseLinkRect() { return R(kRX + 216, 234, 96, 22); }
RectF PrimaryBtnRect() { return R(kRX, kWinH - 88, 168, 40); }

bool Hit(RectF r, float x, float y) {
  return x >= r.X && x <= r.X + r.Width && y >= r.Y && y <= r.Y + r.Height;
}

void DrawCheckbox(Graphics& g, Font& font, RectF r, bool checked, const wchar_t* text) {
  RectF box(r.X, r.Y + 3, 15, 15);
  SolidBrush boxBg(checked ? Color(255, 29, 185, 84) : Color(36, 255, 255, 255));
  FillRoundRect(g, &boxBg, box, 4);
  if (checked) {
    Pen tick(Color(255, 10, 14, 12), 2.0f);
    tick.SetStartCap(LineCapRound);
    tick.SetEndCap(LineCapRound);
    tick.SetLineJoin(LineJoinRound);
    g.DrawLine(&tick, box.X + 3.2f, box.Y + 7.6f, box.X + 6.3f, box.Y + 10.8f);
    g.DrawLine(&tick, box.X + 6.3f, box.Y + 10.8f, box.X + 11.8f, box.Y + 4.4f);
  }
  SolidBrush txtBrush(Color(255, 216, 220, 228));
  g.DrawString(text, -1, &font, PointF(r.X + 23, r.Y + 2.0f), &txtBrush);
}

void Render(HDC hdc) {
  float scale = g_state.dpiScale > 0.5f ? g_state.dpiScale : 1.0f;
  int physW = static_cast<int>(std::lround(kWinW * scale));
  int physH = static_cast<int>(std::lround(kWinH * scale));

  Bitmap back(physW, physH, PixelFormat32bppRGB);
  Graphics g(&back);
  g.ScaleTransform(scale, scale);
  g.SetSmoothingMode(SmoothingModeHighQuality);
  g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
  g.SetPixelOffsetMode(PixelOffsetModeHighQuality);
  g.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

  // Right panel gradient background (borderless)
  LinearGradientBrush rightBg(
      PointF(kLeftW, 0), PointF(static_cast<float>(kWinW), static_cast<float>(kWinH)),
      Color(255, 19, 21, 27), Color(255, 13, 14, 18));
  g.FillRectangle(&rightBg, 0.0f, 0.0f, static_cast<float>(kWinW),
                  static_cast<float>(kWinH));

  // Left hero panel with rich emerald-to-obsidian gradient
  LinearGradientBrush leftBg(
      PointF(0, 0), PointF(kLeftW, static_cast<float>(kWinH)),
      Color(255, 22, 54, 36), Color(255, 12, 16, 20));
  Color lCols[3] = {
      Color(255, 22, 58, 38),
      Color(255, 15, 28, 22),
      Color(255, 12, 14, 18),
  };
  REAL lPos[3] = {0.0f, 0.48f, 1.0f};
  leftBg.SetInterpolationColors(lCols, lPos, 3);
  g.FillRectangle(&leftBg, 0.0f, 0.0f, kLeftW, static_cast<float>(kWinH));

  FontFamily segoe(L"Segoe UI");
  FontFamily outfit(L"Outfit", g_state.fontCollection);
  const FontFamily* uiFam =
      (g_state.fontCollection && outfit.IsAvailable()) ? &outfit : &segoe;

  Font heroTitle(uiFam, 22.0f, FontStyleBold, UnitPixel);
  Font taglineFont(uiFam, 24.0f, FontStyleBold, UnitPixel);
  Font headFont(uiFam, 20.0f, FontStyleBold, UnitPixel);
  Font subFont(uiFam, 12.0f, FontStyleRegular, UnitPixel);
  Font labelFont(uiFam, 10.5f, FontStyleBold, UnitPixel);
  Font smallFont(uiFam, 11.5f, FontStyleRegular, UnitPixel);
  Font btnFont(uiFam, 13.5f, FontStyleBold, UnitPixel);

  SolidBrush white(Color(255, 245, 247, 250));
  SolidBrush muted(Color(255, 148, 156, 170));
  SolidBrush softGreen(Color(255, 74, 222, 128));

  StringFormat cfmt;
  cfmt.SetAlignment(StringAlignmentCenter);
  cfmt.SetLineAlignment(StringAlignmentCenter);

  // Left Hero Content
  if (g_state.logoPng) {
    GraphicsPath clipPath;
    AddRoundRect(clipPath, R((kLeftW - 64) * 0.5f, 64, 64, 64), 14);
    g.SetClip(&clipPath);
    g.DrawImage(g_state.logoPng, RectF((kLeftW - 64) * 0.5f, 64, 64, 64));
    g.ResetClip();
  } else if (g_state.appIcon) {
    HDC iconDC = g.GetHDC();
    ::DrawIconEx(iconDC, static_cast<int>(((kLeftW - 56) * 0.5f) * scale),
                 static_cast<int>(68 * scale), g_state.appIcon,
                 static_cast<int>(56 * scale), static_cast<int>(56 * scale), 0,
                 nullptr, DI_NORMAL);
    g.ReleaseHDC(iconDC);
  }

  g.DrawString(L"BeatBoss", -1, &heroTitle, R(0, 142, kLeftW, 30), &cfmt, &white);
  g.DrawString(L"v2.1.0  \u00B7  Windows x64", -1, &smallFont,
               R(0, 172, kLeftW, 20), &cfmt, &muted);
  g.DrawString(L"Your Music.\nYour Rules.", -1, &taglineFont,
               R(0, 272, kLeftW, 64), &cfmt, &white);

  // Top-right window controls
  {
    RectF mr = MinBtnRect();
    if (g_state.hoverMin) {
      SolidBrush hb(Color(32, 255, 255, 255));
      FillRoundRect(g, &hb, mr, 5);
    }
    Pen minPen(Color(255, 192, 198, 210), 1.5f);
    minPen.SetStartCap(LineCapRound);
    minPen.SetEndCap(LineCapRound);
    float mx = mr.X + mr.Width * 0.5f;
    float my = mr.Y + mr.Height * 0.5f;
    g.DrawLine(&minPen, mx - 4.5f, my, mx + 4.5f, my);

    RectF cr = CloseBtnRect();
    if (g_state.hoverClose) {
      SolidBrush hb(Color(255, 210, 48, 64));
      FillRoundRect(g, &hb, cr, 5);
    }
    Pen closePen(g_state.hoverClose ? Color(255, 255, 255, 255)
                                    : Color(255, 192, 198, 210),
                 1.5f);
    closePen.SetStartCap(LineCapRound);
    closePen.SetEndCap(LineCapRound);
    float cx = cr.X + cr.Width * 0.5f;
    float cy = cr.Y + cr.Height * 0.5f;
    g.DrawLine(&closePen, cx - 4.0f, cy - 4.0f, cx + 4.0f, cy + 4.0f);
    g.DrawLine(&closePen, cx + 4.0f, cy - 4.0f, cx - 4.0f, cy + 4.0f);
  }

  // Right Panel Content
  if (g_state.stage == Stage::Welcome) {
    g.DrawString(L"Install BeatBoss", -1, &headFont, PointF(kRX, 54), &white);

    if (!g_state.showEdit) {
      g.DrawString(L"DESTINATION", -1, &labelFont, PointF(kRX, 130), &muted);

      StringFormat pathFmt;
      pathFmt.SetLineAlignment(StringAlignmentCenter);
      pathFmt.SetTrimming(StringTrimmingEllipsisPath);

      g.DrawString(g_state.installDir.c_str(), -1, &smallFont,
                   R(kRX, 150, kRW - 34, 30), &pathFmt, &muted);

      RectF er = EditToggleRect();
      if (g_state.hoverEdit) {
        SolidBrush erBg(Color(32, 255, 255, 255));
        FillRoundRect(g, &erBg, er, 6);
      }
      // Crisp vector pencil icon
      Pen pen(g_state.hoverEdit ? Color(255, 255, 255, 255)
                                : Color(255, 170, 178, 192),
              1.5f);
      pen.SetStartCap(LineCapRound);
      pen.SetEndCap(LineCapRound);
      pen.SetLineJoin(LineJoinRound);
      float px = er.X + er.Width * 0.5f;
      float py = er.Y + er.Height * 0.5f;
      PointF poly[5] = {
          PointF(px - 5.0f, py + 5.0f),
          PointF(px - 4.2f, py + 1.6f),
          PointF(px + 2.4f, py - 5.0f),
          PointF(px + 5.0f, py - 2.4f),
          PointF(px - 1.6f, py + 4.2f),
      };
      g.DrawPolygon(&pen, poly, 5);
      g.DrawLine(&pen, px + 0.8f, py - 3.4f, px + 3.4f, py - 0.8f);
    } else {
      g.DrawString(L"DESTINATION", -1, &labelFont, PointF(kRX, 130), &muted);

      RectF er = EditToggleRect();
      SolidBrush erBg(g_state.hoverEdit ? Color(52, 255, 255, 255)
                                        : Color(26, 255, 255, 255));
      FillRoundRect(g, &erBg, er, 6);
      g.DrawString(L"Done", -1, &smallFont, er, &cfmt, &softGreen);

      RectF pathBox(kRX, 156, kRW - 86, 32);
      SolidBrush pathBg(Color(110, 0, 0, 0));
      FillRoundRect(g, &pathBg, pathBox, 6);

      StringFormat pathFmt;
      pathFmt.SetLineAlignment(StringAlignmentCenter);
      pathFmt.SetTrimming(StringTrimmingEllipsisPath);
      g.DrawString(g_state.installDir.c_str(), -1, &smallFont,
                   R(pathBox.X + 10, pathBox.Y, pathBox.Width - 20, pathBox.Height),
                   &pathFmt, &white);

      RectF br = BrowseBtnRect();
      SolidBrush brBg(g_state.hoverBrowse ? Color(56, 255, 255, 255)
                                          : Color(30, 255, 255, 255));
      FillRoundRect(g, &brBg, br, 6);
      g.DrawString(L"Browse", -1, &smallFont, br, &cfmt, &white);
    }

    DrawCheckbox(g, smallFont, DesktopCheckRect(), g_state.desktopShortcut,
                 L"Desktop shortcut");
    DrawCheckbox(g, smallFont, AssocCheckRect(), g_state.associateFiles,
                 L".bbdat & .bbplugin");

    DrawCheckbox(g, smallFont, LicenseCheckRect(), g_state.licenseAccepted,
                 L"Accept AGPLv3 License");

    SolidBrush linkBrush(g_state.hoverLicenseLink ? Color(255, 110, 238, 155)
                                                : Color(255, 74, 222, 128));
    g.DrawString(L"View License", -1, &smallFont,
                 PointF(LicenseLinkRect().X, LicenseLinkRect().Y + 2.0f), &linkBrush);
  } else if (g_state.stage == Stage::Installing) {
    g.DrawString(L"Installing BeatBoss", -1, &headFont, PointF(kRX, 54), &white);
    g.DrawString(g_state.statusText.c_str(), -1, &subFont, PointF(kRX, 140), &white);

    int pct = static_cast<int>(std::lround(g_state.progress * 100.0f));
    wchar_t pctBuf[16] = {};
    std::swprintf(pctBuf, 16, L"%d%%", pct);
    StringFormat rfmt;
    rfmt.SetAlignment(StringAlignmentFar);
    g.DrawString(pctBuf, -1, &labelFont, R(kRX, 140, kRW, 20), &rfmt, &softGreen);

    RectF track(kRX, 170, kRW, 6);
    SolidBrush trackBg(Color(34, 255, 255, 255));
    FillRoundRect(g, &trackBg, track, 3);

    float fillW = kRW * g_state.progress;
    if (fillW < 10.0f) fillW = 10.0f;
    LinearGradientBrush progGrad(PointF(kRX, 170), PointF(kRX + fillW, 170),
                                 Color(255, 22, 163, 74), Color(255, 52, 228, 118));
    FillRoundRect(g, &progGrad, R(kRX, 170, fillW, 6), 3);

    g.DrawString(L"Copying application files and registering shortcuts...",
                 -1, &smallFont, PointF(kRX, 192), &muted);
  } else if (g_state.stage == Stage::Finished) {
    g.DrawString(L"Ready to play", -1, &headFont, PointF(kRX, 54), &white);
    g.DrawString(L"BeatBoss 2.1.0 has been installed.", -1, &subFont,
                 PointF(kRX, 86), &softGreen);
    g.DrawString(g_state.installDir.c_str(), -1, &smallFont,
                 PointF(kRX, 146), &muted);
  } else {
    SolidBrush err(Color(255, 248, 113, 113));
    g.DrawString(L"Installation failed", -1, &headFont, PointF(kRX, 54), &err);
    g.DrawString(g_state.errorText.c_str(), -1, &smallFont,
                 PointF(kRX, 140), &muted);
  }

  // Primary CTA Button
  if (g_state.stage != Stage::Installing) {
    RectF pb = PrimaryBtnRect();
    bool enabled = (g_state.stage == Stage::Welcome && g_state.licenseAccepted) ||
                   g_state.stage == Stage::Finished || g_state.stage == Stage::Error;
    if (enabled) {
      Color c1 = g_state.hoverPrimary ? Color(255, 56, 232, 120)
                                      : Color(255, 34, 211, 96);
      Color c2 = g_state.hoverPrimary ? Color(255, 29, 192, 86)
                                      : Color(255, 22, 163, 74);
      LinearGradientBrush pbBrush(PointF(pb.X, pb.Y),
                                  PointF(pb.X + pb.Width, pb.Y + pb.Height), c1, c2);
      FillRoundRect(g, &pbBrush, pb, 7);
    } else {
      SolidBrush pbBrush(Color(38, 255, 255, 255));
      FillRoundRect(g, &pbBrush, pb, 7);
    }

    const wchar_t* btnLabel = L"INSTALL";
    if (g_state.stage == Stage::Finished) btnLabel = L"LAUNCH BEATBOSS";
    if (g_state.stage == Stage::Error) btnLabel = L"CLOSE";

    SolidBrush btnText(enabled ? Color(255, 8, 14, 10) : Color(120, 255, 255, 255));
    g.DrawString(btnLabel, -1, &btnFont, pb, &cfmt, &btnText);
  }

  Graphics screen(hdc);
  screen.DrawImage(&back, 0, 0);
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_PAINT: {
      PAINTSTRUCT ps;
      HDC hdc = ::BeginPaint(hwnd, &ps);
      Render(hdc);
      ::EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_NCHITTEST: {
      POINT pt = { static_cast<short>(LOWORD(lp)), static_cast<short>(HIWORD(lp)) };
      ::ScreenToClient(hwnd, &pt);
      float x = pt.x / g_state.dpiScale;
      float y = pt.y / g_state.dpiScale;
      if ((x < kLeftW || y < 56.0f) && !Hit(CloseBtnRect(), x, y) && !Hit(MinBtnRect(), x, y)) {
        return HTCAPTION;
      }
      return HTCLIENT;
    }
    case WM_SETCURSOR: {
      if (LOWORD(lp) == HTCLIENT) {
        POINT pt;
        ::GetCursorPos(&pt);
        ::ScreenToClient(hwnd, &pt);
        float x = pt.x / g_state.dpiScale;
        float y = pt.y / g_state.dpiScale;
        bool clickable = Hit(CloseBtnRect(), x, y) || Hit(MinBtnRect(), x, y) ||
                         (g_state.stage != Stage::Installing && Hit(PrimaryBtnRect(), x, y)) ||
                         (g_state.stage == Stage::Welcome &&
                          (Hit(EditToggleRect(), x, y) || Hit(LicenseLinkRect(), x, y) ||
                           Hit(LicenseCheckRect(), x, y) || Hit(DesktopCheckRect(), x, y) ||
                           Hit(AssocCheckRect(), x, y) ||
                           (g_state.showEdit && Hit(BrowseBtnRect(), x, y))));
        ::SetCursor(::LoadCursorW(nullptr, clickable ? IDC_HAND : IDC_ARROW));
        return TRUE;
      }
      break;
    }
    case WM_DPICHANGED: {
      UINT newDpi = HIWORD(wp);
      if (newDpi >= 96) {
        g_state.dpiScale = static_cast<float>(newDpi) / 96.0f;
        const RECT* prc = reinterpret_cast<const RECT*>(lp);
        ::SetWindowPos(hwnd, nullptr, prc->left, prc->top,
                       prc->right - prc->left, prc->bottom - prc->top,
                       SWP_NOZORDER | SWP_NOACTIVATE);
        ::InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }
    case WM_MOUSEMOVE: {
      float x = static_cast<short>(LOWORD(lp)) / g_state.dpiScale;
      float y = static_cast<short>(HIWORD(lp)) / g_state.dpiScale;
      bool p = g_state.stage != Stage::Installing && Hit(PrimaryBtnRect(), x, y);
      bool c = Hit(CloseBtnRect(), x, y);
      bool m = Hit(MinBtnRect(), x, y);
      bool e = g_state.stage == Stage::Welcome && Hit(EditToggleRect(), x, y);
      bool b = g_state.stage == Stage::Welcome && g_state.showEdit && Hit(BrowseBtnRect(), x, y);
      bool l = g_state.stage == Stage::Welcome && Hit(LicenseLinkRect(), x, y);
      if (p != g_state.hoverPrimary || c != g_state.hoverClose ||
          m != g_state.hoverMin || e != g_state.hoverEdit ||
          b != g_state.hoverBrowse || l != g_state.hoverLicenseLink) {
        g_state.hoverPrimary = p;
        g_state.hoverClose = c;
        g_state.hoverMin = m;
        g_state.hoverEdit = e;
        g_state.hoverBrowse = b;
        g_state.hoverLicenseLink = l;
        ::InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }
    case WM_LBUTTONDOWN: {
      float x = static_cast<short>(LOWORD(lp)) / g_state.dpiScale;
      float y = static_cast<short>(HIWORD(lp)) / g_state.dpiScale;
      if (Hit(CloseBtnRect(), x, y)) {
        ::DestroyWindow(hwnd);
      } else if (Hit(MinBtnRect(), x, y)) {
        ::ShowWindow(hwnd, SW_MINIMIZE);
      } else if (g_state.stage == Stage::Welcome && Hit(EditToggleRect(), x, y)) {
        g_state.showEdit = !g_state.showEdit;
        ::InvalidateRect(hwnd, nullptr, FALSE);
      } else if (g_state.stage == Stage::Welcome && Hit(LicenseLinkRect(), x, y)) {
        ShowLicenseDialog(hwnd);
      } else if (g_state.stage == Stage::Welcome && g_state.showEdit &&
                 Hit(BrowseBtnRect(), x, y)) {
        BrowseFolder(hwnd);
      } else if (g_state.stage == Stage::Welcome &&
                 Hit(LicenseCheckRect(), x, y)) {
        g_state.licenseAccepted = !g_state.licenseAccepted;
        ::InvalidateRect(hwnd, nullptr, FALSE);
      } else if (g_state.stage == Stage::Welcome &&
                 Hit(DesktopCheckRect(), x, y)) {
        g_state.desktopShortcut = !g_state.desktopShortcut;
        ::InvalidateRect(hwnd, nullptr, FALSE);
      } else if (g_state.stage == Stage::Welcome &&
                 Hit(AssocCheckRect(), x, y)) {
        g_state.associateFiles = !g_state.associateFiles;
        ::InvalidateRect(hwnd, nullptr, FALSE);
      } else if (g_state.stage != Stage::Installing && Hit(PrimaryBtnRect(), x, y)) {
        if (g_state.stage == Stage::Welcome && g_state.licenseAccepted) {
          StartInstallThread();
        } else if (g_state.stage == Stage::Finished) {
          std::wstring exe = g_state.installDir + L"\\beatboss.exe";
          ::ShellExecuteW(nullptr, L"open", exe.c_str(), nullptr,
                          g_state.installDir.c_str(), SW_SHOWNORMAL);
          ::DestroyWindow(hwnd);
        } else if (g_state.stage == Stage::Error) {
          ::DestroyWindow(hwnd);
        }
      }
      return 0;
    }
    case WM_TIMER:
      if (g_state.stage == Stage::Installing) {
        if (g_state.progress > 0.28f) {
          g_state.statusText = L"Installing BeatBoss...";
        }
        if (g_state.progress < 0.92f) {
          g_state.progress += 0.012f;
        }
        ::InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    case WM_INSTALL_DONE: {
      ::KillTimer(hwnd, 1);
      if (wp == 0) {
        g_state.progress = 1.0f;
        g_state.stage = Stage::Finished;
      } else {
        g_state.stage = Stage::Error;
        g_state.errorText = L"Installer returned exit code " + std::to_wstring(wp);
      }
      ::InvalidateRect(hwnd, nullptr, FALSE);
      return 0;
    }
    case WM_DESTROY:
      ::PostQuitMessage(0);
      return 0;
  }
  return ::DefWindowProcW(hwnd, msg, wp, lp);
}

}  // namespace

bool ContainsFlagCaseInsensitive(const std::wstring& cmdLine,
                                 const std::wstring& flag) {
  std::wstring lowerCmd = cmdLine;
  std::wstring lowerFlag = flag;
  for (auto& ch : lowerCmd) ch = static_cast<wchar_t>(::towlower(ch));
  for (auto& ch : lowerFlag) ch = static_cast<wchar_t>(::towlower(ch));
  size_t pos = lowerCmd.find(lowerFlag);
  while (pos != std::wstring::npos) {
    bool leftOk = (pos == 0 || ::iswspace(lowerCmd[pos - 1]));
    size_t endPos = pos + lowerFlag.size();
    bool rightOk = (endPos == lowerCmd.size() || ::iswspace(lowerCmd[endPos]));
    if (leftOk && rightOk) return true;
    pos = lowerCmd.find(lowerFlag, pos + 1);
  }
  return false;
}

int RunSilentInstaller(const std::wstring& rawCmdLine) {
  wchar_t tmpDir[MAX_PATH] = {};
  ::GetTempPathW(MAX_PATH, tmpDir);
  std::wstring setupExe = std::wstring(tmpDir) + L"BeatBoss-setup-assets.exe";

  if (!ExtractAssetsTo(setupExe)) {
    wchar_t selfPath[MAX_PATH] = {};
    ::GetModuleFileNameW(nullptr, selfPath, MAX_PATH);
    std::wstring selfDir(selfPath);
    size_t slash = selfDir.find_last_of(L"\\/");
    if (slash != std::wstring::npos) {
      setupExe = selfDir.substr(0, slash + 1) + L"BeatBoss-win64-2.1.0.exe";
    }
  }

  std::wstring cmd = L"\"" + setupExe + L"\" " + rawCmdLine;
  if (!ContainsFlagCaseInsensitive(rawCmdLine, L"/VERYSILENT") &&
      !ContainsFlagCaseInsensitive(rawCmdLine, L"/SILENT")) {
    cmd += L" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART";
  }

  STARTUPINFOW si = {};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi = {};
  DWORD exitCode = 1;
  if (::CreateProcessW(nullptr, &cmd[0], nullptr, nullptr, FALSE,
                       CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
    ::WaitForSingleObject(pi.hProcess, INFINITE);
    ::GetExitCodeProcess(pi.hProcess, &exitCode);
    ::CloseHandle(pi.hProcess);
    ::CloseHandle(pi.hThread);
  }

  if (setupExe.find(tmpDir) == 0) {
    ::DeleteFileW(setupExe.c_str());
  }
  return static_cast<int>(exitCode);
}

int APIENTRY wWinMain(HINSTANCE hInst, HINSTANCE, LPWSTR lpCmdLine, int) {
  std::wstring cmdLineStr = lpCmdLine ? lpCmdLine : L"";
  if (ContainsFlagCaseInsensitive(cmdLineStr, L"/VERYSILENT") ||
      ContainsFlagCaseInsensitive(cmdLineStr, L"/SILENT") ||
      ContainsFlagCaseInsensitive(cmdLineStr, L"/S") ||
      ContainsFlagCaseInsensitive(cmdLineStr, L"--silent")) {
    return RunSilentInstaller(cmdLineStr);
  }

  EnableDpiAwareness();
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  GdiplusStartupInput gsi;
  ULONG_PTR gdipToken = 0;
  GdiplusStartup(&gdipToken, &gsi, nullptr);

  g_state.installDir = DefaultInstallDir();
  g_state.appIcon = ::LoadIconW(hInst, L"IDI_APPICON");
  g_state.logoPng = LoadPngResource(103);
  g_state.fontCollection = new PrivateFontCollection();
  LoadMemoryFontResource(g_state.fontCollection, 104);
  LoadMemoryFontResource(g_state.fontCollection, 105);
  g_state.dpiScale = QueryDpiScale(nullptr);

  WNDCLASSEXW wc = {};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = WndProc;
  wc.hInstance = hInst;
  wc.hCursor = ::LoadCursorW(nullptr, IDC_ARROW);
  wc.hIcon = g_state.appIcon;
  wc.lpszClassName = L"BeatBossCustomInstaller";
  ::RegisterClassExW(&wc);

  int physW = static_cast<int>(std::lround(kWinW * g_state.dpiScale));
  int physH = static_cast<int>(std::lround(kWinH * g_state.dpiScale));
  int sx = (::GetSystemMetrics(SM_CXSCREEN) - physW) / 2;
  int sy = (::GetSystemMetrics(SM_CYSCREEN) - physH) / 2;

  HWND hwnd = ::CreateWindowExW(
      WS_EX_APPWINDOW, wc.lpszClassName, L"BeatBoss 2.1.0 Setup",
      WS_POPUP | WS_VISIBLE | WS_MINIMIZEBOX,
      sx, sy, physW, physH, nullptr, nullptr, hInst, nullptr);
  g_state.hwnd = hwnd;

  float winScale = QueryDpiScale(hwnd);
  if (std::fabs(winScale - g_state.dpiScale) > 0.01f) {
    g_state.dpiScale = winScale;
    physW = static_cast<int>(std::lround(kWinW * winScale));
    physH = static_cast<int>(std::lround(kWinH * winScale));
    ::SetWindowPos(hwnd, nullptr, 0, 0, physW, physH, SWP_NOMOVE | SWP_NOZORDER);
  }

  DWORD pref = 2;  // DWMWCP_ROUND
  ::DwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &pref, sizeof(pref));

  MSG msg;
  while (::GetMessageW(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessageW(&msg);
  }

  delete g_state.logoPng;
  g_state.logoPng = nullptr;
  delete g_state.fontCollection;
  g_state.fontCollection = nullptr;
  GdiplusShutdown(gdipToken);
  ::CoUninitialize();
  return 0;
}
