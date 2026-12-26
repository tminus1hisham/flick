# Live list and Search before typing

Approved by the user 2026-12-26. Flow and wording by Claude; Search layout by Codex, one overrule below.

## Live
- Headings: Live now, Today, Tomorrow, then "Tuesday 29 December", then Finished or postponed. Only headings with games
  are shown. `liveSections(events, now)` in `lib/live.dart` holds the rules and is pure.
- Days follow the device's calendar. Times read "Today, 18:00" or "Today, 6:00 PM", by the device's clock setting.
- A live game has a solid red LIVE tag. It does not grow twice at larger text.
- A screen reader hears each row once. The Multiview picker uses the same list.

## Search before typing
- Recent searches (at most 8, newest first), each with a remove button, and Clear all. Then Browse by genre.
- A search is remembered when it is submitted or a result is opened, never per keystroke. The list stays on the device and
  is left out of backups (`deviceOnlyKeys` in `lib/backup.dart`).
- A genre opens Browse on that genre. Genres come from the catalogs that support them; none, no section.
- Phone: recents in one line that scrolls sideways, genres in two columns. TV and Windows: grids.
- `SearchIdeas` (`lib/screens/search_ideas.dart`) serves phone, TV and Windows.
- Claude overruled Codex: no card around the whole panel and no outlines on the items. White outlines stay for title cards
  and episode rows.
