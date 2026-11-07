# Automatic streaming: QA critic

Renders: `design/critic/autostream/` (untracked). Export with `flutter test --dart-define=EXPORT_AUTOSTREAM=true test/autostream_export_test.dart`, with `FLUTTER_ROOT` set.

## Round 1: FAIL

distinct 6, hierarchy 6, motion 5, craft 7, states 7, theme 5, a11y 7, space 8. Fixed: panel covering the toast on a landscape phone, static Starting panel, 1.21:1 fallback title, toast hard-cut exit, Watch Now blink, TV type and width, notice tile, "Shown once", TV undo hint with the bar open, 12 s Undo for screen-reader users, TV title under the toast, Undo corners, TV drag handle, TV error emphasis.

## Round 2: FAIL (the user chose to fix these; see the fix round below)

distinct 7, hierarchy 5, motion 5, craft 7, states 7, theme 9, a11y 7, space 7. The two 5s are rubric caps, mostly from the Watch Now error state.

1. **Motion cap:** Watch Now's loading-to-error change is a hard cut (`lib/screens/watch_now.dart`), and `_openTitle` uses a stock route. Wrap the body in an `AnimatedSwitcher` with the motion tokens, and use `EpisodeRoute(next: true, crossfade: true)`.
2. **Artwork flicker on the main path:** poster, then title text, then logo, all hard cuts (`lib/screens/buffering.dart`). While an image loads, `frameBuilder` should return the layer below it, with a crossfade.
3. **Hierarchy cap:** the Watch Now error is template-like and drops the title; its copy says "addon". Reuse the panel shell: slash marker, "Couldn't open The Kid", one secondary line, left-aligned actions.
4. **Missing evidence:** `loading-*` with a real logo and poster, `Buffering`, `Waiting for connection`, the Settings row, the toast with the bar visible, TV focus rings (send a key event first).
5. The sweep band slices letters with hard edges. Use a feathered `ShaderMask`.
6. The notice sits on top of a still-sweeping Starting panel. Hold the panel hidden while the notice is open.
7. The Starting card is 141 dp tall for 48 dp of text with no artwork. Size it to the title.
8. The toast nearly doubles in height with Undo, which reads as a grey block. Use the house 32 dp pill inside a 48 dp target.
9. The TV toast's fixed offset clears the bar's title only at 1.0x. Compute it from the text scale.
10. TV error buttons are 46 dp tall, and secondary styling differs from the notice. Share one TV action button.
11. The TV undo hint can be false with the tracks panel or Up Next open, and is exposed twice in semantics.
12. The white 16 dp status outranks the grey 20 dp title on phone. Set the status in `textSecondary`.
13. `SlashMarker` doesn't scale with text at 1.3x.
14. Low: the sweep restarts at the handoff; a replaced toast overlaps the old one for 120 ms; add a `RepaintBoundary` around the sweep.

Holds up: toast pass-through and focus behaviour, kit sheet fit at every size, measured contrast, no blacklist hits.

## Fix round for round 2 (2026-11-05): no critic has scored this yet

All 14 findings changed, on branch `auto-stream-design-fixes`. No round 3 has run, so the FAIL above stands until one does.

| # | Change |
|---|---|
| 1 | Watch Now's body crossfades with the motion tokens; the title page opens on `EpisodeRoute(next: true, crossfade: true)`. Covered by the player, the body drops without a fade. |
| 2 | While an image loads it shows the layer below it, then crossfades over that layer and replaces it, so a transparent logo never shows the poster through it. |
| 3 | The error reuses the panel's card (`StatusCard`): slash, "Couldn't open The Kid", one secondary line with no "addon", left-aligned actions. |
| 4 | Export adds poster and logo fixtures, Buffering, Waiting for connection, Settings, the real TV bar under the toast, and TV focus rings. |
| 5 | The sweep is a feathered `ShaderMask` (`artworkSweep`). |
| 6 | `BufferingPanel.held`: fades out and stops its ticker while the notice is open. |
| 7 | With no artwork URL, the card hugs the title. |
| 8 | Undo is a 32 dp pill in a 48 dp target: 48 dp card, against 36 dp with no action. |
| 9 | The TV toast's offset is computed from the text scale. |
| 10 | `TvActionButton`, shared by the notice and the error, never under 48 dp. |
| 11 | `tvUndoOpen` decides both the Up key and the hint; the hint is said once. |
| 12 | The status is set in `textSecondary`. |
| 13 | `SlashMarker` scales with text, on the first line of a wrapped error heading. |
| 14 | The sweep follows the wall clock across a handoff; a replaced toast goes at once (`PlayerToastLayer`); `RepaintBoundary` around the sweep. |

Limits of the evidence:
- Poster and logo are generated fixtures, not real artwork. The phone's media_kit bar can't be pumped, so "toast with the bar visible" exists on TV only.
- `PlayerScreen` can't be pumped, so `_noticeOpen` and `_tvUndoOpen` in the player have no test of their own. Their pieces do: `held`, `panelHeld` and `tvUndoOpen`.
- The sweep's wall-clock start has no test.
- A card whose artwork URL fails stays 72 dp tall with the title centred, rather than jumping in size.
- Nothing here has run on a device.
