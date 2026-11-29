# DramaWave in Flick

Branch: `feature/dramawave`, isolated at `.worktrees/dramawave`, based on committed main `4edd084`. Existing main-checkout changes are excluded.

## Approved behavior

- Discover gets one labelled **Popular · DramaWave** row and its existing Browse route. No new navigation destination. Searching while that catalog is selected stays within DramaWave.
- Reuse series details, numbered episodes, My List/Favourites, viewing history, resume, subtitles and the shared player. The source can be disabled in Sources.
- On phones, DramaWave opens **portrait up**, with the complete vertical frame (`BoxFit.contain`) regardless of the movie picture-fit preference. Fullscreen uses the existing landscape action; exiting fullscreen returns to portrait. Leaving the player restores normal app chrome/orientation. TV/Windows retain their normal player layout.
- Free episodes play inside Flick. Locked and web-unavailable episodes are labelled and rejected before returning media. No purchase, coin spending, unlock endpoint, user account extraction, gateway or subscription integration.
- Automatic next-episode playback waits for the final frame, including episodes longer than three minutes. It stops before a known locked/unavailable episode. Manual episode failures retain current playback and explain the restriction.
- Downloads are deferred and their actions are hidden for this source. No new dependencies or preference keys.

## Portrait feed (2026-11-29)

- Phone playback with complete episode metadata uses a persistent feed route around the shared player. Swipe up for the immediately following episode and down for the previous one; explicit changes start at zero, while initial entry retains its resume position. Provider metadata order and native episode IDs are authoritative. No jumping over locked/unavailable episodes.
- Tap the unobstructed video to pause/resume. Back/title remain at the top; Episodes, Subtitles, Next, fullscreen and tools sit on a right-side rail; position, scrubbing and ±10 seconds remain at the bottom. Speed, volume and supported PiP are in tools, alongside all existing tools. The companion action remains available where supported. Vertical volume/brightness gestures remain in landscape; portrait vertical gestures change episodes.
- Automatic advancement respects Auto Next and the sleep timer and waits for genuine completion. There is no early countdown/card in the feed. Transitions slide vertically with house motion tokens, or change immediately with reduced motion. Panels, controls, touch lock, background and PiP do not accept feed gestures. Background/PiP cannot advance the feed.
- With Auto Next enabled, active playback enters the preload window eight seconds before a known end. Only the immediate free next episode is prepared, paused and muted, with five seconds targeted readahead and a 16 MiB standby media-cache cap. Promotion reuses the open engine, restores volume/rate and reapplies caption preferences before playback; it does not reopen the URL. Preloading creates no history checkpoint. The active session retains the normal player cache limits.
- Failed preparation does not disturb current playback and is not retried every position tick. An explicit transition can resolve again through existing loading/recovery. Repeated transitions coalesce; leaving, backgrounding, PiP or choosing another episode cancels stale preparation. Sessions own and release their starter and engine once. Unknown duration and Auto Next off skip speculative loading.
- The existing TV/Windows and landscape controls remain. Legacy playback without complete episode metadata retains its existing controls rather than inventing episode order. Caption padding clears the portrait bottom controls and side rail and resets in fullscreen/PiP.

Applied design guidance: UI/UX Pro Max's labelled touch targets and gesture alternatives; Apple Design's safe areas, familiar playback controls and direct manipulation; Emil Design Engineering's purposeful transitions and reduced-motion behavior. Existing Afterglow tokens, kit panels and dependencies are reused.

Verification receipts: `build/drama-feed-verified-tests.log` (63 passing feed/player/engine regressions, including 13 feed checks), `build/drama-feed-export.log` and `build/drama-feed-visual/` (real-font 360×640/390×844 at 1×/1.3×/2×), plus the final analysis/build/full-suite receipts recorded in the work-history entry. Android preparation initializes the video surface before opening HLS: attaching it only at promotion flushed the native demuxer cache in the first device probe. Physical native acceptance remains separate from fake-engine and layout evidence.

## Source evidence (2026-11-27)

Connected Redmi 2201116TG, Android package `com.dramawave.app`, version 2.1.10. Observed Home categories, ranking and vertical episode playback with synopsis, episode selector and VIP download action. The installed app's custom scheme is `dramawave://dramawave.app`; it is not used for Flick playback.

The official website is `https://mydramawave.com`. Its public client bundle `index-CteT3AkP.js` and the `use-home-page-store-LfibUmeb.js`, `use-series-item-BwjTxpHM.js`, and `search-page-DiaVljj5.js` chunks expose the normal anonymous web-session contract against `https://api.mydramawave.com`:

| Request | Use |
|---|---|
| POST `/h5-api/anonymous/login` | Fresh anonymous session for a random local device identity |
| GET `/h5-api/homepage/v2/tab/list` | Current tab key and position |
| GET `/h5-api/homepage/v2/tab/index` | Modules and initial shows |
| POST `/h5-api/homepage/v2/tab/feed` | Module key and unchanged opaque next cursor |
| POST `/h5-api/search/drama` | Search with the website's `scence: series_tag` payload |
| GET `/h5-api/drama/info?series_id=…` | Show details, stable native episode IDs, access state, streams and subtitles |

The site's share endpoint only returned one episode per sampled title; it is not a full-show catalog. The full web detail endpoint returned 34 episodes for **Slowly, Then Forever** (13 free, 21 locked) and 60 for **The Alpha King's Virgin Bride** (13 free, 47 locked). No unlock requests were made.

The latest Dart live probe returned 52 catalog titles, nine additional titles on the next page, 20 search results for Romance, an H.264 HLS master with separate audio, and 31 subtitle tracks for the first sample. The branch APK was installed in place on the Redmi with matching signing identity and preserved app data. Discover → Quick Look → Play and Continue Watching reached portrait playback; screenshots show the complete vertical video. Fullscreen entered landscape and Back returned to portrait. The reported 180-pixel toolbar overflow was reproduced and corrected with wrapping controls, safe-area margins, a seek bar above the toolbar and matching gesture exclusion bands. Normal and 2× text layouts have widget coverage. Audible output, controlled consecutive automatic handoffs, captions and locked-boundary device acceptance remain outstanding.

Search limitation: the official service can return no items even for a title present in its catalog (observed for Slowly, Then Forever). Empty results omit `items`; they are treated as empty, not malformed. No unrelated recommendation fallback or unverified title mapping is inserted. Broad queries such as Romance return results.

## Implementation and verification

`lib/dramawave.dart` keeps anonymous credentials only in memory, shares login, renews after an unauthorized response, bounds responses to 4 MiB and requests to 15 seconds, caches metadata for ten minutes and resolves fresh episode details for streams. Media/subtitle URLs require HTTPS without user-info. Catalog pagination keeps opaque cursors and removes repeated show IDs. `Addons` maps the provider into the existing Stremio-shaped records and uses `ContentScope` for ownership. IDs are `dramawave:<show>` and `dramawave:<show>:<native-episode>`; no canonical-ID migration is needed.

Run `dart run tool/dramawave_spike.dart` for the live source contract. It prints counts and a title, without credentials, URLs or response bodies. `test/fixtures/dramawave/detail.json` is a reduced captured response with example media hosts and no session/tracking fields. Unit and widget tests cover access enforcement, pagination overlap, fresh search, source toggles, session renewal, malformed input, stable resume identities, locked-content feedback, no downloads, portrait/fullscreen restoration and completion-only autoplay.

Remaining device acceptance and current validation receipts are recorded in the work-history entry and improvements backlog. Public web interfaces can change; only the DramaWave source should fail if they do.
