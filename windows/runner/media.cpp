#include "media.h"

#include <flutter/standard_method_codec.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>

#include <cstdint>
#include <string>

using flutter::EncodableMap;
using flutter::EncodableValue;
namespace wm = winrt::Windows::Media;

namespace {

// Private message carrying a button press from the WinRT thread to ours.
constexpr UINT kCommand = WM_APP + 0x4d;

enum Action : WPARAM { kPlay, kPause, kNext, kForward, kBackward, kStop, kSeekTo };

const char* Name(WPARAM action) {
  switch (action) {
    case kPlay: return "play";
    case kPause: return "pause";
    case kNext: return "next";
    case kForward: return "seekForward";
    case kBackward: return "seekBackward";
    case kStop: return "stop";
    default: return "seekTo";
  }
}

std::optional<std::string> Text(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  if (it == map.end()) return std::nullopt;
  if (const auto* value = std::get_if<std::string>(&it->second)) return *value;
  return std::nullopt;
}

int64_t Number(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  if (it == map.end()) return 0;
  if (const auto* value = std::get_if<int32_t>(&it->second)) return *value;
  if (const auto* value = std::get_if<int64_t>(&it->second)) return *value;
  return 0;
}

bool Flag(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  if (it == map.end()) return false;
  const auto* value = std::get_if<bool>(&it->second);
  return value && *value;
}

}  // namespace

struct MediaControls::Impl {
  HWND window;
  wm::SystemMediaTransportControls smtc{nullptr};
  winrt::event_token pressed{};
  winrt::event_token seek{};
  std::string title, subtitle, artwork;
  bool shown = false;

  // False when SMTC isn't available; every call then does nothing.
  bool Attach() {
    if (smtc) return true;
    try {
      auto interop = winrt::get_activation_factory<wm::SystemMediaTransportControls,
                                                   ISystemMediaTransportControlsInterop>();
      winrt::check_hresult(interop->GetForWindow(
          window, winrt::guid_of<wm::SystemMediaTransportControls>(), winrt::put_abi(smtc)));
      // These fire on a background thread: capture only the window handle.
      const HWND hwnd = window;
      pressed = smtc.ButtonPressed([hwnd](auto&&, wm::SystemMediaTransportControlsButtonPressedEventArgs const& args) {
        switch (args.Button()) {
          case wm::SystemMediaTransportControlsButton::Play: PostMessage(hwnd, kCommand, kPlay, 0); break;
          case wm::SystemMediaTransportControlsButton::Pause: PostMessage(hwnd, kCommand, kPause, 0); break;
          case wm::SystemMediaTransportControlsButton::Next: PostMessage(hwnd, kCommand, kNext, 0); break;
          case wm::SystemMediaTransportControlsButton::FastForward: PostMessage(hwnd, kCommand, kForward, 0); break;
          case wm::SystemMediaTransportControlsButton::Rewind: PostMessage(hwnd, kCommand, kBackward, 0); break;
          case wm::SystemMediaTransportControlsButton::Stop: PostMessage(hwnd, kCommand, kStop, 0); break;
          default: break;
        }
      });
      seek = smtc.PlaybackPositionChangeRequested(
          [hwnd](auto&&, wm::PlaybackPositionChangeRequestedEventArgs const& args) {
            const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                                args.RequestedPlaybackPosition())
                                .count();
            PostMessage(hwnd, kCommand, kSeekTo, static_cast<LPARAM>(ms));
          });
      return true;
    } catch (...) {
      Detach();
      return false;
    }
  }

  void Detach() {
    try {
      if (smtc) {
        if (pressed.value) smtc.ButtonPressed(pressed);
        if (seek.value) smtc.PlaybackPositionChangeRequested(seek);
        smtc.IsEnabled(false);
      }
    } catch (...) {
    }
    smtc = nullptr;
    pressed = {};
    seek = {};
    title.clear();
    subtitle.clear();
    artwork.clear();
    shown = false;
  }

  void Update(const EncodableMap& args) {
    if (!Attach()) return;
    try {
      const std::string new_title = Text(args, "title").value_or("");
      const std::string new_subtitle = Text(args, "subtitle").value_or("");
      const std::string new_artwork = Text(args, "artwork").value_or("");
      const bool playing = Flag(args, "playing");
      const int64_t duration = Number(args, "durationMs");
      const int64_t position = Number(args, "positionMs");

      smtc.IsEnabled(true);
      smtc.IsPlayEnabled(true);
      smtc.IsPauseEnabled(true);
      smtc.IsNextEnabled(Flag(args, "canNext"));
      smtc.PlaybackStatus(playing ? wm::MediaPlaybackStatus::Playing
                                  : wm::MediaPlaybackStatus::Paused);

      // Position updates are frequent; rewrite the card only when it changes.
      if (!shown || new_title != title || new_subtitle != subtitle || new_artwork != artwork) {
        auto updater = smtc.DisplayUpdater();
        updater.Type(wm::MediaPlaybackType::Video);
        auto video = updater.VideoProperties();
        video.Title(winrt::to_hstring(new_title));
        video.Subtitle(winrt::to_hstring(new_subtitle));
        updater.Thumbnail(nullptr);
        if (!new_artwork.empty()) {
          try {
            updater.Thumbnail(winrt::Windows::Storage::Streams::RandomAccessStreamReference::
                                  CreateFromUri(winrt::Windows::Foundation::Uri(
                                      winrt::to_hstring(new_artwork))));
          } catch (...) {
            // A bad artwork URL only costs the picture.
          }
        }
        updater.Update();
        title = new_title;
        subtitle = new_subtitle;
        artwork = new_artwork;
        shown = true;
      }

      using ms = std::chrono::milliseconds;
      wm::SystemMediaTransportControlsTimelineProperties timeline;
      timeline.StartTime(ms(0));
      timeline.MinSeekTime(ms(0));
      timeline.EndTime(ms(duration));
      timeline.MaxSeekTime(ms(duration));
      timeline.Position(ms(position));
      smtc.UpdateTimelineProperties(timeline);
    } catch (...) {
      // SMTC is a convenience; never let it break playback.
    }
  }
};

MediaControls::MediaControls(flutter::BinaryMessenger* messenger, HWND window)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "flick/media", &flutter::StandardMethodCodec::GetInstance())),
      impl_(std::make_unique<Impl>()) {
  impl_->window = window;
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        const std::string& method = call.method_name();
        if (method == "update") {
          if (const auto* args = std::get_if<EncodableMap>(call.arguments())) impl_->Update(*args);
          result->Success();
        } else if (method == "clear") {
          impl_->Detach();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

MediaControls::~MediaControls() {
  channel_->SetMethodCallHandler(nullptr);
  impl_->Detach();
}

std::optional<LRESULT> MediaControls::HandleMessage(HWND, UINT message, WPARAM wparam,
                                                    LPARAM lparam) {
  if (message != kCommand) return std::nullopt;
  // Drop presses that were already queued when SMTC was cleared.
  if (impl_->smtc) {
    EncodableMap args{{EncodableValue("action"), EncodableValue(Name(wparam))}};
    if (wparam == kSeekTo) args[EncodableValue("positionMs")] = EncodableValue(static_cast<int64_t>(lparam));
    channel_->InvokeMethod("command", std::make_unique<EncodableValue>(args));
  }
  return 0;
}
