# Player tools: brief and spec delta

**Presentation update (2026-11-16):** [Cinematic controls](cinematic-controls.md) supersedes the sheet geometry and stacked-control descriptions below. Tools now has an index and one detail view, Chapters stays in that surface, and Windows/TV use anchored popovers. Playback, persistence and safety behavior described below remains applicable.

Six player improvements that share one entry point. Follows `design/RULES.md`. Uses the existing Afterglow tokens and kit: no new directions, presets or packages.

## Users and jobs

- A viewer on a 20:9 phone wants a film to fill the screen without black bars.
- A viewer falling asleep wants playback to stop by itself.
- A viewer with a phone in a pocket, or handing it to a child, wants stray touches ignored.
- A viewer whose release has drifting audio wants to correct it without leaving.
- A viewer of a release with embedded chapters wants to jump between them, and to skip an intro IntroDB doesn't know.
- A viewer on a phone wants brightness and volume under a thumb.

## Entry point

A **tune** icon button ("Player tools") in the phone bottom bar and the TV control row. It opens `PlayerToolsPanel` through the existing `_sheet` / `showFlickSheet`, like Speed and Volume. Why a sheet: the phone bar already holds speed, volume, subtitles, next, fullscreen and PiP.

- Hidden on inline portrait Live, where the bar has no room. Available there once fullscreen.
- Rows, in order: Picture, Sleep timer, Audio sync, Chapters, Lock screen.
- Chapters is absent when a video has fewer than 2 chapters. Lock screen is phone only.
- The sheet scrolls (allowed to scroll: landscape phones are 360 dp tall).

## Features

### 1. Picture fit (phone, TV)
Three choices: **Fit** (`BoxFit.contain`, default), **Fill** (`cover`), **Stretch** (`fill`), as one selected-state segment. Applied through `VideoState.update(fit:)`, whose `VideoViewParameters` notifier is shared with media_kit's fullscreen route. mpv `panscan` does not apply here, because the texture is sized to the video.
Saved as `Settings.videoFit`; a failed save keeps the picture and uses `_controlNotice`.

### 2. Sleep timer (phone, TV)
Choices: Off, 15, 30, 60, 90 min, End of this video. The row's value shows the time left in tabular figures.
- Session-only global state, so it survives moving to the next episode. An expired deadline is cleared when a player opens.
- Over the last 30 s volume fades linearly to 0; then playback pauses, volume is restored and `_showToast` says "Paused by sleep timer". Turning it off during the fade restores volume at once. A volume change during the fade becomes the new base.
- "End of this video" stops at the end and blocks Up Next's countdown and autoplay.
- Pure logic in `lib/sleep_timer.dart` with an injected clock.

### 3. Touch lock (phone)
The Lock screen row closes the sheet and locks.
- An opaque layer takes every touch, over the page (Up Next, buffering, tracks) and inside media_kit's fullscreen route, because Up Next sits outside the controls layer.
- Any touch shows `LockChip` for 3 s. Hold it 800 ms to unlock: the fill grows linearly while held and snaps back on release (`stateDuration`). A haptic fires on success. Reduced motion: no fill growth, the label reads "Keep holding".
- TalkBack: a single activation unlocks. The screen reader's activation is already deliberate, and a hold has no accessible equivalent.
- Back while locked shows the chip and stays. Home is not blockable and is not treated as a failure.
- Unlocks by itself when an error or recovery screen appears, so recovery stays reachable. Hidden in PiP. Survives an automatic next-episode handoff; cleared when the viewer leaves playback.
- The chip also shows for 3 s on locking, or locking looks as if nothing happened.
- **Back guard:** a `PopEntry`, not a `PopScope`. media_kit's `exitFullscreen` goes through `maybePop`, and the player leaves fullscreen in the same tick it unlocks or commits to the next video, before any rebuild. `TouchLock.leave` opens the guard for those exits. media_kit's own `PopScope` calls `onExitFullscreen` on a refused pop too, so the player skips the page presentation while `holdsBack` is true; otherwise Back on a locked Live stream would rotate it.
- **Handoff:** `play` shares one `TouchLock` across its loop, so nothing global can go stale. A movie queue started from Downloads or a magnet opens a new `play`, so that handoff unlocks. There is no layer in the moment between one player popping and the next pushing.

### 4. Audio sync (phone, TV)
Earlier / Later in 100 ms steps, bounded to ±5 s, plus Reset, through mpv `audio-delay`. The label reads "In sync" or "+0.20 s · later". Same behaviour as subtitle timing: kept on Retry, reset for a new video. A failed write keeps the old value and shows Retry inline, as `SubtitleAdjustments` does. Writes are serialized; a stale queued value is dropped.

### 5. Chapters (phone, TV; never Live)
- Read mpv `chapter-list` the way `track-list` is read. Parse defensively: malformed means no chapters.
- A sheet list with title and start time, the current chapter marked with `SlashMarker`. Selecting one seeks through `_seekTo`. An untitled chapter reads "Chapter 3". The row, reading "3 of 12", opens the list as a second sheet over the tools: Back returns to the tools, and choosing a chapter closes both.
- TV draws 2 dp notches on its own progress bar.
- **Skip fallback:** when IntroDB has no intro or recap and `settings.skipSegments` is on, a chapter titled `intro`, `opening`, `op`, `recap` or `previously` (whole word, case-insensitive, at the start of the title) becomes that segment if it lasts at most 3 min and passes `_skippable`'s rules. IntroDB always wins.
- Pure logic in `lib/chapters.dart`.

### 6. Swipe brightness and volume (phone)
Vertical drag on the left half sets brightness, on the right half volume.
- Flick's own `VerticalDragGestureRecognizer` in `_touchControls`, not media_kit's flags, whose stock indicator can't match Afterglow. Translucent, so taps and double-tap seek still reach their layers.
- Starts only between the bars and at least 24 dp from each screen edge, so system back and the notification shade keep working. 12 dp hysteresis, then 1:1: 60% of the screen height is the full range.
- Off on inline portrait Live, while the panel or sheet is open, and in PiP. No gesture on TV.
- `GestureHud` shows the icon and a level bar while dragging, appears instantly, fades out with `stateDuration` 600 ms after release. Announces the final level once (`Volume 60%`). Reduced motion: no fade.
- Volume is the player's volume via `_setVolume`. Brightness is the activity window's `screenBrightness`, over a small native method. Restored to the system value (`-1`) when the player closes.
- Setting `Settings.swipeControls`, default on, row in the Playback stop.

### 7. Quality (phone, TV, desktop; not Live, downloads or direct links)
The row reads the quality playing. Its choices are the qualities the enabled sources offer for this video (Unknown left out, highest first). A pick closes the sheet and loads the best release at that quality through `StreamStarter.start(quality:)`, ranked by `rankStreams` for this connection. The current video plays until the new one opens at the same position; then "Switched to 720p". An explicit pick may exceed the automatic quality limit and doesn't count toward the automatic switch budget. Choices are disabled while a stream is starting, switching or retrying.

## State matrix

| Piece | Loading | Empty | Error | Offline | Success |
|---|---|---|---|---|---|
| Tools sheet | None: local state | Always has Picture | Per row | Works | Rows show current values |
| Picture fit | None | n/a | Save failure: picture kept, notice | Works | Selected segment |
| Sleep timer | None | Off | n/a: local only | Works | Time left; toast on firing |
| Touch lock | None | n/a | Auto-unlocks on a playback error | Works | Chip on touch |
| Audio sync | None: presses add up during a write, because disabling a step would move TV focus | "In sync" | Inline Retry | Works | Value label |
| Chapters | Row absent until known | Row absent under 2 | Parse failure reads as none | Works from local media | List with current mark |
| Quality | "Finding qualities…" | "No other quality found" | Toast "No 720p stream is working right now", current keeps playing | Cached list; the switch fails with the same toast | Current quality; toast once switched |
| Swipe | None | n/a | Brightness failure: gesture ignored silently, volume unaffected | Works | HUD with level |

## Haptics and motion

`selectionClick` on segment and stepper changes; `mediumImpact` on lock and unlock. No haptic while dragging. All durations from tokens, all honouring `MediaQuery.disableAnimationsOf`. The hold-to-unlock fill's 800 ms is a threshold rather than a transition, so it is a named constant beside the widget.

## Cuts (ponytail)

- cut: pinch to zoom → the Picture segment. Pinch collides with the double-tap and drag layers. Add it if the segment is hard to reach.
- cut: chapter ticks on the phone seek bar → the list. media_kit's seek bar is private and overlaying it means measuring its layout.
- cut: system volume → player volume. Needs no permission or package; the hardware buttons still control system volume.
- cut: per-title memory for fit and audio sync → one global fit, per-video sync. Add per-title if viewers ask.
- kept: a setting to turn swipes off, because a default-on gesture over the video can misfire.
- kept: TalkBack single-activation unlock, because accessibility isn't negotiable.

## Applied

- **ui-ux-pro-max:** `overflow-menu`, `touch-target-size`, `gesture-alternative` (Volume sheet and system brightness remain), `system-gestures` (edge exclusion), `drag-threshold`, `gesture-feedback`, `number-tabular`, `undo-support`, `contextual-live-badge-updates`, `reduced-motion`.
- **apple-design:** response on pointer-down; 1:1 tracking with no snap on grab; hysteresis before committing to a direction; multimodal causality (haptic on the commit frame); reduced motion means a gentler equivalent rather than no feedback.
- **emil-design-eng:** hold pattern (slow while deciding, fast release); no animation for high-frequency feedback (HUD appears instantly); multi-touch protection; never animate from `scale(0)`; only transform and opacity animate.

## Not verifiable here

No phone or TV is attached. `PlayerScreen` cannot be pumped in tests, so wiring inside it has no widget test; pure helpers and standalone widgets are tested instead. Feel, brightness, TalkBack and remote checks are device acceptance.
