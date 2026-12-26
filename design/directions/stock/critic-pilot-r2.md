# Pilot critic, round 2 (mobile-qa-critic, Opus, 2026-11-27)

VERDICT: FAIL. Saved by the orchestrator; the critic is read-only.

| Round | Distinct | Hierarchy | Motion | Craft | States | Theme | A11y | Space |
|---|---|---|---|---|---|---|---|---|
| 1 | 8 | 7 | 5 | 7 | 8 | 8 | 6 | 8 |
| 2 | 8 | 8 | 7 | 7 | 8 | 8 | 6 | 7 |

Gates: stock PASS 0, colors PASS 0.

## Round-1 findings
- **Resolved:** 3 TV type, 4 MergeSemantics, 5 count gutter, 8 gutter alignment.
- **Partly resolved:**
  - 1 Focus plate: done for FlickButton, missing on the Next row.
  - 2 Next row crossfade: the content crossfades, but the fill and seconds cell hard-cut.
  - 6 Left edges: right at 1.0×, but it broke E04 at 1.3×.
  - 7 Glyphs: `offline` fixed; `empty` now reads as a microchip.
  - 9 Evidence: done, but the 600 cap doesn't take effect.

## Findings (1–4 block PASS)
1. **[a11y]** "E04" wraps to "E0 / 4" at 1.3×: the 12 dp inset leaves 32 dp in the 48 dp gutter. Measure the gutter as max(48, width of mono `E00` + 16), move the rule with it, and set `softWrap: false`.
2. **[motion]** The Next row's fill and seconds cell hard-cut on counting → finding and when Autoplay is switched off. Keep both mounted behind `AnimatedOpacity` (180 ms, `curveEmphasis`; instant under reduced motion), with IgnorePointer/ExcludeSemantics when hidden.
3. **[space]** The 600 cap has no effect under tight constraints. Wrap the block in `Align(topStart, heightFactor: 1)` + `ConstrainedBox(maxWidth: 600)`.
4. **[craft/a11y]** On desktop, the counting Next row's focus is the 8% tint only. Give it `plate: true` and add counting/finding focused renders.
5. **[craft]** The `empty` glyph reads as a microchip. Draw the perforations as two internal rails of 3 hollow holes, with nothing outside the frame.
6. **[craft]** The focus plate collides with neighbours in 8 dp Wraps (and with the TV lift). Use 12 dp spacing for notice actions and the failure Wrap, plus a render of a focused primary next to a secondary.
7. **[craft]** Inline rows double their rules (2 dp between rows). Draw the bottom rule only and let the host draw the first top rule.
8. **[states]** The Autoplay switch looks enabled while resolving. Apply 0.38 opacity when `onChanged` is null.
9. **[a11y, minor]** A disabled FlickButton still merges a tap action from its FocusFrame. Pass `onActivate: _enabled ? _activate : null`, and put the tooltip in semantics.
