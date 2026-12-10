#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <shellapi.h>

#include <optional>
#include <string>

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

  // Kiosk mode channel (lib/services/kiosk_service.dart).
  kiosk_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "photobooth/kiosk",
          &flutter::StandardMethodCodec::GetInstance());
  kiosk_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setFullScreen") {
          const bool* full_screen = std::get_if<bool>(call.arguments());
          SetFullScreen(full_screen != nullptr && *full_screen);
          result->Success();
        } else if (call.method_name() == "setCursorHidden") {
          const bool* hidden = std::get_if<bool>(call.arguments());
          SetCursorHidden(hidden != nullptr && *hidden);
          result->Success();
        } else if (call.method_name() == "openFolder") {
          // Admin screen (step 26): show a folder in Explorer.
          const std::string* path = std::get_if<std::string>(call.arguments());
          result->Success(flutter::EncodableValue(
              path != nullptr && OpenFolder(*path)));
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

// Borderless window covering the whole monitor (taskbar included), and back.
// The operator can still exit with Alt+F4.
void FlutterWindow::SetFullScreen(bool full_screen) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || full_screen == is_full_screen_) {
    return;
  }
  if (full_screen) {
    saved_style_ = GetWindowLong(hwnd, GWL_STYLE);
    GetWindowRect(hwnd, &saved_rect_);
    MONITORINFO monitor = {sizeof(monitor)};
    GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor);
    SetWindowLong(hwnd, GWL_STYLE, saved_style_ & ~WS_OVERLAPPEDWINDOW);
    SetWindowPos(hwnd, HWND_TOP, monitor.rcMonitor.left, monitor.rcMonitor.top,
                 monitor.rcMonitor.right - monitor.rcMonitor.left,
                 monitor.rcMonitor.bottom - monitor.rcMonitor.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLong(hwnd, GWL_STYLE, saved_style_);
    SetWindowPos(hwnd, nullptr, saved_rect_.left, saved_rect_.top,
                 saved_rect_.right - saved_rect_.left,
                 saved_rect_.bottom - saved_rect_.top,
                 SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
  is_full_screen_ = full_screen;
}

// Opens [utf8_path] in Explorer. ShellExecute returns a value > 32 on success.
bool FlutterWindow::OpenFolder(const std::string& utf8_path) {
  int length = MultiByteToWideChar(CP_UTF8, 0, utf8_path.c_str(), -1, nullptr, 0);
  if (length <= 0) {
    return false;
  }
  std::wstring path(length, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8_path.c_str(), -1, path.data(), length);
  HINSTANCE done = ShellExecuteW(GetHandle(), L"explore", path.c_str(),
                                 nullptr, nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(done) > 32;
}

// Hides the mouse pointer over the app (touch kiosk). ShowCursor keeps a
// display counter: the pointer is hidden while it's below 0.
void FlutterWindow::SetCursorHidden(bool hidden) {
  if (hidden == cursor_hidden_) {
    return;
  }
  if (hidden) {
    while (ShowCursor(FALSE) >= 0) {
    }
  } else {
    while (ShowCursor(TRUE) < 0) {
    }
  }
  cursor_hidden_ = hidden;
}

void FlutterWindow::OnDestroy() {
  kiosk_channel_ = nullptr;
  SetCursorHidden(false);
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
