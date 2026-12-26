# Stock widgets redesign: spec (direction: Reel Ledger v2), rev 3

Brief: `design/stock-brief.md`. Direction: `design/directions/stock/codex-directions-r2.md` §A, boards `r2-reel-ledger/`. Critic PASS conditions: `design/directions/stock/critic-prescreen-r2.md` (C1–C6). Codex spec reviews: `build/codex/spec-review-1.md` (R1–R14) `spec-review-2.md` (7 items) and `spec-review-3.md` (2 items), all applied. Loop closed at the 3-round cap; round 3's two items were applied without a fourth round. Rules: `design/RULES.md`.

## Concept
Recovery sits in a stable editorial column. A fixed **gutter** carries the one meaningful mark (the cause glyph, a result count `00`, or an episode number `E04`). The **column** carries sentence → cause → action. When state changes, only the changing cell crossfades, and the gutter, column and neighbours keep their positions.

## Tokens (added to `FlickTokens` in lib/theme.dart; no new colours)
| Token | Value | Use |
|---|---|---|
| `pressDuration` / `releaseDuration` | 120 / 90 ms | press feedback |
| `noticeExit` | 120 ms | notice/failure exit |
| `cardEnter` / `cardExit` | 200 / 150 ms | Up Next |
| `busyStep` | 180 ms | sprocket opacity step |
| `pressScale` | 0.97 | whole control |
| `curveEmphasis` | `Cubic(0.23, 1, 0.32, 1)` | press, every enter **and exit** (exits are shorter, never ease-in) |
| `ledgerRadius` | 0 | notice blocks, Up Next body, failure block, Next row |
| `buttonRadius` | 8 | standalone text buttons |
| `ledgerGutter` | 40 phone/desktop, 56 TV | min gutter width (grows; see Notice) |
| `focusFill` | `textPrimary` at 8% | the existing FocusTint, now named |
| `focusFillOnLight` | `playFg` at 12% | focus/hover on the white `play` disc (8% white on white is invisible) |
| `failureScrim` | `background` at 72% | the failure screen's backdrop over the last frame/poster |

Existing tokens unchanged: `artworkFadeDuration` (180 ms enter/crossfade), `artworkRadius` 8, `outline`, surfaces, text.

**TV predicate** (one, in lib/kit/pressable.dart): `bool tvTarget(BuildContext c) => c.tv && !device.desktop`. Every TV-only rule (64 dp targets, lift, TV sizes) uses it; Windows always gets the desktop treatment.

**Targets:** 48 dp min on phone and desktop, 64 dp min on `tvTarget`. Notice actions add a min width of 88 (TV: 120).

## 1. `lib/kit/pressable.dart`

### `Pressable`
`Pressable({required Widget child, required bool enabled})`: press feedback only. It wraps a child that already handles activation.
- **Touch or fine pointer down:** scale to `pressScale` over `pressDuration`/`curveEmphasis`. On up or cancel: back to 1 over `releaseDuration`.
- **Keyboard, remote and semantics activation never scale.**
- **Reduced motion:** no scale; opacity 0.9 while held.
- No ink, no ripple, no hover effect of its own.

### `FlickButton`
```
FlickButton(String label, {required VoidCallback? onPressed, FlickButtonKind kind = FlickButtonKind.secondary,
  IconData? icon, bool busy = false, String? busyLabel, String? semanticsLabel, String? tooltip,
  bool autofocus = false, FocusNode? focusNode, bool notice = false})
FlickButton.icon(IconData icon, {required VoidCallback? onPressed, required String label,
  FlickButtonKind kind = FlickButtonKind.quiet, bool busy = false, ...})
```

**Kinds:**

| Kind | Fill | Label/icon | Shape |
|---|---|---|---|
| primary | `accent` | `onAccent` | radius 8 |
| secondary | `surface2` | `textPrimary` | radius 8 |
| quiet | none | `textPrimary` | radius 8 (fill appears only on hover/focus) |
| danger | `danger` | `background` | radius 8 |
| dangerQuiet | none | `danger` | radius 8 (fill appears only on hover/focus); removing an item from a row (Remove, Forget) |
| play | `playBg` | `playFg` | **circle** (icon only) |

- **Icon geometry:** `FlickButton.icon` defaults to **quiet**, never secondary. Its target is 48 (TV 64). Its visual is 24 dp on phone and TV, and **32 dp on desktop inside a 48 dp hit target**. `play` is a circular disc of 48 (TV 64).
- **Text geometry:**
  - Min height 48 (TV 64). Padding 16 horizontal (quiet 12).
  - Hugs its label (**C1**). `notice: true` adds the 88 (TV 120) minimum width.
  - There is no expand option; a caller wanting full width wraps the button in a sized box.
- **Focus, hover and press** are built on `FocusFrame(outline: false, lift: tvTarget(context), radius: shape radius)`, so there is never a white ring.
  - **TV focus:** `focusFill` painted over the control (visible over every fill, including accent and lilac), plus the 1.03 lift with `FlickTv.liftShadow`.
  - **Desktop keyboard focus:** `focusFill` only (no lift). **Fine-pointer hover:** `focusFill`, and the mouse cursor is a click cursor.
  - **Phone:** no hover. Press uses `Pressable`.
  - On `play`, `focusFillOnLight` is painted as a circle, so focus and hover stay visible on desktop where there is no lift.
- **Busy:**
  - The label/icon crossfades over 180 ms to the `SprocketMark` in the label colour.
  - Size is held: the button lays out the idle label invisibly (`Visibility(maintainSize)`) under the mark. A button **built busy** has the same size as its idle form.
  - One guarded callback `_activate()` returns early when busy or disabled. Pointer, keyboard, remote (`ActivateIntent`) and semantics `onTap` all route through it.
  - Busy keeps focus, the original fill and `enabled: true` semantics even when the caller passes `onPressed: null` during busy (busy wins over disabled visuals).
  - Semantics label becomes `busyLabel ?? "$label, busy"`; Retry callers pass `busyLabel: 'Retrying'`.
- **Disabled** (`onPressed == null && !busy`): 38% opacity, `enabled: false`, not focusable on TV.
- **Haptic:** `HapticFeedback.selectionClick()` for primary on phone only, fired by `_activate()` on pointer activation.
- **Semantics:** button, label (or `semanticsLabel`). Children are excluded so the label is read once. A given `tooltip` shows on every platform (long-press on touch, like Material's IconButton) and is in semantics on desktop.

### `SprocketMark` (C4)
- Three hollow 6×4 dp holes, radius 1, 1.5 dp stroke, 3 dp apart.
- Opacity steps 1 → 0.35 left to right every `busyStep`. Reduced motion shows the static mark.
- It is excluded from semantics (the button carries the meaning).

## 2. `lib/kit/notice.dart`

### `LedgerGlyph` (CustomPainter, 1.5 dp squared terminals, `textSecondary`; 24 dp, TV 32)
- `search`: squared lens
- `source`: server socket with an open port
- `offline`: separated receiver arcs
- `noStreams`: empty sprocket rails
- `empty`: empty frame
- `playback`: broken reel with a **displaced rim segment** (C5)

No diagonal strikes, no Material icons.

### `FlickNotice`
```
FlickNotice({required String sentence, String? cause, LedgerGlyph? glyph, int? resultCount,
  List<FlickButton> actions = const [], NoticeLayout layout = NoticeLayout.block, bool live = true})
```
- An assert enforces **exactly one** of `glyph` / `resultCount`. `resultCount` is asserted to be 0–99 and renders zero-padded (`00`, `03`); larger counts are not a notice's job. There are no free-text ordinals; episode numbers belong only to Up Next and the playback failure.
- **Gutter:**
  - `resultCount` is mono at 20 dp (the existing 20 dp text step), with mono `results` in `metadata` under it.
  - **One gutter width for every state** of the notice, at the current text scale: max(`ledgerGutter`, the glyph size, the `TextPainter` widths of mono `00` at 20 dp and of `results` in `metadata`). Count, glyph and count↔error transitions keep the sentence column at the same x (tested).
  - A 1 dp `outline` rule separates gutter and column. The gutter keeps its width across state changes.
- **Block:**
  - `background`, 1 dp `outline` border, square corners. Padding 16; 12 between gutter rule and column.
  - Sentence in `cardTitle` (TV: `FlickTv.body` weight 600), cause in `body` / `textSecondary`, then 12 dp gap, then actions (`Wrap`, 8 spacing, left-aligned).
  - Content-sized; it never scrolls by itself and never shrinks text. The first action is `primary`.
- **Inline:**
  - No border; 1 dp `outline` rules above and below. Min 80 dp.
  - **Row:** gutter (glyph), then the column (sentence + cause, wrapping freely), then a trailing action cell sized to the action (≥ 88×48; TV 120×64) and top-aligned with the sentence.
  - A single Retry is **secondary** (**C2**).
  - With two actions, they wrap under the cause, left-aligned in the column, and the trailing cell is omitted.
  - At 360 dp and 1.3× text the sentence wraps and the action cell keeps its size (tested).
- **TV:** sizes come from `context.tv`. The first action becomes the focus target only when focus was lost (today's `TvNotice` autofocus behaviour).
- **Semantics:** one `Semantics(liveRegion: live, container: true, label: "$sentence. ${cause ?? ''}${hasRetry ? ' Retry available.' : ''}")` over the text column, with the children excluded. Actions remain separately focusable buttons. The notice is announced once, when it mounts or its sentence changes.
- **Motion:** enter opacity + 8 dp rise over `artworkFadeDuration`/`curveEmphasis`; exit opacity over `noticeExit`/`curveEmphasis`. Reduced motion: opacity only.

### `NoticeSwitcher`
`NoticeSwitcher({required Object stateKey, required Widget child})` for a host slot that swaps notice ↔ skeleton ↔ content.
- It is an `AnimatedSwitcher` with:
  - `layoutBuilder` = a `Stack` with `alignment: Alignment.topLeft` and **all children non-positioned** (not stretched).
  - `transitionBuilder` = opacity only, 180 ms, `curveEmphasis` / `curveEmphasis`.
  - The child is keyed by `stateKey`.
- **Bounds:** all children are non-positioned in that `Stack`, so the slot is max(outgoing, incoming) height during the crossfade: it **grows at the start** of a transition when the incoming child is taller, and **shrinks after** the outgoing child is removed. Hosts that need completely stationary neighbours give the switcher a shared reserved slot (a grid area, or `Expanded`). The `Stack` clips (`Clip.hardEdge`) so outgoing content never paints outside it. When the outgoing child is removed (at opacity 0) the slot settles to the incoming height. In a grid area (the usual host) there is nothing below; in a list, rows below move once, after the fade, because the content itself changed. No fixed height is ever imposed, so nothing clips at 1.3×.
- **Busy Retry inside a notice is not a switch.** The notice stays mounted and only the button's internal crossfade runs, so the gutter, column and neighbouring rows are stationary.

### Replaces
`CatalogNotice`, `TvNotice` (discover.dart), title `_Notice`, torrent `_Notice`, `_LiveNotice`, `InlineFailure` (sources.dart) and `_EmptyDownloads` (all deleted), plus the hand-rolled `Icon + Text + TextButton('Retry')` rows.

## 3. Up Next card (lib/screens/upnext.dart)
- **Body:** `surface1`, square, padding 12, max width 360 on every device (at 960×540 dp a wider TV card hides too much of the credits; 64 dp targets still fit). No nested card.
- **Identity row:**
  - Gutter 48: metadata `S2` above mono `E04` (**C6**).
  - Then a 96×54 thumbnail (radius 8), 12 gap, then the title in `cardTitle` (one line, ellipsis).
  - **A failed thumbnail removes only the image and its gap.** Countdown, finding, colours and timing are unchanged (R9).
- **Next row:** a purposeful square transport row, not a `FlickButton`, but sharing the same `FocusFrame` + `Pressable` + guarded `_activate` handling (**C3**: one style in every state).
  - Full width, 48 dp high (TV 64), on a `surface2` track.
  - **Counting:**
    - A linear `progress` fill runs left → right under the content.
    - Content: `Icons.skip_next` (not a text glyph), 8 gap, then "Next episode".
    - A fixed 48 dp trailing cell (TV 64) shows tabular `6 s`, separated by a 1 dp `background` rule.
  - **Finding:** the `SprocketMark`, 8 gap, then "Finding next episode…". No fill and no seconds cell (nothing implies completed progress).
  - **Idle** (autoplay off, no countdown): `playBg` fill, `playFg` content, no seconds cell.
  - **Focus/hover feedback:** `focusFillOnLight` while idle (white row), `focusFill` while counting or finding.
- **Footer:** a quiet `FlickButton('Watch credits')` on the left. On the right, a 48 (TV 64) dp row with the "Autoplay" label + `LedgerSwitch`. On TV the footer is its own row below the Next row; nothing overlaps.
- **Motion:**
  - Enter over `cardEnter`: opacity, 8 dp rise and scale 0.96 → 1 from `Alignment.bottomRight`, `curveEmphasis`.
  - Exit over `cardExit` along the same path, `curveEmphasis`.
  - Reduced motion: opacity only, and the fill steps once per second.
- **Unchanged:**
  - Semantics: the card's identity is announced when it appears. The countdown seconds are **not** a live region (no announcement every second). The Next row's label carries the current seconds when focused or read.
  - TV never-steal-focus, the countdown logic, Up Next state handling.
- `NextEpisodeButton` becomes `FlickButton('Next episode', icon: Icons.skip_next, kind: FlickButtonKind.quiet, semanticsLabel: 'Play next episode')`, which keeps the visible label.

## 4. Playback failure (`_playbackFailure` in player.dart; the TV Retry in tv_player.dart)
- **Layer:** the `failureScrim` over the last frame or poster.
- **Block:** a ledger block centred in the player area, max width 600, padding 24 (phone: 20), square, 1 dp `outline` border, `background` fill.
  - **Phone (width < 600):** the block is the page width minus 2×20, and the gutter stays.
  - Contents left-aligned.
- **Gutter** (48, TV 56): mono `E04` (episodes only; a film shows no ordinal), 8 gap, then the `playback` glyph. 16 dp gap to the column.
- **Column:**
  - Sentence "Couldn't play this video" in `FlickText.pageTitle` (the 24 dp step; TV `FlickTv.title`).
  - 8 gap, then the cause in `body` / `textSecondary`:
    - the existing copy;
    - "Your connection dropped." when offline;
    - "This server stopped responding." when it timed out.
  - 4 gap, then the context in `metadata` ("Severance · S2 E4").
  - 16 gap, then the actions as a left-aligned `Wrap` (spacing 12, run spacing 12, so focus plates never touch). Labels are never truncated; on a 360 dp phone at 1.3× the escape wraps under Retry:
    - `primary` **Retry** with `busy` while retrying and `busyLabel: 'Retrying'`;
    - 8 gap, then a **quiet** escape: "Choose another server" / "Choose another source", using the existing routing.
- **Back:** the player chrome's top-left Back is the only Back (R1). The block never shows Back. Where neither escape applies, the row holds Retry alone.
- **Live:** when a Live retry starts, the whole block crossfades (`NoticeSwitcher`) to the existing, unchanged `LiveLoading` presentation. It is not squeezed into the gutter (R12).
- **Motion:** enter opacity + scale 0.98 → 1 from centre, 180 ms `curveEmphasis`; exit 120 ms `curveEmphasis`. Reduced motion: opacity only, no scale.

## 5. Theme
No changes to the Material button themes. They remain only for anything outside this scope (media_kit's own bars, `miruro_probe.dart`).

## 6. Migration: a role audit, not a type map
Every `TextButton`, `FilledButton`, `OutlinedButton`, `ElevatedButton`, `IconButton` (including `.icon` / `.filled` / `.tonal` constructors), `TvActionButton` and Material button inside `TvControl`, across `lib/screens` and `lib/kit`, becomes a `FlickButton`. The kind is chosen per surface:
- One **primary** per surface (the action the surface exists for).
- **play** for white-disc play controls.
- **secondary** for inline Retry (C2) and for alternatives.
- **danger** (filled) for destructive confirms only (Delete download, Clear all). **dangerQuiet** for removing an item in a row (Remove source, Forget screen).
- **quiet** for escapes (Back, Cancel, Not now, Watch credits, Choose another source).

Labels, callbacks, semantics, tooltips, keys, focus nodes and autofocus are kept exactly. Each batch's report lists the role chosen per call site.

- `ListTile` / `Card` in anime.dart become ledger rows (`FocusFrame` + `Pressable`). Their approved media-card/episode-row outline focus is kept (`outline: true` where those rows are title cards or episode rows).
- `TvActionButton` and `TvControl` are deleted once their call sites move.
- **Guard:** `test/stock_guard_test.dart` scans `lib/screens/**` and `lib/kit/**` (`lib/miruro_probe.dart` is outside these, the debug exception). It fails on
  `\b(TextButton|FilledButton|OutlinedButton|ElevatedButton|IconButton)(\.\w+)?\s*\(`, `\bListTile\s*\(`, `\bCard\s*\(`, `\bInkWell\s*\(` and `\bTvActionButton\s*\(`.
  Exceptions are listed in the test with reasons: `FocusFrame.button` internals in focus.dart, and any media_kit adapter.

## 7. Tests and evidence
- `test/kit_pressable_test.dart`:
  - scale on pointer-down; no scale on Enter, remote or semantics tap
  - busy: holds size, **including when built busy**; ignores pointer, Enter, remote and semantics; keeps focus and fill when `onPressed` is null; announces "Retrying"
  - disabled semantics
  - reduced motion
  - `focusFill` visible on every kind on TV (lift) and desktop (no lift); `play` uses `focusFillOnLight` (real-font idle vs focused render); Windows never lifts (`tvTarget`)
  - icon default kind is quiet; the desktop 32 visual sits in a 48 target
- `test/kit_notice_test.dart`:
  - exactly one of `resultCount`/glyph (assert); `00 results` gutter width is stable across counts and 1.3×
  - inline Retry is secondary and ≥ 88×48 at 360 dp and 1.3×; actions hug their label
  - single live-region label, no duplicate child labels
  - no overflow at 360×640 and 1.3× (block and inline)
  - neighbouring-row positions unchanged when an inline Retry goes busy
  - `NoticeSwitcher` notice → skeleton → content: the slot grows only at the transition start and shrinks only after exit (sibling y checked at start, mid and end of each crossfade), nothing paints outside the slot, and the column x is identical across count ↔ glyph states
- `test/upnext_card_test.dart` (updated):
  - one row style across counting, finding and idle; desktop idle vs focused render (`focusFillOnLight` visible); thumbnail failed **while counting and while finding**
  - the S2/E04 gutter
  - bottom-right enter origin
  - seconds not in a live region
  - TV footer below the Next row with no overlap
- Player failure:
  - phone 360×640 at 1× and 1.3×, and TV 1920×1080 renders; the film (no ordinal) and episode variants
  - actions wrap at 360 dp and 1.3× with full labels and 48 dp targets
  - Retry busy
  - exactly one Back
  - Live → LiveLoading crossfade
- Existing finders (about 70 in 34 files) move to the kit types, with assertions unchanged.
- Real-font renders go to `build/stock-visual/`. They cover every component × state, `focusFill` on every variant, the critic's phase-4 evidence (1.3×, inline Retry at 48, catalog empty + Add sources, "No 4K streams from this source", busy Retry in a notice, offline wording on the failure), and thumbnail-failed counting/finding.

## Ponytail cuts (ultra on UX, full on code)
- **Cut:**
  - blur on crossfades (opacity is enough)
  - separate TV button/notice classes (`context.tv` adapts one kit)
  - a `Loader` widget (busy lives inside `FlickButton`)
  - a success state after Retry
  - animated counts
  - icon packages (6 small painters)
  - Open Gate corner marks (critic, round 2)
  - an `expand` option on buttons
  - theme changes (R13)
- **Kept small:** `NoticeSwitcher` is one configured `AnimatedSwitcher`; the Next row reuses `FocusFrame` + `Pressable`.
- **Not built:** a theme changer. Flick is a single dark Afterglow theme; existing decision.

## Pilot critic round 1: applied changes (2026-11-27)
Critic report: FAIL (distinct 8, hierarchy 7, motion 5, craft 7, states 8, theme 8, a11y 6, space 8). All nine findings are applied:
1. **Focus plate.** Filled kinds (primary, secondary, danger, play) get a `surface2` plate 6 dp outside the control while focused or hovered (`FocusFrame(plate: true)`), plus the tint. Quiet keeps the tint only.
2. **Next row.** One left edge in every state. The track colour animates and the content crossfades (opacity only, 180 ms, `curveEmphasis`; instant under reduced motion). A `FlickNotice` hosted by `NoticeSwitcher` skips its own entrance, so there is no double fade.
3. **TV type.** The Next label and seconds use `FlickTv.body` w700, the title `FlickTv.card`, and S2 `FlickTv.meta`. The TV `FlickButton` label is w700.
4. **Screen-reader focus.** `FlickButton`, the Next row and the Autoplay control use `MergeSemantics`, so one node carries the label and state plus `focusable`/`focused` from the frame's `Focus`. Only the visual content is excluded.
5. **Count gutter.** The measured `00`/`results` widths get +8 dp.
6. **Left edges.** The Up Next gutter text is inset 12, so S2/E04, the Next content and the "Watch credits" text share one left edge.
7. **Glyphs.** `empty` is now a 16:9 frame with perforation ticks. `offline`'s right arc pair is displaced 3 dp out and down.
8. **Alignment.** Block and inline notices top-align the gutter to the sentence.
9. **Width and evidence.** Block notices cap at 600 dp. TV renders are now 1920×1080 at DPR 2 (960×540 dp), with a glyph sheet and idle-vs-focused pairs. The Up Next card is 360 dp on every device, TV included.

## Pilot critic round 2: applied changes (2026-11-27)
Report: `design/directions/stock/critic-pilot-r2.md` (FAIL: distinct 8, hierarchy 8, motion 7, craft 7, states 8, theme 8, a11y 6, space 7). The user chose to fix all nine findings and run one more critic round.
1. **Gutter width.** The Up Next gutter is measured: max(48, mono `E00` at the current text scale + 16). The rule moves with it, and E uses `softWrap: false`.
2. **Fill and seconds.** The Next-row fill stays mounted behind `AnimatedOpacity` and fades out from its last position. The seconds cell folds (fade + width) through an `AnimatedSwitcher`. Both are instant under reduced motion.
3. **Block cap.** Blocks sit in `Align(topStart, heightFactor: 1)` + `ConstrainedBox(maxWidth: 600)`, so the cap holds in a ListView.
4. **Next-row focus.** The Next row gets the focus plate (`_tvFocus(plate: true)`). Renders: upnext-desktop-{idle,counting,finding}-focused.
5. **Empty glyph.** `empty` is a 16:9 frame with two internal perforation rails, with nothing outside the frame.
6. **Action spacing.** Notice actions and the failure actions are 12 dp apart. Render: focus-{desktop,tv}-neighbours.
7. **Inline rules.** Inline rows draw a bottom rule only.
8. **Disabled Autoplay.** Autoplay dims to 0.38 while it is disabled.
9. **Disabled semantics and tooltip.** A disabled FlickButton has no tap action (`onActivate: null`). The tooltip is in semantics on desktop.

## Playback failure: Back (2026-11-27, rollout)
The failure layer covers the whole player on phone and TV, so the player chrome's Back is not visible behind it. Where neither "Choose another server" nor "Choose another source" applies, the block's quiet escape is **Back** (the existing behaviour), so the viewer is never trapped. This amends §4's "the block never shows Back". The widget is `PlaybackFailure` in lib/screens/playback_failure.dart; Codex built it and the critic gates it with the batch.

## Inline notice: trail or stack (2026-11-27, rollout)
A lone action in an inline notice trails the sentence only while it takes at most 40% of the room beside the gutter. Otherwise it stacks under the sentence like a block's actions, so long labels and large text never overflow. Only that case uses a LayoutBuilder; every other notice reports intrinsic sizes, so a block can sit in `SliverFillRemaining`.

- **Guard:** `FocusFrame.button(` in `lib/screens` is allowed only on cards, rows, chips and toggles, marked `// stock:allow <row|card|chip|toggle>`; anything that acts as a button is a `FlickButton` (`test/stock_guard_test.dart`).
