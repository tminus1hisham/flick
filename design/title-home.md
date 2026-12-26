# Title page and Home rework

Approved by the user 2026-12-26. Flow, wording and states by Claude; exact layout by Codex (see "Layout").
Platforms: phone (360x640 minimum), Android TV (960x540 dp), Windows (resizable; same layouts as TV).

## Jobs
1. Home: get back to what I was watching in one press; otherwise find something.
2. Title: decide whether to watch it, and start it in one press.

## Home
Order: header, Continue Watching (only with something unfinished), hero, Watch Again, My List, Because you liked X, catalogs.
With nothing unfinished the hero comes straight after the header. Movies and Shows filter the personal rows too.

- Header, phone: mark + "Flick", cast, search, queue. Pills below: Home, Movies, Shows.
- Header, TV and Windows: one row. Pills on the left, Search and Queue on the right. No mark or wordmark: the side rail has it.
- Anime and Live pills are gone; the tabs and the rail have both.
- Selected pill: red slash on grey. Solid red belongs to the one main action.
- Hero, phone: about 280 dp at normal text size. Logo or title, two-line synopsis, Watch Now, My List, More Info.
  No genre chips, no trailer button (it is on the Title page). Text growth makes it taller, never clipped.
- Carousel, phone: swipe, dots, a small pause. Screen readers get next and previous as actions on the dots.
- Carousel, TV and Windows: keeps previous, next and pause.
- My List has See all, which opens Browse on My List.
- Continue Watching card: three lines (title; episode or Movie; what is left). The played bar ends in the slash.

## Title
Order: artwork, name, facts, main button, secondary actions, synopsis, then All sources (film) or episodes (series).

- Main button: Play, Resume 12:34, Play S1 E4, Resume S1 E4. It starts playback; it never opens a list.
  Hidden when no source can be chosen automatically. While the details load, a skeleton holds its place.
- Secondary: My List, Like, Trailer (if there is one), Restart once a film or show has been started, Rewatch for a finished film.
- Facts line: IMDb rating, year, runtime or Series. Below it: Director and Cast names, when the source sends them.
- Synopsis: three lines on the phone; a press shows the rest in place. TV: as many lines as fit; Select on a cut one opens all of it.
- Genres: phone only.
- Where a source below starts: chips "From 1:02:05" and "From the beginning", only with a saved position.
- Film sources: heading All sources. Sources that answered with nothing get no filter chip and become one quiet line at the end:
  "No streams from WatchHub, Public Domain Movies". A failed source keeps its own Retry.
- TV focus starts on the main button when it exists, otherwise where it starts today. Right goes to what is beside it.

## States
| | Loading | Empty | Error | Offline |
|---|---|---|---|---|
| Home hero | skeleton at the final height | notice | notice + Retry | same as error |
| Home row | heading and poster skeletons | row hidden (personal, liked) | notice + Retry | cached page, else error |
| Title details | preview name and poster stay; skeleton for facts, button, synopsis | facts that are missing are left out | notice + Retry | same as error |
| Title main button | skeleton | hidden | hidden | shown; the player explains |
| Sources | row skeletons | one folded line | per-source Retry | per-source Retry |

## Interaction
- 48 dp targets, press feedback from the kit, haptics only on My List and Like when saved.
- White outline only on title cards and episode rows. The slash means selected or reached, never focused.
- Reduced motion: no slash movement, no carousel rotation. A screen reader also stops the rotation.
- Carousel: artwork and words crossfade; the buttons stay put.
- Allowed to scroll: both pages. The main button must be visible without scrolling at 360x640, 1.0x and 1.3x text.

## Applied guidelines
ui-ux-pro-max: primary-action (one main action), auto-rotation-controls (pause, stop on focus), content-jumping
(reserved heights), gesture-alternative (dots carry actions). apple-design: familiarity, wayfinding, 1:1 response on press.
emil-design-eng: no motion on key presses, under 300 ms, only transform and opacity.

## Layout
Geometry by Codex (2026-12-26), reviewed by Claude. Tokens and type styles are the existing ones.

Home, phone (360 wide, 20 gutters):
- Sections are 28 apart. Continue Watching card 260 wide, 12 apart; 16:9 artwork, track, 12 padding, three lines 4 apart.
- Hero at least 280 high, 16 padding, content at the bottom: logo in 220x40 or `heroTitle` (two lines), 8, two `body`
  lines, 12, then Watch Now (fills), My List 48, More Info 48, 8 apart.
- Carousel row 48 high, 8 below: dots, the current one a slash, and pause.

Home, TV and Windows: one header row, Search and Queue at its right end. Hero as today: 24 padding, logo 240x64 or 220x56,
synopsis 560 or 480 wide; Watch Now, My List, More Info in one row.

Title, phone: backdrop, 80x120 poster beside the name and facts, 16, main button (full width), 12, secondary actions as
24 dp icons over captions in equal columns, 12, synopsis, credits, genres. Main button bottom at 1.0x with a 24 dp status
bar: 24 + 68 + 120 + 16 + 48 = 276 of 640. A name and facts taller than the poster push it down by the difference.

Title, TV and Windows: left pane 264: artwork (100 to 148), name (two lines), facts (one line), main button, secondary icons,
then synopsis and credits in what height is left. The synopsis keeps two lines; credits go first, never the buttons.

Reached slash: the mark's slash, 12 high, standing on the 4 dp track at the end of the played part.

### Where Claude overruled Codex
- Title on the phone keeps the poster over the backdrop. Codex stacked a 320x120 picture above the name, which put the
  button at y 480 and broke the poster transition.
- The reached slash rises above the track. Inside it, it was 0.75 dp wide and red on red.
- Pills keep the compact 32 dp look in 48 dp targets that the user asked for in November.
- TV secondary actions stay beside the main button, not above the list in the other pane.
- Opt-in trailer previews on Home stay, and so do the kit's button haptics.

## Design critic
Round 1 (2026-12-26, commit a94915c): Home FAIL, Title FAIL. Report: `design/critic/title-home.md`. Most findings are fixed;
no second round has run, so neither page has passed. Not done, on purpose:
- The poster does not fly from Home to Title (Home 3): it needs its own tags on every row, for one transition.
- Phone rows stop at the page gutter instead of the screen edge (Home 12), and poster captions keep their size (Home 13).
- The slash does not slide between dots or pills (Home 2).
- TV focus on the main button stays quiet (Title 7): the user asked for quiet highlights in November.
- The name stays text and the poster stays (Title 8).
- Skeletons and the TV panes swap without a crossfade.
