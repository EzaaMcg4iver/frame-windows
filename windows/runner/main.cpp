#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <fstream>
#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Single instance: instance kedua fokusin window yang udah ada, terus keluar.
  HANDLE mutex = ::CreateMutexW(nullptr, TRUE, L"ConkFrameSingleInstance");
  if (mutex && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"ConkFrame");
    if (existing) {
      if (::IsIconic(existing)) ::ShowWindow(existing, SW_RESTORE);
      ::SetForegroundWindow(existing);
    }
    return EXIT_SUCCESS;
  }
  // Job Object kill-on-close: ffmpeg anak ikut mati pas app ditutup,
  // ora ninggalin proses yatim yang terus nulis file.
  HANDLE job = ::CreateJobObjectW(nullptr, nullptr);
  if (job) {
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION info{};
    info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    ::SetInformationJobObject(job, JobObjectExtendedLimitInformation, &info,
                              sizeof(info));
    ::AssignProcessToJobObject(job, ::GetCurrentProcess());
  }
  // DLL search aman: ora muat DLL dari cwd/PATH.
  ::SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1120, 720);
  // Pulihkan ukuran/posisi terakhir (koordinat LOGIS, format: x y w h maximized).
  // Nilai dibatasi + di-clamp ke virtual screen biar ora restore off-screen.
  {
    wchar_t appdata[32768];
    DWORD len = GetEnvironmentVariableW(L"APPDATA", appdata, 32768);
    if (len > 0 && len < 32768) {
      std::ifstream in(std::wstring(appdata) + L"\\ConkFrame\\window.txt");
      long long x = 0, y = 0, w = 0, h = 0, maximized = 0;
      if (in >> x >> y >> w >> h) {
        in >> maximized;
        if (w >= 800 && w <= 10000 && h >= 500 && h <= 10000 &&
            x >= -10000 && x <= 10000 && y >= -10000 && y <= 10000) {
          int vx = ::GetSystemMetrics(SM_XVIRTUALSCREEN);
          int vy = ::GetSystemMetrics(SM_YVIRTUALSCREEN);
          int vw = ::GetSystemMetrics(SM_CXVIRTUALSCREEN);
          int vh = ::GetSystemMetrics(SM_CYVIRTUALSCREEN);
          // Origin logis kasar: kalau jauh di luar virtual screen, reset.
          if (x < vx - 200 || y < vy - 200 || x > vx + vw || y > vy + vh) {
            x = 10;
            y = 10;
          }
          origin = Win32Window::Point(static_cast<unsigned int>(std::max<long long>(x, 0)),
                                      static_cast<unsigned int>(std::max<long long>(y, 0)));
          size = Win32Window::Size(static_cast<unsigned int>(w),
                                   static_cast<unsigned int>(h));
          window.set_start_maximized(maximized == 1);
        }
      }
    }
  }
  if (!window.Create(L"ConkFrame", origin, size)) {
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
