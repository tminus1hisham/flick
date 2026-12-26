# Design critic: Home and Title, 2026-12-26, round 1 (commit a94915c)

Evidence folder: `c:\Users\PC\Desktop\obed\stremio\.worktrees\browse-refresh\build\critic-title-home\`. Code paths are relative to `c:\Users\PC\Desktop\obed\stremio\.worktrees\browse-refresh\`.

**Limits on both reports**
- There is no recording or device evidence. Motion and States come only from code.
- Contrast is computed from the `lib/theme.dart` tokens and sampled render pixels.
- I viewed the PNGs directly, except `windows-1.0-film-sources.png`, `windows-1.3-film.png` and `windows-1.3-film-sources.png`. In both Windows sizes, film and film-sources are byte-identical files, so there is no scrolled Windows evidence.
- Not scored:
  - Two blank posters in `phone-1.0-home-rows.png` look like capture timing, because the 1.3 render shows them.
  - Episode thumbnails are blank in the TV and Windows show renders, so real episode rows are unproven.
- `gates.txt` passes stock and colors with 0 violations.
- Tags: **[new]** = introduced or made worse by this diff. **[old]** = already there.

---

# HOME

```
VERDICT: FAIL
scores: distinct 5, hierarchy 7, motion 5, craft 6, states 5, theme 5, a11y 5, space 6
```

**Why the low scores**
- Distinctiveness is capped at 5 by the blacklist entry "text-only empty states" (finding 1). Without the cap it is 7. The slash on pills, dots, the rail and the played bar is a real signature, but the hero and poster rows are the standard streaming layout.
- Motion, States, Theme and Accessibility each hit an "automatic ≤ 5" condition (findings 1 to 4).

**Findings, ranked**
1. **[states, distinct] [old, and the diff moved the row error without fixing it] Empty and error states are bare text.**
   - Evidence: `lib/screens/home.dart` 331 (no catalog), 489-492 (row error), 548 (empty row), 696-701 (hero error and empty). The "Add a movie catalog…" line has no action, although `onAddSources` is available.
   - Fix: use the kit's `FlickNotice`, as Title already does.
     - Hero: a block notice at `_phoneHero`/`heroHeight`. Use `LedgerGlyph.empty` with a primary "Add a source", or `LedgerGlyph.source` with a primary "Retry".
     - Rows: `NoticeLayout.inline` with Retry.
2. **[motion] [old; the slash cut is new] Hero, pills and dots all change by hard cut.**
   - Evidence: `home.dart` 636-645. `_go` only calls `setState`, so logo, synopsis and position jump. Artwork blanks to the skeleton colour before fading in. Pills (447) and dots (774) swap the slash through `Visibility` or a ternary. The spec's reduced-motion line says "no slash movement", but there is no slash movement to turn off.
   - Fix:
     - Crossfade artwork and details together with an `AnimatedSwitcher` keyed by `previewKey(p)`, at `artworkFadeDuration` (180 ms) and `curveIn`.
     - Slide one slash between dots and between pills by transform, at `cardEnter` (200 ms) and `curveMove`, so it can be retargeted mid-move.
     - Use `Duration.zero` under reduced motion and for key presses.
3. **[motion] [old] Home to Title is a plain page push.**
   - Evidence: `home.dart` 188-191 uses `MaterialPageRoute`. The Title poster has a `Hero` tag (`title.dart` 325), but nothing on Home or in Quick Look carries a matching tag, so it never flies.
   - Fix: tag only the tapped source with a per-instance tag such as `(rowKey, previewKey)` and pass it to `TitleScreen`. That avoids the duplicate-tag clash that `design/home.md` warns about. For the hero's More Info, fly the backdrop.
4. **[theme, a11y] [old style, now also used on My List] "See all" fails contrast.**
   - Evidence: `phone-1.0-home-new.png`, `home.dart` 439. Accent `#D91C2B` on `#080808` is 3.96:1 at 14 px bold, and the minimum is 4.5:1. Inactive dots use `outline` at 2.09:1.
   - Fix: "See all" text in `textPrimary`, keeping the arrow in accent (icons need 3:1). Dots in `textSecondary` (9.77:1).
5. **[a11y] [old, shared shell] The nav label breaks mid-word at 1.3x: "Downloa / ds".**
   - Evidence: every `phone-1.3-home*.png`, `lib/main.dart` 278. It also pushes that icon out of line with the others.
   - Fix: clamp nav label scaling to 1.15 with `MediaQuery.withClampedTextScaling`, or `maxLines: 1` with `FittedBox(scaleDown)`.
6. **[hierarchy] [new, caused by the reorder] With history, tapping Movies or Shows appears to do nothing.**
   - Evidence: `phone-1.0-home.png`, `home.dart` 329-341. Continue Watching, Watch Again, My List and Because you liked ignore `_type`. Only the cropped hero strip at the bottom changes.
   - Fix: filter those four by `_type`, and hide a row that becomes empty.
7. **[craft] [old, worse now the button is wider] The Watch Now label is off-centre.**
   - Evidence: `phone-1.0-home-new.png`. The button spans x 72-424 px and its content 112-312, leaving 40 px on the left and 112 on the right. Title's Play is centred.
   - Fix: use the kit's `FlickButton(kind: primary, icon: Icons.play_arrow_rounded)`. That also removes these mismatches with Title: 12 vs 8 radius, sharp vs rounded play icon, and regular vs bold label on TV.
8. **[craft] [new] Unselected pills look lopsided.**
   - Evidence: `phone-1.0-home.png`, `home.dart` 447. "Movies" has about 27 dp on its left and 10 dp on its right, because the hidden slash keeps its space.
   - Fix: keep the pill width but centre the label when unselected. For example, place the slash in a `Stack` or translate the label by half the slot. Better still, let the moving slash from finding 2 open the slot.
9. **[states] [new for the liked row; hero height old] Heights are not held while loading.**
   - Evidence:
     - `home.dart` 700: the hero skeleton leaves out the 56 dp carousel row, so everything below drops when titles arrive.
     - 288: the placeholder heading reads as an unfinished sentence, "Because you liked".
     - 288-290: a new like turns the existing row back into skeletons. A null result then collapses it.
   - Fix:
     - Reserve hero height + 56.
     - Show the skeleton only when there is no earlier `snapshot.data`.
     - Until the name is known, use a skeleton bar as the heading.
10. **[a11y] [old] The carousel keeps rotating under a screen reader.**
    - Evidence: `home.dart` 594. `_running` ignores accessible navigation, so content changes every 10 s while it is being read.
    - Fix: add `&& !MediaQuery.accessibleNavigationOf(context)`, and put the title name in the "Featured title" value.
11. **[craft] [old] Row headings sit at different heights.**
    - Evidence: `windows-1.0-home-rows.png`. Heading to poster is 47 px for My List (with the 48 dp link) and 30 px for Because you liked.
    - Fix: `minHeight: 48` on every heading row in `HomeRow` and `_LoadingRow`.
12. **[space] [old] Phone rows stop dead 20 dp from the right edge.**
    - Evidence: `phone-1.0-home.png`, `phone-1.0-home-rows.png`. The next card is sliced against a black strip.
    - Fix: move the 20 dp gutter from the page `ListView` into each row's scroll padding, so rows run to the screen edge.
13. **[hierarchy] [old] Poster captions are too large for 100 dp posters.**
    - Evidence: `phone-1.0-home-rows.png` shows "Dexter: Resurrecti…" at normal text size.
    - Fix: change `FlickText.cardTitle` (16/700) to 13-14/600 at `home.dart` 561.
14. **[craft] [new] Small items.**
    - The hero's My List has no haptic, although the spec asks for one on save (`home.dart` 684).
    - A faint arc is still visible at the hero's bottom corners (`phone-1.0-home-new.png`, `tv-1.0-home-new.png`). Use `Clip.antiAliasWithSaveLayer`, or end the artwork before the solid part of the gradient.
    - When a backdrop has its own title baked in, that title ghosts behind the synopsis (`phone-1.0-home-new.png`). Move the gradient to 0.92 at stop 0.6.

**Meets the spec**
- Section order, header and pill set are right.
- Pill targets are 48 dp.
- The three-line Continue Watching card and its slash look good.
- TV focus starts on the first unfinished title.

---

# TITLE

```
VERDICT: FAIL
scores: distinct 6, hierarchy 7, motion 5, craft 6, states 6, theme 8, a11y 5, space 5
```

**Why the low scores**
- Distinctiveness is 6 with no blacklist cap. Poster beside name over a faded backdrop, a full-width red button and icons over captions is the common streaming details page. Only the slash chips are Flick's.
- Theme passes: white on accent is 5.06:1, and the facts text over the Dune art is about 7.7:1.

**Findings, ranked**
1. **[space] [old chips; the folded empty line is new and was not carried through] Filters push sources off the screen.**
   - Evidence: `phone-1.0-film-sources.png`. Two filter groups take four rows, about 210 dp, and the first stream starts near y 424 of 640. In `phone-1.3-film-sources.png` it is five rows, about 267 dp, and barely one stream shows. Three of the four source chips (WatchHub, Comet, Public Domain Movies) returned nothing, so tapping one leads to an empty list.
   - Fix, at `lib/screens/title.dart` 1051-1056:
     - Leave `_nothing(a)` sources out of the chips.
     - Drop the row when one source is left.
     - Put each group in a single horizontally scrolling 48 dp row on the phone.
2. **[a11y] [old limits, still failing this spec] The title's own name is cut at 1.3x.**
   - Evidence: `phone-1.3-show.png` shows "Dexter: Resurrecti…". The spec lets a taller name push the button down.
   - Fix: at `title.dart` 339 allow 3 lines and clamp `detailTitle` scaling to about 1.15, so "Resurrection" fits the 224 dp column.
3. **[hierarchy, space] [new conflict] Resume appears twice.**
   - Evidence: `phone-1.0-film-resume.png`, `tv-1.0-film-resume.png`, `title.dart` 1044-1050. "Resume 1:02:05" is the main button and again a chip, with "Choose a source to resume." below. That contradicts a button that starts playback itself. It also hides Start over in the source list and costs 120 dp on TV.
   - Fix: remove the chip row and sentence. Add "Start over" (`Icons.replay_rounded`) to the secondary actions whenever a film has a saved position. `replayLabel` returns null for that case today.
4. **[motion] [new for the synopsis and button; old for the push and TV pane] State changes are hard cuts.**
   - Evidence: `title.dart` 1529 in the diff (the synopsis jumps open), 346-369 (skeleton to content), 582 (TV episodes to streams through `IndexedStack`), and the plain push from Home (Home finding 3).
   - Fix:
     - Synopsis: reveal with a clipped transform and fade over 200 ms, `curveEmphasis`.
     - Skeletons: crossfade over 180 ms.
     - TV pane: fade over `artworkFadeDuration`.
     - Use `Duration.zero` under reduced motion.
5. **[states] [new] TV and Windows have no loading skeleton in the left pane.**
   - Evidence: `title.dart` 505 shows nothing for the main button until details load, and 514 returns an empty box for the synopsis. The action icons then drop by the button height plus 12 dp (about 76 dp on TV) when details arrive. The spec says a skeleton holds the button's place. The phone does this; it has no facts skeleton, though.
   - Fix: while loading, show `Skeleton(height: 64 on TV / 48 on Windows, radius: buttonRadius)`, two text-line skeletons, and a facts bar on both layouts. On error, show none of them.
6. **[hierarchy] [new] On TV you cannot read enough to decide.**
   - Evidence: `tv-1.0-film.png`, `tv-1.3-film.png`. The synopsis is cut at two lines with no way to see the rest. Genres added to the facts line are cut to "Adve…" or "Acti…", and the spec's facts line has no genres.
   - Fix:
     - Remove genres from `title.dart` 502.
     - Use the 100 dp artwork whenever the pane is under 520 dp high. That gives 48 dp, or two more lines.
     - Make the synopsis focusable, with Select opening the full text in the kit panel.
7. **[a11y] [old kit behaviour, now on the page's first focus] Focus on the TV main button is hard to see.**
   - Evidence: `tv-1.0-film.png`. The plate is `#242424` on `#080808` (1.29:1), and the red fill only shifts to `#DB2E3C`.
   - Fix: `design/RULES.md` reserves white outlines for cards, so invert the focused primary instead. Use `playBg` fill with `playFg` label on TV.
8. **[distinct] [old layout, kept] The page reuses the poster and the picture instead of owning the title.**
   - Evidence: `phone-1.0-show.png` shows the same portrait twice.
   - Fix: use `meta.logo` for the name, as Home's hero does, with text as the fallback. When a logo exists, drop the poster and give the name the full width. Cut the backdrop's lower edge along the 20° `slashLean` instead of a plain fade.
9. **[craft] [new] Secondary actions are not in equal columns.**
   - Evidence: `phone-1.0-film.png`. Three 74 dp cells sit left with an empty right quarter. The spec says equal columns.
   - Fix: at `title.dart` in `_TitleActions`, use a `Row` of `Expanded` cells instead of `Wrap`.
10. **[hierarchy] [new] Three red items compete.**
    - Evidence: `phone-1.0-film.png`. Play, the saved My List and the filled Like are all red, and captions do not change with state.
    - Fix: show "on" as a filled icon in `textPrimary` with a caption change ("In My List", "Liked"). Keep solid red for Play.
11. **[craft] [old; the "All sources" heading and "No streams" line are new] TV left edges and row icons are uneven.**
    - Evidence: `tv-1.0-film.png`, `tv-1.0-film-sources.png`. "All sources" is at x 430, chips and "Torrentio" at 440, and the "No streams from…" line at 450. The download icon centres at y 362, the queue icon at 371 and the row at 378.
    - Fix: put all text on one inset (440). At `title.dart` 1257 use `CrossAxisAlignment.center` and build both icons with the same control.
12. **[states] [old] A missing episode picture looks like endless loading.**
    - Evidence: `title.dart` 1545 shows a `Skeleton` when `thumbnail == null`, and `tv-1.0-show.png` shows the effect.
    - Fix: show a `surface2` tile with the episode number in `cardTitle`.
13. **[hierarchy] [old rule, now more prominent] "Restart" sits beside "Play S1 E1".**
    - Evidence: `phone-1.0-show.png`, `lib/screens/replay.dart` `replayLabel`.
    - Fix: return "Restart" only when the show has progress or a watched episode.
14. **[craft] [old] A gear opens Sources.**
    - Evidence: every Title render, `title.dart` 300 and 630. The rail uses `Icons.extension_outlined` for Sources and the gear for Settings.
    - Fix: use `Icons.extension_outlined` here.

**Meets the spec**
- The main button's bottom edge is at 276 dp at both 1.0x and 1.3x, visible without scrolling at 360x640.
- Phone captions, credits and the folded empty-source line read well.
- Error and no-stream states use the kit notice with Retry.

---

**Highest-value fixes**
- **Home:** 1, 2, 4, 5, 6 and 7.
- **Title:** 1 to 6.
- **Before the next round:** add renders of loading, empty and error states, plus a recording of Home to Title and a carousel change. Without them Motion and States stay code-only.
