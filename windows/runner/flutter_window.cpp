#include "flutter_window.h"

#include <shellapi.h>

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "startup.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 0x31;
constexpr UINT kTrayIconId = 1;
constexpr UINT kShowWindowCommand = 40001;
constexpr UINT kQuitCommand = 40002;

NOTIFYICONDATAW TrayIconData(HWND window) {
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = window;
  data.uID = kTrayIconId;
  return data;
}

void RestoreWindow(HWND window) {
  ShowWindow(window, IsIconic(window) ? SW_RESTORE : SW_SHOW);
  // The first ShowWindow call can honor a hidden startup state supplied by
  // the launcher. A manual restore should always make the window visible.
  if (!IsWindowVisible(window)) {
    ShowWindow(window, SW_SHOW);
  }
  SetForegroundWindow(window);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_hidden)
    : start_hidden_(start_hidden), project_(project) {}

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
  RegisterStartupChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarCreated");
  activate_window_message_ = RegisterWindowMessageW(kActivateWindowMessage);
  AddTrayIcon(GetHandle());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!start_hidden_ || !has_tray_icon_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::RegisterStartupChannel() {
  startup_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "dnf_helper/windows_startup",
          &flutter::StandardMethodCodec::GetInstance());
  startup_channel_->SetMethodCallHandler(
      [](const auto& call, auto result) {
        if (call.method_name() != "isEnabled" &&
            call.method_name() != "setEnabled") {
          result->NotImplemented();
          return;
        }
        std::filesystem::path shortcut;
        HRESULT status = GetStartupShortcutPath(&shortcut);
        if (SUCCEEDED(status) && call.method_name() == "setEnabled") {
          const bool* enabled = call.arguments()
                                    ? std::get_if<bool>(call.arguments())
                                    : nullptr;
          if (!enabled) {
            result->Error("invalid_argument", "Expected a boolean.");
            return;
          }
          std::filesystem::path executable;
          status = GetExecutablePath(&executable);
          if (SUCCEEDED(status)) {
            status = SetStartupShortcutEnabled(shortcut, executable, *enabled);
          }
        }
        bool enabled = false;
        if (SUCCEEDED(status)) {
          status = IsStartupShortcutEnabled(shortcut, &enabled);
        }
        if (FAILED(status)) {
          result->Error("startup_error", "Windows startup shortcut operation failed.",
                        flutter::EncodableValue(static_cast<int32_t>(status)));
          return;
        }
        result->Success(flutter::EncodableValue(enabled));
      });
}

bool FlutterWindow::AddTrayIcon(HWND window) {
  if (has_tray_icon_) {
    return true;
  }

  auto data = TrayIconData(window);
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kTrayMessage;
  data.hIcon =
      LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  GetWindowTextW(window, data.szTip, ARRAYSIZE(data.szTip));
  if (!data.hIcon || !Shell_NotifyIconW(NIM_ADD, &data)) {
    return false;
  }

  has_tray_icon_ = true;
  data.uVersion = NOTIFYICON_VERSION_4;
  if (!Shell_NotifyIconW(NIM_SETVERSION, &data)) {
    RemoveTrayIcon(window);
  }
  return has_tray_icon_;
}

void FlutterWindow::RemoveTrayIcon(HWND window) {
  if (has_tray_icon_) {
    auto data = TrayIconData(window);
    Shell_NotifyIconW(NIM_DELETE, &data);
    has_tray_icon_ = false;
  }
}

void FlutterWindow::ShowTrayMenu(HWND window) {
  HMENU menu = CreatePopupMenu();
  if (!menu) {
    return;
  }
  AppendMenuW(menu, MF_STRING, kShowWindowCommand, L"\u6253\u5f00");
  AppendMenuW(menu, MF_STRING, kQuitCommand, L"\u9000\u51fa");
  SetMenuDefaultItem(menu, kShowWindowCommand, FALSE);

  NOTIFYICONIDENTIFIER icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window;
  icon.uID = kTrayIconId;
  RECT bounds{};
  POINT anchor{};
  if (SUCCEEDED(Shell_NotifyIconGetRect(&icon, &bounds))) {
    anchor = {bounds.left, bounds.top};
  } else {
    GetCursorPos(&anchor);
  }

  SetForegroundWindow(window);
  TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, anchor.x, anchor.y,
                 0, window, nullptr);
  PostMessageW(window, WM_NULL, 0, 0);
  DestroyMenu(menu);
}

void FlutterWindow::OnDestroy() {
  startup_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (activate_window_message_ != 0 && message == activate_window_message_) {
    RestoreWindow(hwnd);
    return 0;
  }

  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    RemoveTrayIcon(hwnd);
    if (!AddTrayIcon(hwnd) && !IsWindowVisible(hwnd)) {
      RestoreWindow(hwnd);
    }
    return 0;
  }

  if (message == WM_CLOSE && AddTrayIcon(hwnd)) {
    ShowWindow(hwnd, SW_HIDE);
    return 0;
  }

  if (message == kTrayMessage && HIWORD(lparam) == kTrayIconId) {
    switch (LOWORD(lparam)) {
      case WM_CONTEXTMENU:
        ShowTrayMenu(hwnd);
        break;
      case WM_LBUTTONDBLCLK:
      case NIN_KEYSELECT:
        RestoreWindow(hwnd);
        break;
    }
    return 0;
  }

  if (message == WM_COMMAND) {
    if (wparam == kShowWindowCommand) {
      RestoreWindow(hwnd);
      return 0;
    }
    if (wparam == kQuitCommand) {
      DestroyWindow(hwnd);
      return 0;
    }
  }

  if (message == WM_DESTROY) {
    RemoveTrayIcon(hwnd);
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
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
