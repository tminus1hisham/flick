#ifndef RUNNER_MEDIA_H_
#define RUNNER_MEDIA_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// System Media Transport Controls on channel "flick/media": the Windows media
// flyout, hardware media keys and Bluetooth headset buttons control the player
// while the window is unfocused or in picture-in-picture. Dart sends `update`
// and `clear`; button presses go back as `command`.
class MediaControls {
 public:
  MediaControls(flutter::BinaryMessenger* messenger, HWND window);
  ~MediaControls();

  // Button presses arrive on a background thread and are posted here as a
  // private window message so the channel is only used on the platform thread.
  std::optional<LRESULT> HandleMessage(HWND hwnd, UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  struct Impl;  // Keeps C++/WinRT out of the header.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<Impl> impl_;
};

#endif  // RUNNER_MEDIA_H_
