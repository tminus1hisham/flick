# Stock widgets redesign: UX brief

Owner: Claude (senior UX). Visual layer: Codex (chief UI). 2026-11-26. Branch `stock-redesign`.

## Job

Flick passes its design gates, but its feedback surfaces still read as Material defaults:

- **Notices** ("Nothing found", "Couldn't load", "No streams", inline errors) are a grey icon, a sentence and an outlined or text button.
- **Retry** is a plain button that greys out while working.
- **The Up Next card** is a flat grey box.
- **The player failure screen** is a bare icon, two lines and two buttons on black.
- **Buttons** across the app are Material Text/Filled/Outlined with an ink ripple.

The user wants these redesigned so they feel as premium as the approved Quick Look and Discover screens.

Users: viewers on a phone (touch, one hand, often in the dark), Android TV (remote, 3 m away) and Windows (mouse and keyboard). Each moment is short and emotional: the film didn't start, the search is empty, the next episode is coming. The UI should calm the viewer, say what happened in one sentence and offer the single next step.

## Component inventory

| Family | Today | Sites |
|---|---|---|
| Notice, block (fills a grid/page area) | `CatalogNotice` (discover.dart:1300), `TvNotice` (discover.dart:1261) | discover ×12, anime, history, downloads `_EmptyDownloads` (native_downloads.dart:507), completion, replay |
| Notice, inline (inside a list) | title `_Notice` (title.dart:1495), torrent `_Notice` (torrent.dart:568), `_LiveNotice` (live.dart:376), `InlineFailure` (sources.dart:414), hand-rolled `Icon+Text+TextButton('Retry')` rows (discover.dart:1050, live_queue, movie_queue, settings, season_action, player tracks panel 4414-4487) | about 45 |
| Up Next card | `UpNextCard`, `NextEpisodeButton` (upnext.dart) | player bar, phone/TV/desktop |
| Playback failure | `_playbackFailure` (player.dart:4017), TV Retry (tv_player.dart:74, 525) | player |
| Buttons | Material `TextButton` / `FilledButton` / `OutlinedButton` / `IconButton` themed in theme.dart:524-583 with `InkRipple`; `ListTile` / `Card` in anime.dart | about 120 across 40 files |

Out of scope: media_kit's own control bars, `miruro_probe.dart` (debug), focus rings (approved, RULES.md), the buffering panel and LiveLoading scenes (approved).

## State matrix

| Component | Loading | Empty | Not found | Error | Offline | Success |
|---|---|---|---|---|---|---|
| Notice block | the screen's Skeleton (unchanged) | "No titles in this catalog yet" + Add sources | "Nothing found for “x”" + Clear search | "Couldn't load these titles" + Retry | "You're offline", plus saved downloads as a way out where it applies | not shown |
| Notice inline | row skeletons (unchanged) | "No streams for this episode" + Refresh / Add a source | "No 4K streams from this source" | "Torrentio didn't answer" + reason + Retry | the same, with offline wording | not shown |
| Retry action | **busy in place**: the label morphs to a small progress mark and the width holds | n/a | n/a | idle | idle; a tap re-checks | the notice fades out and content crossfades in |
| Up Next card | "Finding next episode…" fills the Next button (exists) | n/a | n/a | thumbnail fails → text takes the width (exists) | n/a | counting → Next; Watch credits dismisses |
| Playback failure | Retry busy in place; Live shows its LiveLoading scene (exists) | n/a | n/a | title artwork context + cause + Retry / Choose another server or source / Back | the copy says the connection dropped | resumes playback |
| Button | `busy` variant | n/a | n/a | n/a | n/a | n/a |

## Interaction and motion (Emil Kowalski, Apple)

**Pressable** (base of every tappable surface):

- Pressed feedback arrives on pointer-*down*: scale 0.97 at `pressDuration` 120 ms with a strong ease-out `Cubic(0.23, 1, 0.32, 1)`.
- Release is faster: 90 ms.
- No ink ripple. Afterglow uses quiet fills for hover/focus (RULES.md), so a ripple is the most "stock" signal left.
- Keyboard, remote and Select/Enter activation never animates the press. TV keeps `FocusFrame` lift and ring, and desktop keeps the quiet focus fill.
- Hover fill only for a desktop pointer.
- Haptic: `selectionClick` on primary actions only, on phone. None on TV or desktop.

**Button variants:**

- primary: accent fill, one per surface.
- secondary: surface2 fill, no outline. The outline look is what reads as Material.
- quiet: text only, with a fill on hover/focus.
- danger.
- icon: 48 dp target; desktop keeps the 32 dp visual.

Every variant has a `busy` state that keeps its width. Disabled is 38% opacity and announced.

**Notices:**

- Appear with a fade + 8 dp rise at `artworkFadeDuration` 180 ms ease-out, never from scale 0.
- Error → loading → content crossfades in the same box. If the two states read as two objects, add a ≤2 px blur at the crossfade's midpoint.
- No stagger: notices are frequent. One sentence and at most two actions (primary + quiet).
- Iconography is specific to the cause, not a generic ⚠, and in the direction's style.

**Up Next card:**

- Anchored bottom-right. Enters with opacity + 8 dp rise + scale 0.96→1 from the bottom-right origin at 200 ms ease-out. Exits faster (150 ms) along the same path (Apple spatial consistency).
- The countdown fill is linear (constant-rate motion). Seconds use tabular figures and swap without moving.
- Any interaction with the card stops the countdown (existing logic, unchanged).
- It never steals TV focus (approved TV direction).

**Playback failure:** a modal-weight state over the video area, centred (modals stay centred). Retry is primary, the escape route is quiet. Back always works.

**Reduced motion** (`MediaQuery.disableAnimationsOf`): opacity only, with no scale, rise or blur. The countdown fill still advances (it carries information) but steps once per second.

## Layout and scroll

Nothing in this round may add scrolling. Block notices sit in the space the content would fill. Inline notices replace one row's height plus at most one supporting line. All of it must survive 360×640 at 1.3× text and TV 1920×1080.

## Accessibility

- Every notice is a live region announcing its sentence plus "Retry available" where one exists.
- Buttons keep `semanticsLabel` and tooltips; busy announces "Retrying".
- 48 dp targets, visible focus, colour never the only signal (error notices carry an icon and words).

## Applied

- **ui-ux-pro-max:** empty-states (message + action), error-recovery (always a path), error-clarity (cause + fix), loading-buttons (busy in place), press-feedback / tap-feedback-speed (<100 ms), scale-feedback (0.95–1.05), exit-faster-than-enter, fade-crossfade, reduced-motion, color-not-only, aria-live-errors, primary-action (one per surface), number-tabular (countdown).
- **apple-design:** respond on pointer-down; spatial consistency (Up Next enters and leaves on the same path, from its anchor); feedback kinds (status, warning, error) without over-feedback; the Utility rule for haptics; reduced motion as a crossfade; wayfinding (the failure screen always shows a way out); craft (every timing a defended token).
- **emil-design-eng:** the animation decision framework (frequent actions get minimal motion; keyboard actions none); custom strong ease-out curves; durations under 300 ms; scale 0.97 on press; never from scale(0); origin-aware anchored card, modals centred; asymmetric enter/exit; blur to bridge crossfades; no stagger on frequent UI; "good defaults over options" (one kit, few variants).
