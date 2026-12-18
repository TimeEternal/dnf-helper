#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <memory>

#include "flutter_window.h"
#include "startup.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const bool start_hidden =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                Utf8FromUtf16(kStartupArgument)) != command_line_arguments.end();
  std::unique_ptr<void, decltype(&CloseHandle)> instance_mutex(
      CreateMutexW(nullptr, FALSE, L"Local\\TimeEternal.DnfHelper.Instance"),
      CloseHandle);
  const DWORD mutex_status = GetLastError();
  if (!instance_mutex) {
    return EXIT_FAILURE;
  }
  if (mutex_status == ERROR_ALREADY_EXISTS) {
    if (!start_hidden) {
      const UINT activate_message = RegisterWindowMessageW(kActivateWindowMessage);
      // Wait briefly for the initial instance to create its window.
      for (int attempt = 0; activate_message && attempt < 30; ++attempt) {
        if (HWND existing = FindWindowW(kWindowClassName, nullptr)) {
          PostMessageW(existing, activate_message, 0, 0);
          break;
        }
        Sleep(100);
      }
    }
    return EXIT_SUCCESS;
  }

  // Initialize COM for plugins and Windows startup shortcut management.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  flutter::DartProject project(L"data");
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, start_hidden);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1180, 760);
  if (!window.Create(L"DNF \u9886\u5956\u52a9\u624b", origin, size)) {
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
