# Critic: Download a season (row and sheet)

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
