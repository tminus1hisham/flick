# Critic: Skip button and Settings rows

## Round 1 (2026-11-05): FAIL

Scores: distinct 7, hierarchy 8, motion 5, craft 7, states 7, theme 8, a11y 8, space 8. Saved by Claude because the critic's role can't write files. Evidence: `build/skip-device/` and `build/autostream/skip-*.png`. No TV or emulator run, no TalkBack, no recording of the motion; those judgements rest on code and widget tests.

1. Motion: the auto-skip row appears and goes as a hard cut, jumping every row below it by about 60 dp in one frame (`settings.dart`).
2. Motion, craft: on TV the button replays its entrance whenever the bar or seek hint flips, because the `Stack`'s conditional children are unkeyed (`tv_player.dart`). The critic established this by reading the code.
3. Distinct: on a bright frame the accent slash goes muddy (about 1.1:1 on the composited fill), leaving a grey outlined box.
4. States: the matrix says a sheet hides the button, but the speed and volume sheets don't. Found by reading the code.
5. Craft: holding Up on TV pops the bar after the skip, because repeats fall through to `tvPlayerKey`.
6. Motion: abutting segments swap the label and card width in one frame.
7. States, evidence: the renders place the button at a fixed offset, not where the code puts it, so the gap to the TV bar has no visual evidence and only a one-sided test.
8. Distinct, a11y: the rows carry state only as a word in the label, and the dependent row has the same rank as its parent.
9. Craft: `Icons.double_arrow` is heavier than the other row glyphs.
10. Hierarchy, copy: "Skip intro button: On" undersells what it controls.

Checked with no finding: the user's directions (translucent, just above the controls, nothing announced); enter, exit, press and reduced motion against the spec's tokens; label contrast about 5.3:1 on white; 48 dp height; no clipping at 1.3×; design gates.

## Round 2 (2026-11-05): FAIL, narrowly

Scores: distinct 8, hierarchy 8, motion 8, craft 7, states 8, theme 8, a11y 8, space 9. Round 1's findings resolved, with the three rejections in `design/skip.md` left standing. No TV or emulator run, no TalkBack, no recording of the motion.

1. Craft, blocking: the slash sat off-centre in its opaque cell (13 dp left, 5 dp right), and worse at 1.3×, because the cell was a fixed width while the marker scales.
2. Motion, low: closing the auto-skip row took twice `stateDuration`, because the outgoing row held the space until it was removed.
3. Evidence: the current Settings rows and the current card over real video had no capture.

Both fixes were applied after this round; a third round is the user's call.
