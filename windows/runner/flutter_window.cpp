#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "placement.h"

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
  torrents_ = std::make_unique<Torrents>(flutter_controller_->engine()->messenger());
  pip_ = std::make_unique<DesktopPip>(flutter_controller_->engine()->messenger(), GetHandle());
  media_ = std::make_unique<MediaControls>(flutter_controller_->engine()->messenger(), GetHandle());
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
  torrents_ = nullptr;
  pip_ = nullptr;
  media_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // The mini player's frame, minimum size and aspect ratio come first.
  if (pip_) {
    if (auto result = pip_->HandleMessage(hwnd, message, wparam, lparam)) {
      return *result;
    }
  }

  if (media_) {
    if (auto result = media_->HandleMessage(hwnd, message, wparam, lparam)) {
      return *result;
    }
  }

  // Remember where the user leaves the window (not while it is the mini player
  // or fullscreen: SaveWindowPlacement skips those).
  if (!pip_ || !pip_->InMiniMode()) {
    switch (message) {
      case WM_EXITSIZEMOVE:
      case WM_CLOSE:
        SaveWindowPlacement(hwnd);
        break;
      case WM_SIZE:
        if (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED) SaveWindowPlacement(hwnd);
        break;
    }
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
    case WM_GETMINMAXINFO: {
      // The TV layout needs at least 960x540 logical pixels of client area.
      const UINT dpi = GetDpiForWindow(hwnd);
      RECT frame = {0, 0, MulDiv(960, dpi, 96), MulDiv(540, dpi, 96)};
      AdjustWindowRectExForDpi(&frame, GetWindowLong(hwnd, GWL_STYLE), FALSE,
                               GetWindowLong(hwnd, GWL_EXSTYLE), dpi);
      auto info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize = {frame.right - frame.left, frame.bottom - frame.top};
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
