#include "flutter_window.h"

#include <optional>
#include <shellapi.h>
#include <string>
#include <vector>
#include <cwctype>
#include <fstream>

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
      flutter_controller_->engine()->messenger(), "conkframe/drop",
      &flutter::StandardMethodCodec::GetInstance());
  DragAcceptFiles(GetHandle(), TRUE);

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
  // Simpan ukuran/posisi window buat dibuka lagi.
  RECT rect;
  if (GetWindowRect(GetHandle(), &rect)) {
    wchar_t appdata[MAX_PATH];
    if (GetEnvironmentVariableW(L"APPDATA", appdata, MAX_PATH) > 0) {
      std::wstring dir = std::wstring(appdata) + L"\\ConkFrame";
      CreateDirectoryW(dir.c_str(), nullptr);
      std::ofstream out(dir + L"\\window.txt");
      out << rect.left << " " << rect.top << " " << (rect.right - rect.left)
          << " " << (rect.bottom - rect.top);
    }
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_DROPFILES: {
      HDROP drop = reinterpret_cast<HDROP>(wparam);
      UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
      static const wchar_t* kExts[] = {L".mp4", L".mov", L".mkv",
                                       L".webm", L".avi", L".m4v"};
      for (UINT i = 0; i < count; i++) {
        UINT len = DragQueryFileW(drop, i, nullptr, 0);
        if (len == 0) continue;
        std::vector<wchar_t> buf(len + 1);
        if (DragQueryFileW(drop, i, buf.data(), len + 1) == 0) continue;
        std::wstring path(buf.data());
        std::wstring lower = path;
        for (auto& ch : lower) ch = static_cast<wchar_t>(towlower(ch));
        bool supported = false;
        for (const wchar_t* ext : kExts) {
          size_t elen = wcslen(ext);
          if (lower.size() >= elen &&
              lower.compare(lower.size() - elen, elen, ext) == 0) {
            supported = true;
            break;
          }
        }
        if (!supported || !drop_channel_) continue;
        int ulen = WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, nullptr,
                                       0, nullptr, nullptr);
        std::string utf8(ulen > 0 ? ulen - 1 : 0, '\0');
        if (ulen > 1) {
          WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, utf8.data(), ulen,
                              nullptr, nullptr);
        }
        drop_channel_->InvokeMethod(
            "droppedFile",
            std::make_unique<flutter::EncodableValue>(utf8));
        break;  // file video pertama yang didukung
      }
      DragFinish(drop);
      return 0;
    }
    case WM_GETMINMAXINFO: {
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      UINT dpi = GetDpiForWindow(hwnd);
      double scale = dpi > 0 ? dpi / 96.0 : 1.0;
      info->ptMinTrackSize.x = static_cast<LONG>(980 * scale);
      info->ptMinTrackSize.y = static_cast<LONG>(640 * scale);
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
