Round 2, 2026-12-27, commit 58850dc. Round 1: `title-home-round1.md`.

# Design QA: HOME and TITLE (branch browse-refresh)

**Evidence used**
- Screenshots:
  - Opened at full size: every Home success render, most Title success renders, and a few state renders.
  - Read from the 1.0 contact sheets: the other state renders.
  - Not opened: the 1.3 loading, error and empty renders, the 1.3 film-nosource and film-failed renders, windows-1.3-film, tv-1.3-film-sources and the 1.3 motion strips.
- Code and gates: read home.dart, continue_watching.dart and progress.dart. Read parts of title.dart, theme.dart and changes.diff, not all of them. gates.txt shows stock 0 and colours 0.
- Contrast: measured by sampling pixels in the PNGs.

**Evidence missing (nothing captured, as instructed)**
- A large-phone size, a real screen recording, a reduced-motion capture, and a Home to Title strip for TV or Windows.
- Reduced motion was checked in code only. The carousel, synopsis and progress bar honour it.
- Offline is specified as "same as error", so there is no separate evidence for it.
- The spec in the folder has no motion map for Home to Title. RULES.md points to one in `design/spec.md`, which I did not open.

"Branch" means a fault in this branch's changes. "Before" means it was there already.

---

# HOME

```
VERDICT: FAIL
scores: distinct 8, hierarchy 7, motion 5, craft 7, states 8, theme 8, a11y 7, space 7
```

**What works:** The slash is a real identity: selected pill, rail, carousel position and the played bar. Continue Watching comes first and is clear. There is one red action. 1.3x text clips nothing.

## Findings that keep a score below 8

1. **[motion] Home to Title is the platform's plain push.** Before.
   - Evidence: `motion-open-phone-1.0.png`, 40–120 ms. Two full pages slide and ghost over each other, although both show the same artwork.
   - Code: `home.dart` `_open` uses `MaterialPageRoute`. `theme.dart:491` sets the stock `PredictiveBackPageTransitionsBuilder`. Title has a poster `Hero` (`title.dart:327`), but Home has no matching one, so it never flies. The rubric caps a plain push at 5.
   - Fix:
     - Wrap the featured artwork and Title's backdrop in a `Hero` with a shared tag such as `('backdrop', previewKey(p))`.
     - Open Title on a fade route of `sheetDuration` (280 ms) with `curveEmphasis`. `EpisodeRoute(crossfade: true)` in `kit/route.dart` is already close to this.
     - Use zero duration for reduced motion.

2. **[motion] The phone carousel goes through black instead of crossfading.** Branch.
   - Evidence: `motion-carousel-phone-1.0.png`. At 160 ms the hero is empty. At 200 ms the logo pops in on black, then the artwork fades. The TV and Windows strips do crossfade.
   - Late decoding in the test may exaggerate this, but the code allows it. A search of home.dart, title.dart and widgets.dart found no `precache` call, and `NetImage` runs its own 180 ms fade inside the 180 ms switcher.
   - Fix: when `_detail` returns, and after each `_go`, call `precacheImage` for the next and previous artwork and logo. Start the switch once the artwork is ready, or after 300 ms at most.

3. **[craft] Phone rows are cut off 20 dp short of the screen edge.** The Continue Watching gutter line is from the branch; I did not check when the poster rows got theirs.
   - Evidence: `phone-1.0-home.png`, `phone-1.0-home-rows.png`, `phone-1.3-home-rows.png`. The Dune card and third poster end in a hard vertical cut at x = 340 dp, with a black strip beside them.
   - Cause: the page list has 20 dp side padding and the rows sit inside it with a gutter of 0.
   - Fix: set the phone list's horizontal padding to 0. Set `HomeRow.gutter` and the Continue Watching `gutter` to `pageGutter`, so rows bleed to the edge. Pad the header, hero, carousel row and notices by 20 themselves.

4. **[hierarchy] Phone poster captions are too heavy and get cut.** Before.
   - Evidence: `phone-1.0-home-rows.png`. "Dexter: Resurrecti…" is cut at normal text size.
   - Captions are `cardTitle` 16/700 under a 100 dp poster, against 20/700 row headings. TV uses 14/500 for the same caption.
   - Fix: use `FlickText.metadata` (12/500) in `textPrimary`, and update `HomeRow.height` to match. "Resurrection" then fits.

5. **[space] Phone sections are about twice as far apart as the spec.** The padding is from before; the branch added the uniform 48 dp heading.
   - Evidence: `phone-1.0-home-rows.png`. There is about 55 dp from the My List captions to "Because you liked", and about 75 dp under a one-line caption (`windows-1.0-home-rows.png` looks the same). The spec says 28.
   - Cause: 12 list padding, 12 + 12 section padding and the centred 48 dp heading add up.
   - Fix: on phone, drop the section's vertical padding from 12 to 0 and keep the list's 12. Reserve a second caption line only if a title in the row wraps.

6. **[a11y] Rows have no heading semantics, and every "See all" sounds the same.** Before.
   - Evidence: `home.dart` `HomeRow` and `_LoadingRow`, and `continue_watching.dart`. The only `header: true` across Home, Continue Watching and Title is `title.dart:1711`.
   - On TV and Windows, "See all" is only an arrow whose label is "See all" (`tv-1.0-home-new.png`).
   - Fix: wrap the three heading texts in `Semantics(header: true)`. Give `HomeAction` a spoken label such as "See all, Popular Movies".

7. **[a11y] On TV with no history, focus starts on Search instead of Watch Now.** Before; the branch kept it on purpose when Continue Watching is empty.
   - Evidence: `tv-1.0-home-new.png`, `home.dart` `_header`. A new viewer's first Select opens Search, not the page's one red action.
   - Fix: focus Watch Now once the featured titles arrive, unless the viewer has already moved. Keep Search as the fallback while loading, on error and when empty.

## Optional polish
- **Synopsis crossfade:** on TV and Windows two synopses overprint and can't be read at 80–120 ms (`motion-carousel-tv-1.0.png`). Fade the old words out over the first 40%, then bring the new ones in. Branch.
- **Loading hero:** it is one flat block (`phone-1.0-home-loading.png`). Add skeletons for the logo, two lines and the button, since RULES.md asks for a skeleton that mirrors the layout.
- **Error rows on TV and Windows:** the rule starts left of the heading, and Retry floats short of the right edge (`tv-1.0-home-error.png`). Align both to the hero's edges.
- **Continue Watching label:** a film reads as "Dune: Part Two, , resume at…". Drop the empty part and say what is left.

---

# TITLE

```
VERDICT: FAIL
scores: distinct 7, hierarchy 8, motion 5, craft 7, states 6, theme 5, a11y 8, space 7
```

**What works:** Play or Resume is unmistakable and stays at the same height at 1.0x and 1.3x on the phone. The facts line is tidy. Sources with nothing fold into one quiet line. A failed source keeps its own Retry (`windows-1.0-film-failed.png`).

## Findings that keep a score below 8

1. **[theme] The back arrow fails contrast on bright artwork.** The scrim is from before; the branch re-laid it over the shorter backdrop.
   - Evidence: `phone-1.0-film-loading.png`; the same artwork shows in `phone-1.0-film-error.png`.
   - The arrow (#F4F7FA) measures 2.33:1, 3.01:1 and 3.27:1 at three points around it. Icons need 3:1. Any title with a pale or orange image has this problem.
   - Fix: put a 40 dp circle of `FlickTokens.failureScrim` (72% background) behind Back, Cast and Sources while the artwork is under them. By calculation, that gives about 13:1 on the worst sample.

2. **[states] Play stays when every source has answered with nothing.** Branch.
   - Evidence: `tv-1.0-film-nosource.png`, `zz-states-phone.png`, `zz-states-windows.png`. The spec's state table says the main button is hidden here.
   - A red Play sits beside "No streams for this movie", and on TV it also holds focus. That gives two red buttons and a main action that cannot work.
   - Code: `_PlayButton` depends only on `mainPlay(...)`. `noStreams` exists only in the source list (`title.dart:1077`).
   - Fix: pass the source list's settled `noStreams` up to the page and hide the button. Move TV focus to Refresh streams, and bring the button back if a refresh finds something.

3. **[motion] Opening the page is a plain push.** Before. This is Home finding 1, and one fix covers both.
   - Evidence: `motion-open-phone-1.0.png`. The Title poster is still blank until about 240 ms.
   - The synopsis expansion is good: 180 ms on a token, with reduced motion handled (`motion-synopsis-phone-1.0.png`).

4. **[distinct] The page could belong to any streaming app.** Branch layout, within the approved geometry.
   - Evidence: `phone-1.0-film-resume.png`, `tv-1.0-film.png`, `windows-1.0-film.png`. It is backdrop, poster, wide button and three icons. On TV and Windows it is a small picture beside a list on flat black. Flick's slash appears only in the filter chips.
   - Fix, in two parts using existing pieces:
     - When there is a saved position, put `FlickProgress(slash: true)` directly under Resume with "1:43:55 left". It ties to the Home card and tells the viewer something.
     - On TV and Windows, draw the backdrop behind the left pane and fade it to `background` before the list, so the title sets the mood of the page.

5. **[craft] Filter chips are 48 dp blocks, not the house pills.** Before; the branch only centred them.
   - Evidence: `phone-1.0-film.png`, `tv-1.0-film-resume.png`, `windows-1.0-film-resume.png`. Home uses 32 dp pills in 48 dp targets, which is the owner's rule. Title's selected chips fill the whole 48 dp with a 12 dp radius, so two stacked rows outweigh the sources.
   - Fix: give `FlickChoice` a pill form with a 32 dp surface, `pillRadius`, `surface1` when unselected and 8 dp of vertical target padding. Use it for start position, source, quality and season.

6. **[craft] Phone source names break in the middle of a word at 1.3x.** I did not trace when this row was last changed.
   - Evidence: `phone-1.3-film-sources.png`. "Release.2160p.WE / B-DL.x265" breaks mid-word, and "1337x" drops to its own line after a dangling dot. Each row grows to about 119 dp.
   - Cause: the quality badge and two 48 dp icons leave about 155 dp for the name.
   - Fix: above 1.15x text, move the badge into the detail line and let the name use that 68 dp. Insert zero-width breaks after "." and "-". Keep each dot joined to the item after it.

7. **[craft] The right pane has three left edges.** Not attributed.
   - Evidence: on TV, "All sources" starts at 440 and its rows at 430 (`tv-1.0-film.png`). "Episodes" starts at 430 and its thumbnails at 450 (`tv-1.0-show.png`). Windows repeats this at 396/386 and 386/406. The gap from heading to chips also differs between film and show.
   - Fix: use one text edge for headings, chips and row content, with focus padding hanging outside it. Use the same 12 dp from heading to chips on both.

8. **[space] Episode rows waste the pane.** I did not trace the row height's history.
   - Evidence: `windows-1.0-show.png`, `tv-1.0-show.png`. A 54 dp thumbnail and two short lines take 108 dp each, so TV shows three episodes. On Windows the watched button sits over 500 dp from the title it belongs to.
   - Fix: reduce the row pitch to about 78 dp (54 plus 12 above and below). That shows a fourth episode on TV. Cap the Windows list at about 720 dp, or use the spare width for a two-line episode synopsis.

## Optional polish
- **Red icons:** saved My List and Like are red on TV and Windows but white on the phone (`tv-1.0-film.png`, `phone-1.0-film.png`). The branch made the phone white. Use white filled icons everywhere, so red stays with Play.
- **Failed source chip:** Comet looks normal in `tv-1.0-film-failed.png`, and its failure is below the fold. Mark the chip, for example "Comet · no answer".
- **TV action names:** the list, like, trailer and restart icons have no visible words. Show the focused one's name beside the row.

---

# Fix order

- **Both screens:** the shared artwork transition (Home 1, Title 3) is the largest single gain.
- **Title:** the no-source Play button (2) and the back arrow contrast (1) are small and are real faults.
- **Home:** the row bleed, captions and spacing (3, 4, 5) all sit in `HomeRow` and the page padding, so do them together.
- **After the fixes:** re-render every state at 1.0 and 1.3, plus the open strip for TV and Windows. A real recording on a device is still owed for motion.
