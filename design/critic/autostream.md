# Automatic streaming: QA critic

Renders: `design/critic/autostream/` (untracked). Export with `flutter test --dart-define=EXPORT_AUTOSTREAM=true test/autostream_export_test.dart`, with `FLUTTER_ROOT` set.

## Round 1: FAIL

distinct 6, hierarchy 6, motion 5, craft 7, states 7, theme 5, a11y 7, space 8. Fixed: panel covering the toast on a landscape phone, static Starting panel, 1.21:1 fallback title, toast hard-cut exit, Watch Now blink, TV type and width, notice tile, "Shown once", TV undo hint with the bar open, 12 s Undo for screen-reader users, TV title under the toast, Undo corners, TV drag handle, TV error emphasis.

## Round 2: FAIL (open, the user decides what happens next)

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
