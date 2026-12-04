# Player buttons and Episodes Resume panel: implementation plan

> For agentic workers: executed natively in the session (superpowers:executing-plans). Steps use `- [ ]`.

**Goal:** Remove the mouse box/ripple from the Windows/TV player bar, add a slash focus marker for keyboard/remote, rebuild the Episodes panel as the Resume panel, and give Episodes and Subtitles one side-panel shell.
**Architecture:** A new `PlayerBarButton` (own focus, hover, press, keyboard-modality marker) replaces `FocusFrame.button` for icon/disc buttons in `tv_player.dart` only. `FlickTv` gains the shared panel geometry. `EpisodesPanel` is rewritten in place, reusing `SlashMarker`, `NextMarker`, `NetImage`, `Skeleton`, history and the spoiler setting.
**Tech stack:** Flutter 3.41, no new packages.
**Spec:** `docs/superpowers/specs/2026-12-04-player-episodes-resume-design.md` (visual detail: `design/episodes-resume-codex.md`).

## Global constraints
- Afterglow tokens only. No ripples or spinners. Honour `MediaQuery.disableAnimationsOf`. 48 dp targets, with tooltips kept.
- `FocusFrame` and other screens stay unchanged.
- Don't run `dart format` except on `lib/screens/player.dart`.

## Review focus
1. After a mouse click, a bar button shows no box or marker; Tab or an arrow key then shows the marker. Pinned in Task 1.
2. A TV remote (key events only) always shows the marker on the focused button. Pinned in Task 1.
3. Hide spoilers blurs the Next thumbnail when that episode is unwatched. Pinned in Task 3.
4. A last episode (no next) or a next episode in another season shows no Next block in the current season. Pinned in Task 3.
5. An unreleased Next cannot be activated. Pinned in Task 3.

---

### Task 1: PlayerBarButton
**Files:** create `lib/kit/bar_button.dart`. Modify `lib/screens/tv_player.dart` (`_button`, new `episodesOpen` param) and `lib/screens/player.dart` (pass `episodesOpen: _episodesShowing`). Test: `test/bar_button_test.dart`.
**Produces:** `PlayerBarButton({required IconData icon, required String label, VoidCallback? onPressed, FocusNode? focusNode, bool disc = false, bool selected = false, bool open = false})`, and `keyboardModality` (`ValueListenable<bool>`: true after a key down, false after a pointer down; starts true on TV).
- [ ] Tests:
  - mouse hover → icon colour `textPrimary`, no `FocusTint`/box;
  - pointer down → scale 0.92 (disabled under reduced motion);
  - focused + key event → two `SlashMarker`s;
  - after a mouse tap while focused → zero `SlashMarker`s;
  - rest colour `textSecondary`;
  - disabled `textSecondary @38%`;
  - `open` → one bottom slash.
- [ ] Implement, and route `iconOnly`/`disc` buttons in `_button` through it.
- [ ] Run `flutter test test/bar_button_test.dart test/tv_player_test.dart test/desktop_controls_test.dart`. Commit.

### Task 2: Shared side-panel shell
**Files:** `lib/theme.dart` (`FlickTv.sidePanel(double screenWidth)` = min(440, w−48); `FlickTv.barClearance = 136`); `lib/kit/sidebar.dart` (`showPlaybackSidebar(..., aboveBar: false)`: when true and not phone, bottom inset `barClearance`, a 1 dp `outline` left edge, width `sidePanel`); `lib/screens/tv_player.dart` (tracks panel uses the same width, edge and bottom, padding 24/27).
- [ ] Test in `test/bar_button_test.dart`: the tracks panel is 440 wide at 1280 and its bottom is 136 above the screen's bottom.
- [ ] Implement and run the affected tests (`tv_player_test`, `player_tracks_test`, `playback_sheet_test`). Commit.

### Task 3: Episodes Resume panel
**Files:** `lib/screens/episodes.dart` (rewrite), `lib/screens/player.dart` (`aboveBar: true`; pass `position`/`duration`), `test/episodes_test.dart`.
**Consumes:** `nextVideo(videos, id)`, `history.entry/isWatched`, `settings.hideSpoilers`, `SlashMarker`, `NextMarker`, `NetImage`, `Skeleton`, `playerTime`.
- [ ] Tests:
  - Now playing shows "NOW PLAYING" and the time left from the position/duration passed in;
  - the Next block activates `resolve` with the next video;
  - the list shows every episode in order, with "Playing" and "Next" in place;
  - another season hides both blocks;
  - an unreleased next is inactive and shows "Airs …";
  - spoilers blur the Next thumbnail;
  - the existing retry/season test still passes, updated to the new selector.
- [ ] Implement and run `flutter test test/episodes_test.dart test/player_screen_test.dart`. Commit.

### Finish
- [ ] Run `flutter analyze lib test`, the design gates, and the affected suites.
- [ ] Render a Windows-size golden of the bar and panel to compare with the mockup.
- [ ] Update the status-history entry and **Next** in CLAUDE.md.
