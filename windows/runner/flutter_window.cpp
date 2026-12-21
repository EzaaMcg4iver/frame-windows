#include "flutter_window.h"

#include <optional>
#include <shellapi.h>
#include <string>
#include <vector>
#include <cwctype>
#include <fstream>
#include <dwmapi.h>
#include <algorithm>

#include "flutter/generated_plugin_registrant.h"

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

  // Drag & drop file dari Explorer -> Dart lewat method channel.
  drop_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "frame/drop",
      &flutter::StandardMethodCodec::GetInstance());
  DragAcceptFiles(GetHandle(), TRUE);

  // Channel tema titlebar dari Dart (setDark).
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "frame/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        HWND hwnd = GetHandle();
        const std::string& method = call.method_name();
        if (method == "drag") {
          ReleaseCapture();
          SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success();
        } else if (method == "resizeTop") {
          ReleaseCapture();
          SendMessage(hwnd, WM_NCLBUTTONDOWN, HTTOP, 0);
          result->Success();
        } else if (method == "minimize") {
          PostMessage(hwnd, WM_SYSCOMMAND, SC_MINIMIZE, 0);
          result->Success();
        } else if (method == "maximizeToggle") {
          const bool zoomed = IsZoomed(hwnd);
          PostMessage(hwnd, WM_SYSCOMMAND, zoomed ? SC_RESTORE : SC_MAXIMIZE, 0);
          result->Success();
        } else if (method == "close") {
          PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "setDark") {
          BOOL dark = std::get<bool>(*call.arguments()) ? TRUE : FALSE;
          DwmSetWindowAttribute(GetHandle(), 20 /*DWMWA_USE_IMMERSIVE_DARK_MODE*/,
                                &dark, sizeof(dark));
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
    if (start_maximized_) {
      ShowWindow(GetHandle(), SW_MAXIMIZE);
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SaveWindowState() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  WINDOWPLACEMENT wp{};
  wp.length = sizeof(wp);
  if (!GetWindowPlacement(hwnd, &wp)) return;
  // rcNormalPosition = rect restore (ora minimized -32000, ora maximized full).
  RECT rect = wp.rcNormalPosition;
  UINT dpi = GetDpiForWindow(hwnd);
  double scale = dpi > 0 ? dpi / 96.0 : 1.0;
  long long x = llround(rect.left / scale);
  long long y = llround(rect.top / scale);
  long long w = llround((rect.right - rect.left) / scale);
  long long h = llround((rect.bottom - rect.top) / scale);
  if (w < 400 || h < 300) return;
  wchar_t appdata[32768];
  DWORD len = GetEnvironmentVariableW(L"APPDATA", appdata, 32768);
  if (len == 0 || len >= 32768) return;
  std::wstring dir = std::wstring(appdata) + L"\\Frame";
  CreateDirectoryW(dir.c_str(), nullptr);
  std::ofstream out(dir + L"\\window.txt");
  out << x << " " << y << " " << w << " " << h << " "
      << (wp.showCmd == SW_SHOWMAXIMIZED ? 1 : 0);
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
  // NC custom title bar ditangani native duluan, jangan ketelan engine.
  if (message == WM_NCACTIVATE || message == WM_NCPAINT ||
      message == WM_NCCALCSIZE) {
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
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
    case WM_CLOSE:
      SaveWindowState();
      break;
    case WM_SETTINGCHANGE:
    case WM_THEMECHANGED:
      UpdateTheme(hwnd);
      break;
    case WM_DROPFILES: {
      HDROP drop = reinterpret_cast<HDROP>(wparam);
      UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
      flutter::EncodableList paths;
      for (UINT i = 0; i < count; i++) {
        UINT len = DragQueryFileW(drop, i, nullptr, 0);
        if (len == 0) continue;
        std::vector<wchar_t> buf(len + 1);
        if (DragQueryFileW(drop, i, buf.data(), len + 1) == 0) continue;
        std::wstring path(buf.data());
        int ulen = WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, nullptr,
                                       0, nullptr, nullptr);
        std::string utf8(ulen > 0 ? ulen - 1 : 0, '\0');
        if (ulen > 1) {
          WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, utf8.data(), ulen,
                              nullptr, nullptr);
        }
        paths.push_back(flutter::EncodableValue(utf8));
      }
      DragFinish(drop);
      if (drop_channel_ && !paths.empty()) {
        drop_channel_->InvokeMethod(
            "droppedFiles",
            std::make_unique<flutter::EncodableValue>(paths));
      }
      return 0;
    }
    case WM_GETMINMAXINFO: {
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      UINT dpi = GetDpiForWindow(hwnd);
      double scale = dpi > 0 ? dpi / 96.0 : 1.0;
      // Min 900x600 logis, tapi ora lebih gede dari work area monitor.
      HMONITOR mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      MONITORINFO mi{};
      mi.cbSize = sizeof(mi);
      LONG work_w = 1920, work_h = 1080;
      if (GetMonitorInfoW(mon, &mi)) {
        work_w = mi.rcWork.right - mi.rcWork.left;
        work_h = mi.rcWork.bottom - mi.rcWork.top;
      }
      info->ptMinTrackSize.x =
          std::min(static_cast<LONG>(900 * scale), work_w);
      info->ptMinTrackSize.y =
          std::min(static_cast<LONG>(600 * scale), work_h);
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
