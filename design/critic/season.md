# Critic: Download a season (row and sheet)

## Continuation after round 2, 2026-11-14

The ten findings below have implementation fixes on `season-continue`; the independent verdict remains FAIL pending review. Idle actions use primary text with the house slash, TV actions use body typography and a stable status/marker slot, compact copy and mono counts fit the actual 20 dp phone gutters, and search reuses the kit download ring. The empty sheet offers Close and hides search controls. Save failure includes an icon and spoken inline feedback. Tests cover save rollback, polite phase announcements without count-tick announcements, TV action placement and shared ring progress. The unreachable storage-full return flag is removed; the spec now matches the real Downloads tab navigation.

Corrected exports `01`–`08` plus `09` (quality-save failure), `10`–`12` (real Title page on phone, larger text and TV) are in `design/critic/season/`. These are widget renders, not motion recordings or physical-device evidence.

## Round 1, 2026-11-14: FAIL

Scores: distinct 5, hierarchy 7, motion 5, craft 7, states 7, theme 8, a11y 7, space 6. Evidence: `design/critic/season/01`–`06` (widget renders, no device, no motion recording).

Findings, most severe first, and what was done:

1. **distinct:** a banner card with a trailing button; nested boxes with one radius; the only container in a pane of flat rows. → Flat row with a hairline divider, text action (accent when idle); the TV focus ring is the only container. Sheet options are flat rows.
2. **motion:** only the status text cross-faded; the action's width changed between states and reflowed the text. → One switcher keyed on the phase around icon, text, track and action; the action slot has a measured fixed width; the track fades.
3. **space:** two text lines always reserved (72 dp); the TV action sat 800 dp from its label. → Two lines only when the longest status wraps, otherwise 56 dp; on TV the action follows the status.
4. **hierarchy, a11y:** idle said "Download" twice. → Idle status is "Season 2 · 8 episodes to download"; the button keeps "Download" and its full spoken label.
5. **craft:** a Material check and red border marked the chosen quality on phone. → The house slash on phone and TV, no borders.
6. **craft:** the phone sheet's Cancel was a stock `TextButton`. → The file's own press button.
7. **a11y, TV:** focus could land on controls that do nothing. → Cancel is autofocused when nothing can be downloaded; a row with no action is not a focus stop.
8. **a11y:** the start of a run was never announced. → Announced when searching starts, at the end and on failure.
9. **states:** a failed quality save was swallowed after the sheet closed. → The sheet saves on choosing (`save`), reverts and says so inline on failure.
10. **flow:** "Downloads" pushed a second Downloads page. → `shellTab` in `lib/state.dart`: the page pops to the shell on its Downloads tab (`test/tv_shell_test.dart`).
11. **hierarchy:** the idle icon was brand red. → Secondary; the action is the accent.

Also after round 1: the "Download quality" row was removed from Settings. It pushed "Check for updates" off the TV App panel, and the sheet already holds the same saved choice at the moment it matters (`design/decisions.md`).

Not judged in round 1, for lack of evidence: motion on screen, device feel, TalkBack output, contrast, the row in place on the Title page. Added since: `07` (nothing left to download) and `08` (TV row with the focus ring).

## Round 2, 2026-11-14: FAIL

Scores: distinct 7, hierarchy 7, motion 8, craft 7, states 7, theme 5, a11y 7, space 7. Round 1's fixes 1, 2, 4, 5, 6, 7, 10 and 11 hold; 3, 8 and 9 hold in part. Second failure, so the next step is the user's call.

Open findings, most severe first:

1. **theme, a11y:** the idle "Download" label is accent red text at 14 dp on the background: 3.96:1, under the 4.5:1 text needs. Round 1's "accent when idle" introduced it. Fix: label in primary text, with the red carried by a non-text mark (the slash, or a 2 dp bar).
2. **hierarchy, TV:** the TV action is 14 dp beside a 16 dp status. Fix: TV body size, bold.
3. **space:** inside the page's 20 dp gutters at 360 dp the status column is about 188 dp, so every phase reserves two lines and idle wraps with an orphan word; "Season 2" repeats the chip above. Fix: idle "8 episodes to download", partial "6 queued · 2 not found"; export inside the gutter.
4. **distinct:** leading icon, title, trailing text button with stock glyphs. Fix: while searching, the leading glyph is the kit download ring filled to found/total (the episode rows' progress language), no linear track; counts in the mono data voice.
5. **craft, states:** the nothing-left sheet says "already downloaded" when some are still downloading, keeps the quality choice, and shows "Download 0 episodes". Fix: hide quality and the closing line, say "Nothing left to download", offer Open Downloads or Cancel only.
6. **states, a11y:** the save-failure line is violet text with no icon (the palette rule is icon and label); neither it nor the announcement has a test or render.
7. **motion, TV:** the TV action shifts sideways between phases and count ticks. Fix: size the status slot to the longest sample.
8. **craft:** the busy glyph (three dots) reads as an overflow menu.
9. **states:** "Downloads" now pops the Title page, so the spec's "stopped, Continue" state after storage full cannot be reached. Fix: amend the spec to say the row returns to idle, and delete the leftover flag.
10. **craft, minor:** phone action labels are centred in their slot, so the trailing edge is ragged; align to the end.

Not judged: motion on screen, the row in place on the Title page, TalkBack, device feel.
