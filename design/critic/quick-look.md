# Quick Look: QA critic

## Round 1 (2026-11-26): FAIL

VERDICT: FAIL
scores: distinct 7, hierarchy 8, motion 5, craft 6, states 6, theme 7, a11y 6, space 7

Findings, summarised (the full text went to the makers):

1. motion: resolved content hard-cuts in; needs a shared fade-up.
2. motion: the swap moves the chrome, slides about 10 dp instead of 8, and centres mismatched layers with no AnimatedSize.
3. a11y: focus after a swap and back isn't restored; the outgoing layer stays focusable.
4. a11y: TV caption splits mid-word at 1.3×.
5. a11y: TV Play focus is barely perceivable.
6. theme: the sidebar header gradient seams into surface1.
7. craft: the header artwork is boxed by insets; the phone sheet has three tones.
8. states: missing evidence (More like this, offline name cards, series/resume, saga-less title); failed poster lookups are cached for the session.
9. space: dead band under the meta line.
10. space: the strip intro is too tall; one-row heading.
11. distinct: the top half reads stock; add a franchise reel mark.
12. motion: order change hard-cuts the rail; the Title strip uses a stock route to Details; press and prefetch are missing at Home/Browse.
13. craft: press state sticks during horizontal drags.
14. craft: the centred rail leaves a sliver.

Decision on 11: keep the 48x72 thumbnail (it is in the user-approved mockup) and add the mono reel mark above the title.

## Round 2 (2026-11-27): FAIL, escalated to the user

VERDICT: FAIL
scores: distinct 7, hierarchy 7, motion 7, craft 6, states 6, theme 5, a11y 6, space 7

1. theme: the reel mark text fails contrast over the backdrop; it needs a scrim pill with textPrimary.
2. a11y: Play focus disappears under reduced motion (the focus state is gated on `!still`).
3. states: More like this shows raw IDs. The export fixture had no names, which is a test-data fault.
4. states/a11y: a series shows "watched" on its saga cell after 2 of 9 episodes; it should show progress.
5. craft: phone scroll content paints over the handle and the rounded top (Clip.none).
6. motion/states: Play jumps 24 dp when the meta facts resolve (the 2-line loading reservation).
7. hierarchy: the saga context is repeated; the reel mark should show only the count, and the heading only the name.
8. craft: the desktop back arrow sits flush at y0.
9. space: 24 dp dead space per cell at 1.3x (a wrapped facts line is always reserved).
10. motion: desktop loses the swap blur and AnimatedSize (gated on `!context.tv`).
11. craft: the stock scrollbar thumb shows in the desktop sidebar.
12. states: missing evidence for standalone with suggestions, the loading skeleton row, and Retry focus on TV.
13. space: the header without artwork is an empty 140 dp band with a grey box.
