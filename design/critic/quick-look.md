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
