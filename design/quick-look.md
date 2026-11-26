# Quick Look and saga watch orders

Requested 2026-11-26. Tapping a title card opens a Quick Look card instead of jumping to the full Title page. The card shows where the title sits in its franchise (for example, Captain America → the Marvel order) and what else is like it. User decisions: tap opens the card; curated, bundled franchise orders (no TMDB, keys or new services); orders include series as well as films.

This is the brief and spec delta for one new surface in an app that already went through the pipeline. Afterglow tokens, the kit, the TV focus kit and the existing poster styles carry over unchanged.

## Users and jobs

- "Is this the one I want?" Confirm a title in two seconds, without losing your place in the row.
- "Where does this fit?" See the franchise order, where this title is in it and what to watch next. You can switch between release order and story order where a story order exists.
- "Show me more like it." Get a short, genre-matched row without leaving the card.
- Start watching in one more tap, or go to Details for streams, seasons and downloads.

## Surface and flow

```
Poster tap / Select ──▶ Quick Look ──Play──────▶ Watch Now (existing auto-stream, resume aware)
   (Home rows, Discover,     │      ──Details───▶ TitleScreen (existing)
    Browse grid, Watch       │      ──saga/more-like-this tap──▶ the same card shows that title (in place)
    Again, My List)          │      ──Back / Esc / scrim──▶ the previous title, or at the root the poster (focus restored)
                             └──drag down──▶ the poster, from any depth
```

- **Not changed:** the Discover hero's More info and Watch buttons, Continue Watching (it resumes playback), the completion takeover, the Title page's own actions and deep routes.
- The card returns a result, and the caller acts on it through its existing route. On Home that's `_watch` / `_open`, which already pause trailer previews (`_covered`). Elsewhere the default handler pushes `WatchNowScreen` or `TitleScreen`. The card never pushes a route on top of itself.

## Presentation per device

The card opens through existing kit containers, so no new container is added:

- **Phone:** the content-sized `showFlickSheet` (up to 85% of the screen, 544 dp on a 640 dp phone). It rises over `sheetDuration`. A drag or flick down closes the whole card. The draggable variant was rejected because it opens at 65% height and hides Details on a 360×640 phone (see decisions.md).
- **TV and desktop:** the kit's `showPlaybackSidebar`, a 440 dp right sidebar over a 25% scrim. It slides in from the right with `curveIn` and leaves the same way with `curveOut`. It restores focus to the poster.
- **Back, Esc, scrim and the header arrow** all step back through the in-card history first (the scrim goes through `maybePop`, so it respects the history), then close the card.
- **Reduced motion:** the kit already cuts to zero duration. Every in-card transition becomes an instant cut, with no displacement, scale or blur.
- Inside the card, the content of each newly shown title fades up 8 dp over `artworkFadeDuration`. It never scales from 0.
- No Hero flight (see decisions.md, "Quick Look ponytail gate").

## Content (top to bottom)

1. **Header:** backdrop, falling back to the poster, under the Afterglow gradient. The logo, or the name in `FlickText.detailTitle`. A meta line in `monoStyle`: year · runtime · IMDb rating · type. It shows only known facts and wraps between facts onto at most two lines.
2. **Description:** 3 lines with an ellipsis; Details has the full text.
3. **Actions:**
   - **Play** is the single primary action, using `playBg`/`playFg`. It reads "Resume 42:10" when history has a checkpoint and "Play S1 E3" for series, using Watch Now's existing next-episode rule.
   - **Details**, then a My List toggle (`ToggleAction`).
   - On TV, initial focus is Play.
4. **Saga strip**, only when `sagaFor(id)` matches:
   - The heading is the saga's name ("Marvel Cinematic Universe"), with "10 of 52" below it. A "Part of …" template was dropped because it misreads for names like "Star Wars". Position, cell numbers, spoken labels and the Next marker all come from the order currently selected.
   - A Release / Story switch follows when the saga has a story order. The choice is remembered for the session and shared with the Title page.
   - A horizontal rail of numbered posters. Each cell has its position number (mono), poster, name and year, and a series tag for series. The current title has the red slash and "Now"; white outlines are only ever focus, never "current". Watched titles get a quiet check (`titleWatched`). The first unwatched entry after the current one gets a "Next" label.
   - The current title is scrolled into view, centred, on open. Posters load lazily through `scopedMeta` for visible cells only. Until a poster arrives, a bundled name card shows instead of a skeleton, so the strip works offline.
5. **More like this:** `suggestTitles(meta, …).others` with the saga's own entries removed, capped at 12. It shows two skeleton cells while loading and is hidden when empty. A failure shows nothing; suggestions are optional.

The card scrolls; it's on the allowed-to-scroll list, because a saga strip plus a recommendation row can't fit in 640 dp at 1.3× text. The actions sit above the fold on a 360×640 phone at 1.0×.

## In-place title swap

- Tapping a saga or More like this cell replaces the card's subject with that title in place. The content crossfades over `artworkFadeDuration`, with a 2 dp blur on the outgoing layer (blur is skipped on TV for cost).
- Back, Esc, the scrim or the header's back arrow (shown once you're 1+ deep) steps back through every previous title; at the root they close the card. A drag-down always closes the whole card.
- Play and Details always act on the title currently shown.

## State matrix

| State | Card |
|---|---|
| Opening | The preview's poster, name and year show at once. Play, Details and My List are real, enabled controls, because they need only the preview. Only unresolved content (meta facts, description, recommendations) is skeleton. |
| Success | Full content as above |
| Meta failure or offline | Poster, name and year, plus the inline note "Couldn't load details." with Retry. Play, Details and My List stay usable. The saga strip still renders from bundled data with name cards. |
| No saga | No strip. More like this moves up. |
| No suggestions | No row, and no empty-state text. |
| Late result after dismiss or swap | Ignored. Each request is tied to the subject it was made for. |

## Interaction and accessibility

- **Press feedback:** posters scale to 0.97 on pointer-down over `stateDuration` and restore on release. The meta prefetch also starts on pointer-down, so the card fills sooner.
- **Targets:** 48 dp minimum. Every strip cell has a spoken label, for example "10 of 52, Captain America: The Winter Soldier, 2014, now". The Release/Story switch exposes its selected state.
- **Focus:** the route is named for screen readers ("Quick look, <title>"). Keyboard and remote focus starts on Play. After an in-place swap, focus moves to Play again; stepping back re-centres the strip on that title.
- **TV focus path:** header Back (when shown) → actions → Retry (when shown) → Release/Story → saga strip → More like this. Up and Down move between groups and skip missing ones. Left and Right move within a group, with `tvReveal`; focus stays put at a rail's end.
- **Haptics:** a light selection click only when the Release/Story choice changes, and nothing else.
- **Gestures:** the strip and row scroll horizontally, and the sheet drags vertically. The sheet's drag only begins on vertical-dominant movement (the default arena behaviour); the strip never captures a vertical drag.

## Applied

- **UI/UX Pro Max:** one primary CTA, 48 dp targets, full state coverage, skeletons not spinners, labelled icon controls, Dynamic Type without clipping, an escape route on every container, `modal-motion`, and a visible Back for in-card navigation (`back-stack-integrity`).
- **Apple design:** response on pointer-down; interruptible sheet drag with velocity dismissal; sheet and TV panel entering and exiting along the same path; a scrim to focus a modal task; reduced motion as instant cuts.
- **Emil design engineering:** never from scale 0 (content fades up 8 dp); blur masks the crossfade during the in-place swap; press feedback at 0.97; prefetch on press for perceived speed; no animation on keyboard-repeat actions (TV rail moves are instant); no hover peeks, because they'd fire tens of times a day.
- **Ponytail:** no new package, service, persistence or route type. A bundled registry, the existing meta cache, `suggestTitles`, `showFlickSheet`, `ToggleAction`, `FocusFrame`, `Skeleton` and `NetImage`. The swap history lives in widget state only.
