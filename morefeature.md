# More features

The work list for Flick feature batches. Each item can be picked up by its own session or agent. This copy, in the main checkout, is the only one that gets status updates. It is deliberately not committed, so a worktree has to open it by this absolute path: `C:\Users\PC\Desktop\obed\stremio\morefeature.md`.

## How to work on an item

1. Read the repo's `CLAUDE.md` and the shared spec: `git show player-tools:design/player-tools.md`.
2. Check the Status column. Take an item marked **Open** and change it to **Taken: `<your session or branch>`** before you start. Skip anything already taken.
3. Work on the item's branch in its own worktree, based on `player-tools`. If the base has moved, merge it in.
4. Change only your item. Keep your edits to `lib/screens/player.dart` small, because every item touches that file: put logic and widgets in the files named below, and replace only your own stub.
5. Finish by running the item's gates, committing on your branch and marking it **Ready to merge** with the commit hash. Don't merge into `main` or `player-tools`.

Rules for every item:

- No new packages. Afterglow tokens only; no `showDialog`, `SnackBar` or spinners. 48 dp targets, spoken labels, no clipping at 1.3× text, honour reduced motion.
- `PlayerScreen` can't be pumped in widget tests. Test pure helpers and standalone widgets. Say which wiring has no test.
- Don't run `dart format` except on `lib/screens/player.dart`.
- A fix or rule with a test must fail with its code set aside; report that it did.
- Don't drive the user's phone or install anything without asking.
- Every item's common gates: `flutter analyze lib test` is clean, `python ~/.claude/skills/build-mobile/scripts/gates.py .` reports zero violations, and the item's named tests pass. The full test run happens once, at merge.

## Keeping the items coherent

`stremio-bc` tracks the sessions and maintains this section. Message it if a rule here doesn't fit your item, or if you need a hook that another item also touches.

**The base has landed:** `player-tools` is at `2349f97`. Commit your work, then run `git merge player-tools` in your worktree before you edit `lib/screens/player.dart`: git refuses the merge while that file has uncommitted edits. Item branches cut before this have no stubs.

**Codex is out until Nov 8, 2026, 11:08 PM** (usage limit). The user told `stremio-09` that Claude takes the visual work for the player tools, so don't wait for Codex or ask again. Build rows from the shared widgets in `lib/screens/player_tools.dart`. That answer covers this batch only. Work under "Later" needs its own answer from your user if it adds new visual design.

**Keep your code together.** Put your item's fields and methods next to your own stub, because Dart allows fields anywhere in a class. Elsewhere in `player.dart`, add only one-line hooks. This keeps the six diffs apart.

**Shared spots:**

| Spot | Items | Rule |
|---|---|---|
| `_setVolume` | Sleep, Swipe | It's the only path for viewer volume changes. Sleep hooks in here to treat a change as the new base. Sleep's fade calls `_player.setVolume` directly: through `_setVolume`, each fade step would become the new base, and `_unmutedVolume` would be overwritten at 0. Swipe always calls `_setVolume`. |
| `_touchControls` Stack | Swipe, Lock | Swipe goes inside the existing `LayoutBuilder` and reuses its `top` and `bottom`. Lock's layer stays the last child, so it sits above Swipe and the double-tap layer. |
| `_open` | Sync, Chapters | Four callers, and Retry is one of them. Chapters can reset here. Sync must not reset unconditionally, because it has to survive Retry. |
| `_loadSegments` | Chapters | It returns early when the setting is off, when there's no IMDb ref and when the lookup is null. The chapter fallback has to run past the no-ref and null-lookup returns, and stay off when `skipSegments` is off. |
| `_upNext` and completion | Sleep | Sleep only. "End of this video" also has to stop the movie queue's auto-advance, not only Up Next. |
| `_commit`, `_leaveForMovie` | Sleep, Lock | The next-episode and movie handoff. Sleep adds a one-line `sleepTimer.handOff()` just before the pop, so a deadline that passes between players pauses the next one once it has started. Lock has to survive the same handoff. |
| Tool rows | All | The sheet's builder runs once, so any row whose value changes has to rebuild itself: a `ValueListenableBuilder` around `ToolRow`, or a small `StatefulWidget` like Sleep's row with its own ticker. |
| `lib/state.dart` | Fit, Swipe | Put `videoFit` directly after `autoSkip`'s save method, and `swipeControls` directly before `skipSegments`' doc comment. |

**Builds.** Only Swipe changes Kotlin and needs an APK. Concurrent Gradle builds have failed on shared locks here, so no other item should build one. Everyone else runs analyze, the gates and their named tests.

**Memory.** On 2026-11-06, with about ten sessions running, the machine had 1.7 GB of RAM free out of 15.8 GB. Run only your named test files, never the full suite, and don't run tests and analyze at the same time. Don't start an emulator or a Windows build while this many sessions are active.

**Agents.** Claim an item here before spawning for it, one item per agent. `isolation: "worktree"` branches from the current checkout's HEAD, which is `main`, so the agent must check out or merge `player-tools` first.

**Merged into `main`: `cba64ea` (2026-11-08, on the user's word; full run 1055/1055; not pushed).** Still owed: all device acceptance. (`videoFit` and `swipeControls` are already classified on `backup-restore`.)

**Merge order:** Fit, Sync, Chapters, Sleep, Swipe, Lock. The smallest diffs go first. Sleep goes before Swipe so the `_setVolume` hook exists, and Lock goes last so it can be checked on top of Swipe. `stremio-7e` integrates into `player-tools` (took over from `stremio-09` on 2026-11-08), so message it when your item is **Ready to merge**. The full test run happens once, after the last merge. Merging into `main` needs the user's word.

## Batch 1: player tools

Base branch: `player-tools`. Shared visual widgets: `lib/screens/player_tools.dart`.

| # | Item | Branch | Platforms | Status |
|---|---|---|---|---|
| 1 | Picture fit | `player-fit` | Phone, TV | **Merged into `player-tools`: `01e5dc4`** (`stremio-2e`) |
| 2 | Sleep timer | `player-sleep` | Phone, TV | **Merged into `player-tools`: `4a56d7d`** (`stremio-7e`) |
| 3 | Touch lock | `player-lock` | Phone | **Merged into `player-tools`: `e5de7e5`** (on top of Swipe) |
| 4 | Audio sync | `player-sync` | Phone, TV | **Merged into `player-tools`: `697551e`** (`stremio-fd`) |
| 5 | Chapters | `player-chapters` | Phone, TV | **Merged into `player-tools`: `e0a4afc`** (`stremio-7e`) |
| 6 | Swipe brightness and volume | `player-swipe` | Phone | **Merged into `player-tools`: `c11ba5b`** (`stremio-7e`; Kotlin 61 pass, APK built) |

### 1. Picture fit
- **Do:** Fit, Fill and Stretch, saved as `Settings.videoFit`, applied with `_video.currentState?.update(fit:)`. Confirm in media_kit's source that the fullscreen route picks it up. Fill the `_fitRow` stub.
- **Files:** `lib/state.dart`, `lib/screens/player.dart`, test in `test/player_tools_test.dart`.
- **Done when:** the choice persists and reloads, a bad saved value reads as Fit, a failed save keeps the picture and shows the notice, TV works by D-pad.

### 2. Sleep timer
- **Do:** `lib/sleep_timer.dart` with an injected clock: choices, time left, fade level over the last 30 s, expiry. Wire the fade, pause, restored volume and toast. "End of this video" stops Up Next's countdown and autoplay. Fill the `_sleepRow` stub.
- **Files:** `lib/sleep_timer.dart`, `lib/screens/player.dart`, test in `test/sleep_timer_test.dart`.
- **Done when:** tests cover the fade curve, Off during the fade, a volume change during the fade, an expired deadline on open, surviving an episode change, and end-of-video blocking Up Next (check `lib/upnext.dart`).

### 3. Touch lock
- **Do:** `_locked` state, a layer over the page and inside `_touchControls`, `LockOverlay` from the shared widgets, Back swallowed in both routes, auto-unlock on `_error`, hidden in PiP. Fill the `_lockRow` stub.
- **Files:** `lib/screens/player.dart`, test in `test/player_lock_test.dart`.
- **Done when:** widget tests show touches can't reach a button underneath, the 800 ms hold unlocks, an early release doesn't, TalkBack activation unlocks, reduced motion has no fill growth, and the lock decision is a tested helper.

### 4. Audio sync
- **Do:** `lib/audio_sync.dart` with the clamp, the label and a serialized writer that drops stale values. Follow how `sub-delay` is written (`lib/screens/player.dart:606`). Reset on a new video, keep on Retry. Fill the `_syncRow` stub.
- **Files:** `lib/audio_sync.dart`, `lib/screens/player.dart`, test in `test/audio_sync_test.dart`.
- **Done when:** tests cover ±5 s bounds, labels, stale writes dropped, failure keeping the old value with Retry.

### 5. Chapters
- **Do:** `lib/chapters.dart`: `parseChapters`, `currentChapter`, `chapterSegments`. Read `chapter-list` the way `track-list` is read. Merge the skip fallback in `_loadSegments` (IntroDB always wins, and it still runs when the lookup is empty or off the network). TV notches on the progress bar in `lib/screens/tv_player.dart`. Fill the `_chaptersRow` stub.
- **Files:** `lib/chapters.dart`, `lib/screens/player.dart`, `lib/screens/tv_player.dart`, test in `test/chapters_test.dart`.
- **Done when:** tests cover malformed JSON, untitled chapters, the title matches and their non-matches ("Operation", "Introduction to" must not match), the 3 min limit, IntroDB winning, the row's under-2 rule.

### 6. Swipe brightness and volume
- **Do:** a `VerticalDragGestureRecognizer` layer in `_touchControls`, the zone and level helpers in `lib/swipe_controls.dart`, `GestureHud` from the shared widgets, a brightness method on the native side with restore on close, and the `Settings.swipeControls` row in Settings' Playback stop.
- **Files:** `lib/swipe_controls.dart`, `lib/screens/player.dart`, `lib/state.dart`, `lib/screens/settings.dart`, `android/app/src/main/kotlin/dev/local/flick/MainActivity.kt`, test in `test/swipe_controls_test.dart`.
- **Done when:** tests cover the zones (edges and bars excluded, sides picked correctly), hysteresis, the level maths and clamp, a tap and a double tap still reaching their layers, the setting off, and the debug APK builds.

## Other work in progress

These aren't part of the player batch. They branch from `main`. Claims made under "Later" below stand. Finish the same way: run the gates, commit on your branch, mark it **Ready to merge** with the hash, and don't merge. Touch `lib/screens/player.dart` only with one-line hooks, away from the stubs.

| Work | Branch | Status |
|---|---|---|
| Bring `cross-platform` up to date with `main`, on that branch | `cross-platform` | **Done: `e276820`, not pushed. No Windows build run. `stremio-f2` next fixes the torrent race on Windows there** |
| Settings dial critic findings (`improvements.md` item 22), without the second critic round | `settings-dial-findings` | **Merged into `main`: `616c53d`** (`stremio-ee`; tree identical to `e56865e`, full run 1082/1082; critic round 1 FAIL stands, Codex re-review owed; moves `LedgerSwitch` 4 dp right, adds `LedgerRow.detail` and `Unfold`; `backup-restore` will then also conflict in `sources.dart`) |
| Max bitrate setting (`improvements.md` item 19) | `max-bitrate` | **Merged into `main`: `8686672`** (`stremio-ee`; full run 1069/1069; key `maxQuality` goes in `backupKeys`) |
| Audio preference and output (`improvements.md` item 18): original-language audio, stereo output | `audio-output` | **Merged into `main`: `54eaf40`** (`stremio-ee`; tree identical to `c708eb2`, full run 1084/1084; `stereoAudio` is device-only for Backup; the `audio-channels` line has no test) |
| Smarter subtitles (`improvements.md` item 17): foreign-only, forced, clean SDH | `smart-subtitles` | **Merged into `main`: `5a91452`** (`stremio-ee`; full run on main 1090/1090; SDH filter checked on Windows libmpv only, not Android; three keys go in `backupKeys`) |

**Gradle queue.** Swipe finished its run on 2026-11-08 (61 tests pass, APK built); the slot is free. Swipe's APK, Mobile data controls' `:app:testDebugUnitTest`, Backup's Kotlin compile and `open-links`' build are the only Gradle runs in this round, in that order. Run one at a time. Each session tells `stremio-bc` before it starts and when it finishes. On 2026-11-08 Swipe and Mobile data controls had stopped, so Backup took the first slot.

**`MainActivity.kt`.** Swipe adds a brightness method, Backup adds three lines and `open-links` adds intent handling. Keep each to its own block, so they merge cleanly.

**New preference keys.** Once `backup-restore` is merged, `test/backup_test.dart` fails on any literal prefs key that isn't classified in `lib/backup.dart`. Add one line to `backupKeys` or `deviceOnlyKeys`, as the failure message says. Keep keys literal, because a key passed through a variable isn't caught.

## Later: not started

Suggested on 2026-11-06. No spec yet. Each is a separate piece of work.

- **Watched state and next episode.** **Taken: `stremio-13` / `watched-state`.** History drops a video at 95%, so Watch Now returns to episode 1 once nothing is unfinished (`lib/screens/watch_now.dart:14`). Do this first.
- **Backup and restore to a file.** **`stremio-f5` / `backup-restore`: main merged (`08da228`), merges into `main` cleanly; `videoFit`, `swipeControls`, `maxQuality` classified; Kotlin 62/0 failures on the merged code (`4b97cb2`); critic round 2 on Sonnet FAIL (distinct 7, motion 7), waiting on the user.** My List, sources, history and settings are lost on uninstall.
- **Mobile data controls.** **Taken: `stremio-03` / `data-controls`.** Ask, 720p only or block on metered; no torrent upload on metered; a per-session data counter.
- **Open with Flick.** **Taken: `stremio-09` agent / `open-links`.** Magnet links, `.torrent` files, video URLs and the share sheet.
- **One-tap addon install.** **Taken: `stremio-09` agent / `open-links`.** Through `stremio://` links.
- **Add a source from your phone.** The TV shows a QR code that opens a small page on the local network.
- **Launcher shortcuts** for Continue Watching, Downloads and Live.
- **Smart downloads.** A whole season, or the next few episodes on Wi-Fi. Depends on watched state.
- **New-episode alerts for My List.** Builds on the Upcoming schedule (`improvements.md` item 19).
- **Live favourites and reminders.** First check whether the Live feed lists games far enough ahead.
