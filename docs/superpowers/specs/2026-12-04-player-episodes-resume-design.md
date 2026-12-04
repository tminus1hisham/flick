# Player buttons and the Episodes "Resume panel": design

Date: 2026-12-04. Status: awaiting the user's approval.
Visual spec (Codex): `design/episodes-resume-codex.md`. Mockup: `design/mockups/episodes-resume.html`, render `design/mockups/episodes-resume.png`.
Where Claude's calls below differ from the Codex spec, this document wins.

## Intent
The user dislikes the box and ripple that appear behind Windows player buttons after a click, and the Episodes sidebar's alignment and look. They use the sidebar mostly to **jump to the next episode** and **see where they left off**. They asked for a distinctive design, not a tidy-up.

## Goals
- Mouse use of the player bar leaves no fill, box or ripple behind any button.
- Keyboard and TV-remote users still see clearly which button is selected, using a brand mark instead of a box.
- The Episodes panel makes Next the biggest one-click target, and shows the current episode's time left at a glance.
- The Episodes and Subtitles side panels share one shell (width, insets, header line) that lines up with the player's top inset and stops above the transport bar.

## Non-goals
- Other screens' buttons (Home, Title, Settings): `FocusFrame.button` keeps its current feedback everywhere outside the player bar.
- The phone's media_kit controls.
- Up Next card, queue and tools panels, apart from sharing the side-panel shell where noted.

## Anti-goals
- A focus marker that only shows on a mouse click, or none at all for the remote.
- A second "Now playing / Next" copy that makes the list confusing.

## Approaches considered
- **A. Resume panel (picked by the user):** the right-hand sidebar, rebuilt around Now playing and Next, followed by the season list. Titles have room; it works with a remote; it covers part of the video.
- B. Filmstrip above the bar: keeps the video visible, but shortens titles and makes long seasons scroll sideways with a mouse.
- C. Polish the current list: cheapest, but not distinctive.

## Design

### Player bar buttons (Windows and TV controls, `tv_player.dart`)
From Codex, accepted:
- **Rest:** icon `textSecondary`, transparent.
- **Mouse hover:** icon `textPrimary` (120 ms). No growth.
- **Mouse press:** icon dips to 0.92 scale (60 ms) and comes back (120 ms). With reduced motion, the icon goes straight to `textPrimary` at 80% instead.
- **Keyboard or remote focus:** `textPrimary` icon bracketed by **two accent slashes** (3 × 16 dp, 20° lean), the brand's SlashMarker. No box.
- **Disabled:** `textSecondary` at 38%.
- The play/pause disc keeps its round shape as a 1 dp `outline` ring with a transparent middle.
- When the Episodes panel is open, its button shows a short 3 × 8 dp accent slash under it.
- Input type is tracked explicitly: a pointer press hides the focus marker even though the button keeps focus. The next keyboard or remote key brings it back.
- 48 dp targets and tooltips stay.

### Shared side-panel shell
- Used by Episodes and Subtitles on Windows and TV.
- Width `min(440, screen − 48)`. Right edge flush with the screen; the top runs to the screen's top edge.
- On Windows and TV the panel stops above the transport (bottom 128 dp), so the bar stays visible and usable. The phone keeps a full-height panel.
- `surface1` at 94%, with a 1 dp `outline` line on its left edge.
- Padding 24 at the sides and 27 at the top, so the header lines up with the player's back button and title.
- It slides in over 240 ms and out over 180 ms. With reduced motion it appears instantly.

### Episodes panel contents
- **Header:** "Episodes" and a Close button. Below them, a season selector: a 48 dp `surface2` field showing "Season 2 · 8 episodes". It opens an anchored list of up to 288 dp with 48 dp options. Specials comes first.
- **Now playing:** a slash plus the label "NOW PLAYING", the episode number and title, then a progress line with the time left in mono.
  - *Claude's call:* drop Codex's "Continue watching" line. You are already watching it.
- **Next:** a large thumbnail, then a slash plus "Next", then the number and title. The whole block is one click and one focus stop. An unreleased Next keeps its size but can't be activated, and shows "Airs <date>".
- **Season list (Claude's call, differs from Codex):** shows **every episode of the season in order**, including the playing one and the next one, so the numbers never jump (01, 02, 05). The playing row says "Playing" and the next row says "Next", each with the slash. The heading reads "SEASON 2 · 8 EPISODES", not "Rest of season".
- **Rows:** 64 dp high (72 on TV), with an 80 × 45 thumbnail. Each row shows:
  - progress along the bottom of the thumbnail
  - for a watched episode: a dimmed thumbnail (55%), a full bar, a `success` check and "Watched"
  - for a started episode: "12:04 left"
  - for an unreleased episode: "Airs Dec 11" in `warning`, inactive
- **Browsing another season:** Now playing and Next appear only when they belong to that season. Otherwise the list starts straight away.
- **Hide spoilers:** blurs every unwatched thumbnail (sigma 16), including Next's. Text and progress stay sharp. When it's on, a footer reads "Spoilers hidden".
  - *Claude's call:* the footer's "Esc to close" shows on Windows only.
- **Opening and errors:** the chosen episode's second line becomes "Opening episode…", and double activation is blocked. If it fails, "Couldn't open this episode. Try again." appears under the season selector.
- **Focus:** Windows: a 2 dp inset accent outline. TV: the existing white 3 dp ring with a 3 dp gap. Keyboard or remote focus starts on Next when it can be played; otherwise it starts on the playing row. Closing returns focus to the Episodes button.
- **Opening:** the panel opens scrolled so that Now playing and Next are both visible.

### Reuse
`SlashMarker`, `ThumbnailProgress`, `NextMarker`, `NetImage`, `Skeleton` and the spoiler blur are reused, along with `history.entry`/`isWatched` and `settings.hideSpoilers` (the Title screen's episode row already combines these). There are no new packages.

## Constraints
- Afterglow tokens only.
- No ripples and no spinners.
- Reduced motion is honoured.
- 48 dp targets.
- Existing tests: `test/episodes_test.dart` and the TV/player controls tests. Update them where the specified behaviour changes; never just to get them passing.
- Gates from `CLAUDE.md`: analyze, affected tests, design gates. Windows release build for a visual check.

## Left to the builder
- Widget structure.
- Where the input-type flag lives, as long as it is limited to the player bar.
- Exact image placeholders.
