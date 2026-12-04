#include "pip.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <string>

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

// Windows 11 corner preference; older SDKs lack the names and older systems
// ignore the attribute.
constexpr DWORD kCornerPreference = 33;  // DWMWA_WINDOW_CORNER_PREFERENCE
constexpr int kCornerDefault = 0, kCornerRound = 2;

int Scale(int dp, UINT dpi) { return MulDiv(dp, dpi, 96); }

bool OnSomeMonitor(const RECT& rect) {
  return MonitorFromRect(&rect, MONITOR_DEFAULTTONULL) != nullptr;
}

}  // namespace

DesktopPip::DesktopPip(flutter::BinaryMessenger* messenger, HWND window)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "flick/pip", &flutter::StandardMethodCodec::GetInstance())),
      window_(window) {
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        const std::string& method = call.method_name();
        if (method == "supported") {
          result->Success(EncodableValue(true));
        } else if (method == "active") {
          result->Success(EncodableValue(active_));
        } else if (method == "enter") {
          double aspect = 16.0 / 9.0;
          if (const auto* args = std::get_if<EncodableMap>(call.arguments())) {
            auto it = args->find(EncodableValue("aspect"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<double>(&it->second)) aspect = *value;
            }
          }
          result->Success(EncodableValue(Enter(aspect)));
        } else if (method == "exit") {
          result->Success(EncodableValue(Exit()));
        } else if (method == "drag") {
          // Answer first: the move loop runs until the button is released.
          result->Success();
          if (!active_) return;
          ReleaseCapture();
          SendMessage(window_, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
        } else if (method == "resize") {
          const auto* edge = std::get_if<int32_t>(call.arguments());
          result->Success();
          if (!active_ || !edge || *edge < HTLEFT || *edge > HTBOTTOMRIGHT) return;
          POINT cursor;
          GetCursorPos(&cursor);
          ReleaseCapture();
          SendMessage(window_, WM_NCLBUTTONDOWN, *edge, MAKELPARAM(cursor.x, cursor.y));
        } else {
          result->NotImplemented();
        }
      });
}

DesktopPip::~DesktopPip() { channel_->SetMethodCallHandler(nullptr); }

bool DesktopPip::Enter(double aspect) {
  if (active_) return true;
  if (!(aspect > 0)) aspect = 16.0 / 9.0;
  aspect_ = std::clamp(aspect, 0.5, 2.5);
  placement_.length = sizeof(WINDOWPLACEMENT);
  if (!GetWindowPlacement(window_, &placement_)) return false;
  style_ = GetWindowLong(window_, GWL_STYLE);
  if (IsZoomed(window_)) ShowWindow(window_, SW_RESTORE);

  const UINT dpi = GetDpiForWindow(window_);
  RECT rect;
  if (last_ && OnSomeMonitor(*last_)) {
    // Keep the width the user chose; the height follows this video.
    rect = *last_;
    rect.bottom = rect.top + static_cast<LONG>((rect.right - rect.left) / aspect_);
  } else {
    MONITORINFO monitor{sizeof(MONITORINFO)};
    GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &monitor);
    const RECT& work = monitor.rcWork;
    int width, height;
    if (aspect_ >= 1) {
      width = std::clamp(static_cast<int>((work.right - work.left) * 0.25),
                         Scale(320, dpi), Scale(560, dpi));
      height = static_cast<int>(width / aspect_);
    } else {
      height = std::clamp(static_cast<int>((work.bottom - work.top) * 0.4),
                          Scale(280, dpi), Scale(520, dpi));
      width = static_cast<int>(height * aspect_);
    }
    const int margin = Scale(24, dpi);
    rect = {work.right - margin - width, work.bottom - margin - height,
            work.right - margin, work.bottom - margin};
  }

  // Set before the frame changes so WM_NCCALCSIZE drops the frame.
  active_ = true;
  SetWindowLong(window_, GWL_STYLE,
                (style_ & ~(WS_CAPTION | WS_MAXIMIZEBOX | WS_MAXIMIZE)) | WS_THICKFRAME);
  SetWindowPos(window_, HWND_TOPMOST, rect.left, rect.top, rect.right - rect.left,
               rect.bottom - rect.top, SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  DwmSetWindowAttribute(window_, kCornerPreference, &kCornerRound, sizeof(kCornerRound));
  Notify(true);
  return true;
}

bool DesktopPip::Exit() {
  if (!active_) return true;
  RECT rect;
  if (GetWindowRect(window_, &rect)) last_ = rect;
  active_ = false;
  SetWindowLong(window_, GWL_STYLE, style_);
  SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
  DwmSetWindowAttribute(window_, kCornerPreference, &kCornerDefault, sizeof(kCornerDefault));
  SetWindowPlacement(window_, &placement_);
  SetForegroundWindow(window_);
  Notify(false);
  return true;
}

void DesktopPip::Notify(bool active) {
  channel_->InvokeMethod("changed", std::make_unique<EncodableValue>(active));
}

std::optional<LRESULT> DesktopPip::HandleMessage(HWND hwnd, UINT message,
                                                 WPARAM wparam, LPARAM lparam) {
  if (!active_) return std::nullopt;
  switch (message) {
    case WM_NCCALCSIZE:
      // The client area is the whole window: no title bar or border.
      if (wparam) return 0;
      break;
    case WM_GETMINMAXINFO: {
      const UINT dpi = GetDpiForWindow(hwnd);
      const int width = aspect_ >= 1 ? Scale(240, dpi) : static_cast<int>(Scale(240, dpi) * aspect_);
      auto info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize = {width, static_cast<LONG>(width / aspect_)};
      return 0;
    }
    case WM_SIZING: {
      // Keep the video's shape whichever edge or corner is dragged.
      auto rect = reinterpret_cast<RECT*>(lparam);
      const LONG width = rect->right - rect->left, height = rect->bottom - rect->top;
      switch (wparam) {
        case WMSZ_TOP:
        case WMSZ_BOTTOM:
          rect->right = rect->left + static_cast<LONG>(height * aspect_);
          break;
        case WMSZ_TOPLEFT:
        case WMSZ_TOPRIGHT:
          rect->top = rect->bottom - static_cast<LONG>(width / aspect_);
          break;
        default:  // Left, right and the bottom corners.
          rect->bottom = rect->top + static_cast<LONG>(width / aspect_);
      }
      return TRUE;
    }
  }
  return std::nullopt;
}
