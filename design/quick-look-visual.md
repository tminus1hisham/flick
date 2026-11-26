# Quick Look: visual layer

By Codex (chief UI), 2026-11-26, from its review of design/quick-look.md. Measurements are dp. Reference mockups are in `design/mockups/quick-look/` (generated; captions and proportions drift, so this text is the source of truth). The UX contract is in design/quick-look.md; where the two differ, design/decisions.md ("Quick Look") records the call.

## Foundation

Use no new tokens.

| Role | Existing tokens |
|---|---|
| Canvas and flat fallback artwork | `FlickTokens.background`, `surface1`, `surface2` |
| Text and quiet edges | `FlickTokens.textPrimary`, `textSecondary`, `outline` |
| Current title and selection | `FlickTokens.activeMarker` |
| Primary action | `context.flick.playBg`, `context.flick.playFg` |
| Phone typography | `FlickText.detailTitle`, `railHeading`, `cardTitle`, `body`, `button`, `metadata` |
| Numerals | `monoStyle`; compact phone numerals inherit font size and line height from `FlickText.metadata` |
| Geometry | `FlickTokens.pageGutter`, `grid`, `railGap`, `sectionGap`, `artworkRadius`, `controlRadius`, `modalRadius`, `minTouchTarget` |
| Artwork readability | `context.flick.scrimTop`, `context.flick.scrimBottom` |
| Motion | `FlickTokens.stateDuration`, `artworkFadeDuration`, `sheetDuration`, `curveIn`, `curveOut` |

Numbers below describe component geometry, not additional theme tokens. Sections remain flat; only artwork and controls have rounded bounds.

## Phone sheet

At 360×640, cap the complete sheet at **544 dp**, including the kit handle and bottom safe area. With a 24 dp bottom inset, approximately **520 dp** remains visible. Let shorter content produce a shorter sheet.

Use the kit’s existing handle, modal radius and barrier. Do not add another handle or modal container. The content scrolls vertically as one surface.

Coordinates below start at the sheet’s top edge, including its handle band:

| Element | Baseline geometry |
|---|---|
| Handle/header artwork band | y0–164, full width |
| Instant preview poster | x20, y72, 48×72; `artworkRadius` |
| Title/logo block | x84, y44, width256, maximum102 high |
| Metadata | x20, y172, width320; reserve40 high |
| Description | x20, y220, width320; three `body` lines,60 high |
| Actions | x20, y292, width320, minimum48 high |
| Saga heading | Starts y368: `sectionGap` after actions |
| Section-to-section spacing | `sectionGap`, measured after the preceding rail’s captions |

**Backdrop:** cover the complete 360×164 header, prioritising faces above the title baseline. Fall back to the preview poster; absent artwork uses `surface1`. Apply both existing gradients across the entire header:

- `context.flick.scrimTop`: stops **0, .28**, existing black opacity **.55 → 0**.
- `context.flick.scrimBottom`: stops **.25, .45, .68, 1**, existing background opacity **0 → .28 → .82 → 1**.

Use the gradients directly; do not reconstruct their colors in the widget.

**Title:** `FlickText.detailTitle`, primary text, up to three lines. Keep the preview name until a usable logo arrives. Logo uses `BoxFit.contain`, left aligned, within the same bounds; keep the actual title as its semantic label. Longer titles expand the header naturally.

**Metadata:** compact `monoStyle` using `FlickText.metadata` metrics. Break only between facts, into at most two lines at baseline scale:

`2014 · 136m · IMDb 7.7 · Movie`

Show only known values. Keep the known year during loading.

**Description:** `FlickText.body`, secondary text, three lines with ellipsis. At enlarged text, measure three actual lines rather than fixing the height at60.

**Actions:** widths **140 / 116 / 48**, separated by8. Play uses `context.flick.playBg/playFg`, `FlickText.button` and `controlRadius`. Details uses a quiet `surface2` fill and primary text. My List uses the existing `ToggleAction` in a48×48 target; its spoken label changes between “Add to My List” and “Remove from My List”.

At longer labels or enlarged text, use a full-width Play row followed by Details and My List. Do not truncate “Resume 42:10” or next-episode labels.

**Fit:** baseline actions end at sheet-relative y340, approximately screen y436. This leaves substantial clearance above the bottom inset. The saga continues below the initial fold. Showing the top of recommendations requires scrolling; do not compress typography to manufacture that view.

## Saga strip

**Heading:** full-width text above the switch. Use `FlickText.cardTitle` for “Part of the Marvel Cinematic Universe”, wrapping to two lines when necessary. Put `· 10 of 52` on the following line in `monoStyle`, secondary text. Reserve64 dp for this example at baseline scale; grow with text.

**Release/Story:** place8 dp below the heading. Two equal segments share a48 dp high `surface1` track with `controlRadius`. Each segment remains an independent48 dp minimum target.

The selected segment has an inset `surface2` slab and a3 dp `activeMarker` underline inside its bottom edge. Slide the slab and underline together over `stateDuration` with `curveIn`. Labels use `FlickText.button`; selection is exposed semantically. No stock segmented-control border or selected check icon.

On order change, retain the current title, recompute its position, and reveal it once. Update the heading count simultaneously.

**Rail:** starts12 dp below the switch. Use `pageGutter` leading/trailing padding and `railGap` between cells. Center the current title on first opening, clamping at rail boundaries.

| Cell element | Phone specification |
|---|---|
| Width |88 |
| Artwork |88×132, aspect2:3, `artworkRadius` |
| Number badge | Inside top-left, inset4; minimum24×24, `surface1`, compact mono primary text |
| Watched check | Top-right, inset4;16 dp glyph on24 dp `surface1` backing, secondary text |
| Title |8 below artwork; `FlickText.metadata`, primary; two lines,32 high |
| Year/type line |4 below title;16 high; compact mono year |
| Series tag | “Series” alongside year using `FlickText.metadata`, secondary; wrap if necessary |
| Status lane |4 below facts;20 high, reserved on all cells |

Use positions **01, 02 … 52** as reel-like mono numerals.

**Now:** a red forward slash followed by “Now” in the status lane. Use `FlickTokens.activeMarker` with `FlickTv.slashWidth`, `slashHeight` and `slashLean` geometry. The label is primary; no persistent white outline.

**Next:** primary metadata text in the same status lane on the first unwatched entry after the current title. No pill or badge background. A cell can independently be watched and current; each status remains separately represented.

**Offline name card:** preserve the88×132 artwork rectangle. Fill `surface1`, draw a1 dp `outline` edge, retain number and watched check, and place the bundled title inside with8 dp padding using `FlickText.metadata`. Allow up to five lines. The normal caption and status lanes remain unchanged. Name cards are usable content, never skeletons.

Selecting a title swaps the subject; selecting the current title does nothing.

## More like this

Use `FlickText.railHeading`; start the rail12 dp below it.

Match saga width88, artwork88×132, radius, gap, caption and year alignment. Omit number, status lane and franchise markers. Keep watched checks if the existing poster component already provides them.

Show two geometry-matched skeleton cells while suggestions resolve. Hide the entire section, including its spacing, for empty or failed results.

## TV and desktop sidebar

Keep the supplied **440 dp** container, its `surface1` at **.94 opacity**, and existing **.25 background scrim**. Do not apply another scrim over the Discover grid.

Use `pageGutter` on desktop. On Android TV, ensure interactive content clears screen-right `FlickTv.insetH` and top/bottom `FlickTv.insetV`; subtract existing SafeArea clearance before adding extra padding.

Use these type mappings:

| Phone | TV/desktop |
|---|---|
| `FlickText.detailTitle` | `FlickTv.title` |
| Section heading | `FlickTv.railHeading` |
| Saga context/title | `FlickTv.card` |
| Description/actions | `FlickTv.body` / `FlickTv.card` |
| Metadata | `FlickTv.meta` |
| Numerals | `monoStyle` using `FlickTv.meta` size and line height |

Use **112×168** saga and recommendation artwork, `FlickTv.posterAspect`, `FlickTv.captionGap`, and `FlickTokens.railGap`. The narrower safe content area may expose partial neighboring cells. Keep horizontal scrolling.

Give rails `FlickTv.gridPad` clearance for focus paint. Actual title-card focus uses `FlickTv.ringWidth`, `ringGap`, `lift`, `liftDuration` and `liftShadow`. Paint the ring using `FlickTokens.textPrimary`. The persistent Now slash remains visible independently.

Controls use quiet `surface2` focus fill; the primary Play control uses `context.flick.playBg` at .88 opacity while focused. No white interaction outlines on buttons, switches, Back or Retry.

On TV, the selected order uses the red slash before its label and a quiet selected fill.

**Focus path:** header Back when present → actions → Retry when present → order switch when present → saga → recommendations. Up/Down follows these groups; Left/Right moves within actions, segments or rails. Skip missing groups. At rail ends, retain focus. Use `tvReveal` and existing repeat-key behavior.

On a subject swap, move remote focus to Play before replacing the old rail. Restore the previous subject’s scroll offset and invoking cell when stepping back. Background grid focus remains excluded while the modal is open.

## Loading, failure and navigation

**Loading:** show preview poster, title and year immediately. Reserve the successful layout:

- Skeleton bars for unresolved metadata facts.
- Three description bars, matching20 dp line spacing.
- Actual enabled Play, Details and My List controls.
- Bundled saga name cards immediately.
- Exactly two recommendation skeleton cells when that request is pending.

Use existing `Skeleton` rendering with `surface1/surface2`; no custom shimmer or spinner.

**Meta failure/offline:** replace the description slot with an inline wrapping row: “Couldn’t load details.” in `FlickText.body`, secondary, plus **Retry**, minimum48×48. Keep the slot at least60 dp high. Preserve successful artwork, known metadata and actions. Retry replaces only unresolved fields with skeletons.

**In-place Back:** reserve a header chrome band from y20–68. At depth1+, show a48×48 arrow target at x12. Give it the spoken label “Back to [previous title]”. Quiet focus fill only. The title block grows downward as required.

System Back, Esc and the header arrow pop subject history; root Back closes. Drag dismissal and scrim tap close the surface directly. Supply a Quick Look-specific barrier label instead of “Close playback queue”.

## Motion

- Container entry/exit remains the kit’s `sheetDuration`, `curveIn` and `curveOut`.
- Newly resolved subject content fades from0 to1 while translating upward8 dp over `artworkFadeDuration`, using `curveIn`.
- Subject swaps crossfade over `artworkFadeDuration`; outgoing phone/desktop content blurs from0 to2 dp. Skip blur on TV.
- Apply one coordinated transition to the subject body. Keep the sheet, handle and navigation chrome stationary.
- Poster press uses0.97 scale over `stateDuration`; TV focus uses existing `FlickTv` behavior.
- With `MediaQuery.disableAnimationsOf(context)`, all these transitions become instant cuts, without blur or displacement.
