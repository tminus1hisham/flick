# Critic pre-screen, round 2 (mobile-qa-critic, Opus, 2026-11-27)

VERDICT: PASS (conditional). Reel Ledger v2 is the system. Transport Dock and Open Gate are KILL. Saved by the orchestrator; the critic is read-only.

| Direction | Verdict | Distinct | Hierarchy | Space |
|---|---|---|---|---|
| Reel Ledger v2 | KEEP | 8 | 8 | 8 |
| Open Gate | KILL | 7 | 7 | 7 |
| Transport Dock | KILL | 6 | 6 | 7 |

## Round-1 findings, checked against Reel Ledger v2
1. Decorative slash: resolved.
2. TV focus: resolved (surface2 backing + 1.03 lift).
3. Failure as a ledger: resolved, but the reel is drawn intact, with no displaced rim segment.
4. Numeral or icon: resolved, but a bare "00" reads as "OO".
5. Ordinals: resolved.
6. Up Next: resolved for counting only. Finding uses an inset pill; thumbnail-failed uses a white pill with no countdown.
7. 48 dp inline Retry: about 44–48 dp on the board; to be checked in Flutter.
8. States: resolved for the five listed. Not drawn yet: catalog empty + Add sources, inline "No 4K streams from this source", busy Retry inside a notice, and the offline wording on the player failure.

## Conditions for PASS (fix in the build)
1. Every notice action hugs its label, at least 88×48 dp, left-aligned in the column. None stretch.
2. Inline (stream-list) Retry is secondary (surface2). The accent stays for block notices and the player failure.
3. One Next-row style across counting, finding and thumbnail-failed: a square, full-width 48 dp row with the linear fill and a 48 dp seconds cell. Finding fills the same row.
4. Sprocket busy mark: three hollow 6×4 dp holes, radius 1, no inner cross, stepping opacity every 180 ms.
5. "00" gets a mono "results" label under it (metadata style). Draw the reel's displaced rim segment.
6. Up Next gutter: metadata "S2" above mono "E04". Drop the separate S2 line.

## Corner marks on the two player moments only?
No. They would be decoration: the card and the video already frame those moments, it would be a second containment language beside the ledger rule, and Reel Ledger's in-place crossfade already carries their one real idea.

## Phase-4 evidence required
- The 360×640 board at 1.3× text: no block over its content height, no overflow.
- Inline Retry measured at 48 dp.
- The four undrawn states from item 8.

This PASS covers the direction only. The build still has to score 8 or more on all eight rubric dimensions.
