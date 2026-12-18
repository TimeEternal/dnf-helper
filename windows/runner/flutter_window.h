#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

inline constexpr wchar_t kActivateWindowMessage[] =
    L"TimeEternal.DnfHelper.ActivateWindow";

// Hosts the Flutter view and its Windows notification-area icon.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         bool start_hidden = false);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  bool AddTrayIcon(HWND window);
  void RemoveTrayIcon(HWND window);
  void ShowTrayMenu(HWND window);
  void RegisterStartupChannel();

  UINT taskbar_created_message_ = 0;
  UINT activate_window_message_ = 0;
  bool has_tray_icon_ = false;
  bool start_hidden_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      startup_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
