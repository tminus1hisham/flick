# Startup intro directions (2026-11-13)

Brief: `design/splash.md`. Codex's full notes, with every keyframe and curve: `codex.md`. Storyboards (untracked PNGs): `1-cut-open.png`, `2-through-the-cut.png`, `3-title-edit.png`. The boards are concept previews; the mark's proportions drift in them and the home screen is illustrative. The geometry in `codex.md` is what gets built.

| | Concept | Wordmark | Length | Codex rank |
|---|---|---|---|---|
| 1 Cut Open | Home shows through the slit, then the screen splits along the slash like two shutters and the red halves leave with them | No | 1.4 s | 1 |
| 2 Through the Cut | Home shows through the slit, then the camera pushes through it until the slit is the whole screen | No | 1.45 s | 3 |
| 3 The Title Edit | The mark shrinks beside a "Flick" wordmark, then home is exposed in blocks: hero, first row, the rest | Yes | 1.38 s | 2 |

## UX critique (Claude)

**1 Cut Open: recommended.** The slit does the work, so the identity and the reveal are one idea. Nothing is ever half-transparent: every pixel is black, red or home. Cheapest to paint (two moving clips, no blur). Risks: the board shows the red halves as odd blobs; built, they are the two real halves of the mark on either side of the slit. The 280 ms hold must not feel like a stall, so the warm glint in the slit should keep moving through it.

**2 Through the Cut.** The most cinematic idea, but at about 1050 ms most of the screen is solid accent red. On a TV in a dark room that is a bright red flash, and a 45-66x zoom is the kind of motion that reduced-motion users switch off. It would need the red dimmed as it grows, which brings back the half-faded look the user rejected.

**3 The Title Edit.** The only one that shows the name, which a first launch arguably needs. But the reveal is three rectangular wipes tied to the home layout; when home is still loading it exposes blocks of skeletons, and on TV the blocks differ again. It is the closest of the three to a template.

**Option:** direction 1 with direction 3's wordmark beat is possible (mark and "Flick" as a title card, then the cut opens), at the cost of about 300 ms and a mark that has to travel back to centre or split off-centre. Not recommended unless the name on screen matters to the user.

No critic pre-screen was run on the directions (it is an Opus agent; skipped to save usage).
