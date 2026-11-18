# Cinematic completion

Approved direction, 2026-11-18: a cinematic takeover of the player area, mixing relevant movies and series. Reuse Afterglow, scoped addon metadata, history and playback handoffs. No dependencies, accounts, recommendation services, previews or automatic recommendation playback.

## UX and presentation

- Confirmed movie/final-episode completion opens an opaque full-area route with a token-duration fade, instant under reduced motion. Existing queues and episode Up Next keep priority. Escape, system Back and visible Back use the existing return behavior.
- Finished title backdrop under a dark gradient, completion status and large title. Preserve caught-up and downloaded-episode wording. A verified story successor is featured first; otherwise feature the best ranked match. Featured artwork, format/year, watched label where applicable and Play form one labelled action.
- Up to 12 additional poster actions in a horizontal, focus-revealing row headed “Because you watched [title]”. Wide layouts place the heading and featured pick beside each other; narrow layouts stack them. Desktop posters use the compact size; TV retains larger artwork.
- Replay/Restart and Back stay outside the content scroll. Content is allowed to scroll for recommendations, long titles and enlarged text. Use 48dp targets, token typography/colours, complete semantic labels and existing focus frames. Late metadata cannot navigate after dismissal.

## State matrix

| State | Presentation and actions |
| --- | --- |
| Loading | Finished title and backdrop, poster-shaped skeletons, replay and Back |
| Success | Featured match, mixed poster row, replay and Back |
| Empty / recommendation failure | Retain cinematic title/artwork; inline no-recommendations message, replay and Back |
| Offline | Cached artwork if present; recommendations may be absent; saved-file replay and existing bounded episode picker |
| Selecting | Inline “Opening title…”; prevent duplicate activation; Back stays active |
| Selection failure | Inline retry guidance; keep selected recommendation available |

## Ranking

Keep `TitleSuggestions` and its callers. Normalize source genres; use the first three distinct nonempty genres. For each, request the first supporting movie and series catalog (up to six calls), using the catalog's original genre spelling. Interleave rows before taking 32 eligible unique scoped candidates. Exclude the finished title, successor, watched titles, empty names and unsupported formats.

Enrich candidates through existing scoped metadata/cache with four workers and an eight-second enrichment deadline. Ignore failed and genre-disjoint candidates. Rank by Jaccard genre overlap, shared genre count, then a stable hash seeded by finished and candidate scoped identities. Return at most 13 matches. A deadline returns only completed matches and stops scheduling further requests; already issued HTTP requests finish through existing addon timeouts, with late results ignored. Metadata/catalog reads only; selecting Play performs stream lookup through the existing caller.

This supersedes `design/completion.md`'s two-catalog/three-pick discovery policy and sheet presentation. It does not expand the verified story registry or infer crossovers from names. Genre relevance is not plot/cast similarity; appropriate overlap between related titles is expected.

## Applied guidelines and validation

UI/UX Pro Max: labelled actions, 48dp targets, full state coverage and enlarged text. Apple design: predictable Back and reduced motion. Emil design engineering: token fade, stable controls during asynchronous work, reusable focus/artwork components. Ponytail: existing addons and result types, no new persistence, service, dependency or stream prefetch.

Regression coverage: Doctor Strange/WandaVision ranking fixtures; formats, bounded requests/concurrency, deduplication/ownership, watched successors, partial failures and deadline/late results. Completion covers confirmed EOF versus early stop, queue/Up Next priority, zero-position replay, retry/handoff, full-area layout, keyboard poster reveal/Escape, failure states and delayed dismissal. Real-font exports cover phone/desktop/TV at 1.0/1.3 with loading, error, empty, successor, ranked and replay/picker states. Public Cinemeta artwork is optional build-only fixture data, not a physical provider EOF test.

Verification results and remaining acceptance are recorded in the completion entry in `design/status-history.md` and `improvements.md` after the final checks.
