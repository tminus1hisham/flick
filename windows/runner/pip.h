#ifndef RUNNER_PIP_H_
#define RUNNER_PIP_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// Desktop picture-in-picture on channel "flick/pip": the main window becomes a
// small frameless, always-on-top, aspect-locked window in a corner of its
// monitor, and goes back to its saved placement and style on exit.
class DesktopPip {
 public:
  DesktopPip(flutter::BinaryMessenger* messenger, HWND window);
  ~DesktopPip();

  // True from the start of Enter until Exit finishes: the window is, or is
  // becoming, the frameless mini player.
  bool InMiniMode() const { return active_ || entering_; }

  // Window messages the mini window changes: no frame, a smaller minimum
  // size and the video's aspect ratio while resizing.
  std::optional<LRESULT> HandleMessage(HWND hwnd, UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  bool Enter(double aspect);
  bool Exit();
  void Notify(bool active);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  HWND window_;
  bool active_ = false;
  bool entering_ = false;
  double aspect_ = 16.0 / 9.0;
  LONG style_ = 0;
  WINDOWPLACEMENT placement_{sizeof(WINDOWPLACEMENT)};
  // Where the user last left the mini window this session.
  std::optional<RECT> last_;
};

#endif  // RUNNER_PIP_H_
