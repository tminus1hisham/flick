#include "pip.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cstdarg>
#include <cstdio>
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

// The supervisor copies the engine's stderr into flick.log.
void Log(const char* format, ...) {
  char text[256];
  va_list args;
  va_start(args, format);
  vsnprintf(text, sizeof(text), format, args);
  va_end(args);
  fprintf(stderr, "flick-pip %s\n", text);
  fflush(stderr);
  OutputDebugStringA(text);
}

std::string Describe(HWND window) {
  RECT rect{};
  GetWindowRect(window, &rect);
  char text[160];
  snprintf(text, sizeof(text), "rect=%ld,%ld %ldx%ld style=0x%lx zoomed=%d iconic=%d",
           rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top,
           static_cast<unsigned long>(GetWindowLong(window, GWL_STYLE)),
           IsZoomed(window) ? 1 : 0, IsIconic(window) ? 1 : 0);
  return text;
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
  Log("enter from %s saved showCmd=%u normal=%ldx%ld", Describe(window_).c_str(),
      placement_.showCmd, placement_.rcNormalPosition.right - placement_.rcNormalPosition.left,
      placement_.rcNormalPosition.bottom - placement_.rcNormalPosition.top);
  // Leaving a maximized window sends a size message that is not a user choice.
  entering_ = true;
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
  entering_ = false;
  Notify(true);
  return true;
}

bool DesktopPip::Exit() {
  if (!active_) return true;
  RECT rect;
  if (GetWindowRect(window_, &rect)) last_ = rect;
  Log("exit from %s", Describe(window_).c_str());
  active_ = false;
  // Without WS_MAXIMIZE: a window that already reports itself maximized
  // ignores SW_SHOWMAXIMIZED below and stays mini-player sized with a frame.
  SetWindowLong(window_, GWL_STYLE, style_ & ~(WS_MAXIMIZE | WS_MINIMIZE));
  SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
  DwmSetWindowAttribute(window_, kCornerPreference, &kCornerDefault, sizeof(kCornerDefault));

  // Never restore to a minimized state, to a window that is itself mini-player
  // sized, or to a place no monitor shows (a monitor unplugged meanwhile).
  WINDOWPLACEMENT restore = placement_;
  restore.length = sizeof(WINDOWPLACEMENT);
  if (restore.showCmd != SW_SHOWMAXIMIZED) restore.showCmd = SW_SHOWNORMAL;
  const UINT dpi = GetDpiForWindow(window_);
  const RECT& normal = restore.rcNormalPosition;
  if (!OnSomeMonitor(normal) || normal.right - normal.left < Scale(480, dpi)) {
    MONITORINFO monitor{sizeof(MONITORINFO)};
    GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &monitor);
    const RECT& work = monitor.rcWork;
    const int width = (work.right - work.left) * 3 / 4;
    const int height = (work.bottom - work.top) * 3 / 4;
    restore.rcNormalPosition = {work.left + ((work.right - work.left) - width) / 2,
                                work.top + ((work.bottom - work.top) - height) / 2,
                                work.left + ((work.right - work.left) + width) / 2,
                                work.top + ((work.bottom - work.top) + height) / 2};
    restore.showCmd = SW_SHOWNORMAL;
    Log("exit: saved placement unusable, centring");
  }
  SetWindowPlacement(window_, &restore);
  if (IsIconic(window_)) ShowWindow(window_, SW_RESTORE);

  // The Flutter view is a child window: make sure it fills the restored frame
  // even if no size message reached it while the frame was changing.
  RECT client;
  if (HWND view = GetWindow(window_, GW_CHILD); view && GetClientRect(window_, &client)) {
    MoveWindow(view, client.left, client.top, client.right - client.left,
               client.bottom - client.top, TRUE);
  }
  SetForegroundWindow(window_);
  Notify(false);

  GetWindowRect(window_, &rect);
  // Restored means larger than the mini player it left (a 480 px mini window
  // passed a fixed 480 px check while still small).
  const bool restored = !IsIconic(window_) && last_ &&
                        rect.right - rect.left > last_->right - last_->left;
  Log("exit to %s restored=%d", Describe(window_).c_str(), restored ? 1 : 0);
  return restored;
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
