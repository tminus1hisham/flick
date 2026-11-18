# Viewing history layout

Status: approved by the user on 2026-11-18.

## Current problem

The page uses a separate Back row, a large scrolling title and explanation, then full-width text entries.
Every entry has a heading-sized title and a separate text removal button. On desktop, related information
spreads across a wide screen; on phone, the repeated headings and actions make the list slow to scan.
Stored posters and progress are available but the page does not display them visually.

## Recommended approach

Use a compact poster list with one consistent content column. A poster grid would make episode details and
removal harder to compare; a text-only spacing adjustment would leave titles difficult to recognise.

- Keep Back and the page title in a compact header. Let the title wrap on small screens and at large text sizes.
- Centre the list on wide screens with a maximum content width of 960 logical pixels. Retain the house phone
  gutters and TV focus-ring clearance.
- Put a short description and the existing Clear all action above the list. Keep the destructive confirmation
  inline and explicit about resume positions, next episodes and watched marks.
- Each row shows a small 2:3 poster, title, optional episode subtitle, elapsed/total time and a thin progress bar.
  Use the existing cached-image component and its missing-artwork fallback. Next episodes display the existing
  Next episode label without a misleading zero-time progress bar.
- Use a trailing remove icon with a tooltip and a title-specific accessible label, retaining a 48-pixel target.
  Text wraps vertically; no fixed row heights or truncated episode details. Preserve TV reveal and focus return.
- Give the empty state a history icon, the existing No unfinished videos heading and one short explanatory line.
  Keep Clear all available when watched marks remain, and retain failed-save Retry even when the last row disappears.

## Scope and verification

Change `lib/screens/history.dart` and the existing history screen tests. Settings and Browse keep their current
entry points; `ViewingHistory`, storage, ordering, removal, clear confirmation and retry behavior remain unchanged.
No playback action, grouping, filters, new dependency or history-data migration is part of this layout change.

Verify narrow phone and desktop/TV at normal and 1.3x text, long titles, missing artwork, next episodes, unknown
duration, progress bounds, empty/watched-only states, remove and clear persistence, failed-save Retry and remote
navigation after scrolling/removing. Export representative phone and wide renders for visual inspection. Run
affected history/Settings route regressions, app/test analysis and the house design gates. Physical screen-reader
and TV viewing-distance acceptance remain separate from automated layout evidence.
