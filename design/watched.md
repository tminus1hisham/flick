# Watched state and next episode: brief and spec delta

Follows `design/RULES.md`. Afterglow tokens and the existing kit: no new direction, preset or package.

## The problem

`ViewingHistory` keeps unfinished videos and drops one at 95%. Finish S1 E1 and Flick forgets the show: Watch Now reopens E1, Continue Watching loses the card, and the episode list looks untouched. Watch Now sits only on Discover's rotating hero, so Continue Watching is the viewer's real way back, and it is the place that goes blank.

## Users and jobs

- A viewer who finished an episode yesterday wants the next one in one tap, from Continue Watching.
- The same viewer pressing Watch Now wants the next episode, not episode 1.
- A viewer opening a show from My List wants to land on the season they are in, and see where they are.
- A viewer who watched four seasons elsewhere, or whose mark is wrong, wants to correct it.

## Rules

**Watched.** A video is marked watched when a checkpoint reaches the existing 95%, or when the player hands off to the next episode from the Up Next card or countdown, because an anime outro can start the card as early as 90%. The bar's Next button doesn't mark: tapping it at minute 5 means skipping, not finishing. All three players (addon, Miruro, offline) already save through `ViewingHistory.save`, so they all gain this.

**Next up.** Finishing an episode whose `Playback.meta` is known adds the following episode to history at position zero, flagged `isNext`. It is an ordinary entry, so these come free: most-recent-first order, the Continue Watching card, Remove in the History screen, the 100-entry limit and corrupt-entry tolerance. No timestamps are needed: order in the list already says which show activity is latest.

The following episode is the first one after it that isn't watched and has aired. A next episode that already has a checkpoint keeps it and moves to the front. If none qualifies, nothing is added.

**Watch Now (`videoToWatch`).** In order:
1. The latest history entry for this show, unfinished or next up.
2. Otherwise the first unwatched, aired episode after the show's latest watched mark. If there's none, the title page: Watch Now never starts a torrent for something already seen.
3. Otherwise the first regular episode, as today.

**Season.** A series page opens on the season of that same episode, once. The viewer's choice stays.

**Marking by hand.** Each aired episode row has a toggle.
- Marking drops any checkpoint for that episode, since it now reads as done. Unmarking in the same session restores it, so a mis-tap costs nothing.
- If the episode was the show's next up, the card moves on to the following episode, so marking E2, E3, E4 in order walks it forward. Marking other episodes adds no cards.
- A failed save leaves the previous state and says so inline on that row. The toggle is the retry.

**Rewatching.** Marks stay. A fresh checkpoint on a watched episode shows progress rather than the mark, and being newer it wins Watch Now. A later unwatched episode is preferred over a watched one, so a rewatcher who finishes E1 gets E2 by autoplay or by tapping it, not from Watch Now.

**Clearing.** Clear history wipes checkpoints, next-up entries and marks, because "clear" has to mean clear; its confirmation says so. Removing one entry in the History screen touches only that entry.

## State matrix

Everything is local and synchronous after startup, so there is no loading state or network dependency of its own.

| Piece | Loading | Empty | Error | Offline | Success |
|---|---|---|---|---|---|
| Episode row | The row skeleton, as today | No mark | Failed save: inline line on the row, previous state kept | Works | Mark, progress bar or Next |
| Continue Watching next card | None | Row hidden, as today | Opening it: the existing inline Retry | Card shows; opening it says to check the connection, as today | "Next episode" |
| History screen entry | None | "No unfinished videos" | The existing Retry | Works | "Next episode" in place of a time |
| Watch Now | The existing loading title | First episode | The existing error card | The existing error card | Plays, or opens the title page |

## Row states

One row shows at most one of these, in this order of precedence:
1. **In progress:** a progress line on the thumbnail. Spoken "in progress, 12:34 of 40:00".
2. **Next:** the row Watch Now would open. Spoken "next episode".
3. **Watched:** the mark. Spoken "watched".
4. **Unwatched:** nothing.

**Visual** (`lib/screens/watched.dart`). Designed by Claude, because Codex was out of usage; the user approved that on 2026-11-07. Codex reviews it when it is back. One language for the whole row, a line along the thumbnail's bottom edge:
- In progress: the accent line to how far in, and "27:00 left".
- Next: the house slash and a bold "Next" in the metadata line.
- Watched: a full line in `textSecondary`, the thumbnail at 55% opacity and the word "Watched", so it never relies on tone alone.
- The toggle is an eye: outlined in `textSecondary` to mark as seen, filled in `textPrimary` once seen. It replaces Miruro's chevron.

The toggle sits at the row's trailing edge: 48 dp, spoken "Mark S1 E3 watched" or "Mark S1 E3 unwatched", exposed with a toggled state. Unaired episodes have no toggle. It is a sibling of the row's button so TalkBack reaches both. On TV it is a second `FocusFrame`, Right of the row; the row keeps first focus.

## Motion and haptics

The mark changes on `stateDuration` with `curveIn`, instant under reduced motion. Marks don't animate on scroll or when the list first appears, only as the result of a tap. `selectionClick` on a phone toggle after a successful save, nothing on TV. No stagger.

## Scrolling

Episode lists and the History screen are already allowed to scroll. Nothing new scrolls.

## Cuts (ponytail)

- cut: a Play button on the title page → the right season opens and the row is marked Next, one tap away. Add it if viewers miss it.
- cut: "mark season" and "mark all previous" → the next-up rule looks only at the latest mark, so a viewer catching up marks one episode. Add it if viewers ask.
- cut: a next card for Miruro → it needs the episode list in the player, and Miruro passes no `meta`. Its rows still show marks and progress, and finishing is still recorded.
- cut: unaired next episodes in Continue Watching → `New-episode alerts` in `morefeature.md`.
- cut: a watched mark on posters and movies → marks are stored for movies, but only episode rows show them. Smart downloads and alerts can read them later.
- cut: dismissing a card from the row → Remove in the History screen covers it.
- kept: the toggle, because the 95% rule can't be corrected otherwise and a viewer new to Flick has no other way in.
- kept: restoring a checkpoint on unmark, because the toggle sits beside the row and loses a position otherwise.

## Applied

- **ui-ux-pro-max:** `color-not-only`, `touch-target-size`, `touch-spacing`, `icon-context`, `contextual-live-badge-updates`, `undo-support`, `error-feedback`, `error-recovery`, `excessive-motion`, `dynamic-type`, `reduced-motion`, `focus-states`.
- **apple-design:** agency and forgiveness (undo rather than a confirmation), wayfinding (where am I in this show), status feedback, multimodal causality (haptic on the actual state change), simplicity.
- **emil-design-eng:** the animation decision framework (a mark seen often on scroll doesn't animate; only a tap's result does), unseen details compound, no animation from nothing.

## Not verifiable here

`PlayerScreen` can't be pumped, so the save hook and its handoff rule have no widget test; the rules behind them are pure and tested. Nothing has run on a device.
