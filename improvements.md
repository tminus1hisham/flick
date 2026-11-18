# Improvements

Moviepire acceptance reviewed against implementation and device evidence on 2026-11-04; see item 4.

Audited against the current source and recorded verification on 2026-11-03. Implementation work and source-backed suggestions are listed below in priority order. Implemented features with outstanding physical-device checks are listed separately; they are not new feature work. Source inspection does not establish device acceptance. Item numbers remain stable for existing references in `CLAUDE.md` and design documents.

## How agents maintain this list

- Read this file before planning app changes and review it before finishing a task.
- Check the current implementation before starting an item. If its completion criteria already work, remove the item instead of rebuilding it.
- Remove an item once implemented and appropriately verified. Do not retain checked boxes or a completed-items archive here; use version history.
- For partial work, keep only the remaining gap. If device verification is outstanding, state that explicitly rather than treating the feature as absent.
- Add concrete, useful improvements discovered during work, with the current gap, user benefit, completion criteria, and relevant source or code evidence. Merge duplicates and keep the list prioritized. Do not add speculative features simply to grow it.
- Adding an idea does not authorize implementing it. Keep unrelated improvements out of the current task.

## Implementation work

### 33. High priority: Windows movie/series stutter when switching apps

- **Gap:** the user reports both picture and audio stuttering in WandaVision episode 8, 4K through Torrentio, after clicking another app while Flick remains visible in split screen or on a secondary monitor (2026-11-18). This differs from item 32's picture-only freeze after skips. The stutter's cause is not established.
- **Evidence:** desktop lifecycle auto-pausing is corrected in both single-player video paths and Multiview; 58 affected regressions pass and app/test analysis is clean. An isolated native replay passes movie/Live/two-player Multiview advancement and manual-pause preservation during injected lifecycle changes (`build/desktop-focus-native.jsonl`); this local clip does not reproduce the 4K torrent or physical app switching. `lib/screens/player.dart`, `lib/screens/live_multiview.dart`, `lib/multiview.dart`, `build/desktop-focus-verified-tests.log`.
- **Done when:** reproduce switching apps with the affected source and monitor setup; measure buffering, audio/video progress and decoder/render drops before/after focus loss; correct the demonstrated cause and verify smooth movie/series/Live/Multiview playback while unfocused. Include manual pauses, exclusive Multiview audio and phone/TV background/PiP behavior. Synthetic lifecycle and local-file checks alone do not establish multi-monitor/provider acceptance.

### 32. High priority: Windows torrent picture freezes after episode changes/skips

- **Gap:** the user reports audio continuing over a frozen image in How I Met Your Mother and WandaVision episode 3, particularly after Next or recap/intro skips (2026-11-16). `StuckWatch` in `lib/stall.dart` watches playback position, so a video-only failure can escape it. The root cause has not been established; no speculative decoder fallback was added.
- **Evidence:** native public H.264 local-file sessions/skips/Next handoffs passed, with moving-video captures. The production Windows torrent HTTP/range server also completed isolated local-piece-fixture sessions; these do not reproduce swarm availability or the affected encodings, and obscured captures are not picture acceptance. See the newest `design/status-history.md` entry and `build/desktop-torrent-probe.jsonl`.
- **Done when:** reproduce the affected torrent path, distinguish stalled decoding from rendering/piece delivery using picture evidence, fix the demonstrated cause with a regression, and confirm moving video/audio through Next and consecutive recap/intro skips on Windows. Preserve the source and checkpoint; do not silently switch providers based on advancing audio alone.


Ideas from a review of [WuPlay](https://github.com/wuplayapp/wuplay-releases) (closed source; README, full changelog to v0.9.5 and issue list read on 2026-11-04). "No match" means a code search of `lib/` and the Android sources found nothing. Version numbers are WuPlay's. Automatic stream choice, fallback and IntroDB skipping from the same review are implemented (`design/autostream.md`).

### 16. High priority: Android TV Watch Next row and deep links

- **Gap:** No match for a Watch Next integration; the manifest shows only a launcher intent filter (`android/app/src/main/AndroidManifest.xml:34`). WuPlay: v0.8.1, v0.8.3; preview channel still requested in its issue #97.
- **Benefit:** Continue Watching appears on the TV home screen, one press from playback.
- **Done when:** unfinished videos appear in the Android TV Watch Next row, selecting one resumes it, and finished or removed videos leave the row.

### 22. High priority: Settings dial, second critic round

- **Done 2026-11-08 (branch `settings-dial-findings`):** every open finding in `design/critic/settings.md`, including rows passing behind the rim's curve, the choice sheet, the App stop's skeleton, failure style and version line, the motion fixes, one right edge, the 12 dp indent and the export test's tail. Built by Claude while Codex was unavailable, so Codex should re-review the visual changes.
- **Next:** a second visual critic round on the current inline quality choices and searchable bounded language selector (2026-11-16); the refreshed real-font Settings export passes, but this does not clear round 1's FAIL. The rim's faintness (critic 16) waits for the device check in item 14.

### 19. Medium priority: playback and catalog controls

- **Show, hide and reorder catalogs; rename addons** (v0.5.0, v0.6.4). The catalog cache shipped on `foundations` (2026-11-13): Home's rows are kept on disk for six hours and shown offline.
- **Are You Still Watching** (v0.6.5), **"Ends at" time** (v0.3.1) and a **player status line** with resolution and bitrate (v0.9.4).
- **Upcoming schedule** (v0.5.2), using the `calendar-videos` catalog already in Cinemeta's bundled manifest (`lib/addons.dart`).
- **Done when:** each is removed from this list as it ships, with phone and TV coverage.

### 23. Medium priority: the rest of the player under test

- **Done 2026-11-14 (branch `backlog-23-27`):** `PlayerScreen` gets its player from `newPlayerEngine` (`lib/player_engine.dart`: `MediaKitEngine` in the app, a fake in `test/player_screen_test.dart`). The settle hold, the early-end check, the retry position, `http_persistent=0` and the live seek range each have a test that fails with the wiring removed.
- **Remaining:** the fake draws no picture, so media_kit's phone bars and the fullscreen route are still not built in tests; the TV controls are. Not yet under test: automatic switching's toast, Up Next's hand-off, subtitles loading, a skip during a tap burst. No independent review ran on the change.

### 24. Medium priority: Windows and TV parity acceptance

- **Desktop keyboard/fade acceptance (2026-11-18):** remaining: physical keyboard and Windows screen-reader acceptance. All 129 affected regressions, full app/test analysis, design gates, Windows release build and isolated real-engine replay with a freshly compiled native runner pass. The replay injects Flutter keys; keep that evidence separate from physical input and screen-reader acceptance. See the newest work-history entry.

- **Episodes acceptance:** provider-backed pack/addon switching, Windows screen-reader and physical TV/phone acceptance remain outstanding. Current integrated analysis, the 1,402-test Flutter suite, 141 latest shared-control/render checks and a fresh normal Windows release pass; normal/1.3x toolbar and Episodes renders were reviewed (`build/finalise-*.log`, newest work-history entry). The implemented unique-pack reuse and same-addon resolution do not need rebuilding.

- **Compact controls (2026-11-15):** Home secondary actions and the player toolbar use labelled icon targets; utility actions have tighter padding and Title stream rows are denser. Windows desktop mouse/keyboard smoke checks now pass for Home/Title/Sources/Downloads and visible public-domain playback, tooltips, panel actions, seeking and fullscreen; the stretched source icon and Down-entry focus skip found during the check are fixed. Evidence: `build/desktop-ui-check/`, newest work-history entry. Home layout refinement (2026-11-15) adds 64 dp desktop / 108 dp TV rails, smaller Home titles/logos and cinematic artwork spacing; real-font normal/1.3x renders and focus regressions are in `build/home-refine/`. Remaining: physical TV viewing-distance legibility of the refined Home, remote/TalkBack selected-state announcements/focus restoration, plus Windows screen-reader acceptance. Keep the existing 48 dp targets; automated layout checks do not establish hardware acceptance.

- **Player acceptance:** mouse reveal, timeline tap/drag, fullscreen, tooltips and in-player autoplay/skip choices are implemented, with mouse/remote and current-video setting regressions. Windows mouse/keyboard, visible public-domain playback, seeking, tools/empty queue and fullscreen smoke checks passed on 2026-11-15 (`build/desktop-ui-check/`). The player has a compact Back action; mouse/remote activation, offline exit and route return have automated coverage. Desktop follow-up (2026-11-16) adds visible ±10-second buttons, click-to-play/pause, release of the toolbar hover hold after activation, a Player tools/Chapters X and click-outside subtitle dismissal; all 120 affected regressions pass, including disabled-seek click-through prevention and the full toolbar at 1.3x (`build/desktop-player-verified-final.log`). Remaining: provider-backed Next and non-empty queue handoffs, seeking while buffering and screen-reader accessibility on Windows; Android TV physical remote/TalkBack, including the Back action, and provider-backed Up Next. Normal/1.3x layout exports are evidence of layout only; an independent visual critic has not run. See `design/windows-tv-parity.md`.
- **Cinematic controls acceptance (2026-11-16):** speed reel, calibrated volume, tools index/detail, embedded Chapters and dedicated track/adjustment views are implemented. Remaining: real phone media_kit bars staying visible during adjustment, fullscreen/rotation; physical TV viewing-distance legibility, remote/TalkBack and Windows screen-reader acceptance; native desktop mouse smoke of the revised surfaces without disturbing existing playback. Automated input, focus restoration, outside-click consumption, rapid writes/failure and layout checks do not establish those device results. Keep native subtitle rendering/timing acceptance in items 2 and 3. Current audit/evidence: `design/cinematic-controls.md`, `build/cinematic-visual/`; older slider exports are superseded.
- **Windows downloads acceptance:** single files and season packs now use the existing persisted download records and the Dart libtorrent engine, including per-file progress, playback priority, pause/resume, storage and protected sibling deletion. Remaining: real downloads through app screens, restart/recheck with shared boundary pieces, Windows file-lock deletion, disk-full recovery and network interruption. Downloads require Flick to remain running; no Windows background service was added.
- **Browser acceptance:** Moviepire and previews are implemented for Windows with the user-approved WebView2 package. Native protocol/request interception, cookie queries and recreation have an isolated runtime smoke check; this is not provider playback proof. Remaining: real Moviepire movie/episode lookup, verification/Cancel/Back/expiry/retry, provider frames and keyboard/screen-reader accessibility; muted YouTube/direct previews with navigation/background cleanup. Android TV provider and preview hardware acceptance remains outstanding.
- **Windows cache cleanup:** streaming now uses stable per-hash app-storage directories so Download can pin a playing torrent without moving its files. An unpinned torrent left by a killed process can remain until that hash is played and released again. Add a cleanup policy that preserves every saved download and another Flick instance's active files; measure reclaimed storage. Never sweep completed downloads as streaming cache.
- **Network signal:** off Android "online" still means "has an address that isn't loopback or self-assigned", so a virtual adapter (Hyper-V, WSL) or a router with no internet reads as online; a native check in the runner would fix that.

### 25. Low priority: worktrees left over

- **Remaining:** committed feature branches are all integrated into `main` as of 2026-11-15. Preserve unfinished edits in `continue-watching`, `data-controls`, `cross-platform` and the interrupted `open-links` merge until reconciled with main; inspect them before removing any worktree. The original season UI edit is already included through `season-continue`. Backup's critic verdict remains FAIL (round 2), and its independent visual review is still owed.

### 26. Low priority: artwork memory, and the TV shell's tabs

- **Done 2026-11-14:** the phone shell builds a tab on its first visit. Measured first: at launch the unvisited tabs asked for one Kitsu catalog (Anime) and the download storage figures (Downloads); Live asked for nothing. The buffering panel's artwork and the Home hero logo load through `CachedImage`.
- **Remaining:** artwork is decoded at full size; a `ResizeImage` at the tile's size would cut memory on a 3 GB phone, but measure on one first. The TV shell still builds all six tabs at launch (each has a focus scope the rail enters).

### 20. Medium priority, optional: Trakt or Simkl sync

- **Gap:** No match. WuPlay: v0.3.0, v0.8.2. Free for the user through that service's own sign-in; Flick needs no account or backend.
- **Done when:** a user can connect and disconnect, watched state and progress sync both ways, and nothing is sent unless they connect.

### 21. Low priority

- Frame-rate matching on TV (v0.2.2) and dimmed subtitles on HDR (v0.5.0).
- Hide a title everywhere (v0.6.5) and play a random episode (v0.5.4).
- Cast and full Similar/Collections browsing (v0.4.0), beyond the bundled completion follow-ups in `design/completion.md`. Broader metadata still needs a source such as TMDB; `Meta` has no cast field.

### 28. High priority: faster starts

Ideas from a review of the stream and download code on 2026-11-13. "No match" means a search of `lib/` found nothing.

- **Look up streams earlier, the rest.** Watch Now already asks at the tap for a film and for a show's unfinished episode in history (`Addons.warmStreams`, 2026-11-13). Still waiting for the title's details: a show with no history, and the Title page, where an episode's streams are asked for only when its row is opened. **Done when:** opening a show's Title page asks for the episode Watch Now would play (`videoToWatch`), and a test shows opening that episode within 2 minutes makes no new stream request.
- **Other UI polish:** preloading the next Home hero's artwork (`FeaturedTitles` has no `precacheImage`), WatchHub loading rows and "No services listed", a fade between phone tabs and re-tap closing Discover's search remain unimplemented. First-visit tabs and the remaining direct image loads are already fixed; tile-size decoding remains in item 26.
- **Warm the next episode's torrent earlier.** `_prefetch` in `lib/screens/player.dart` runs only when the Up Next card shows, 30 s before the end. **Done when:** the next episode's torrent has metadata and its first pieces from about 80% of the current one, at low priority, and is released if the viewer leaves.
- **Source health.** Every lookup waits for every source, up to the 15 s timeout. **Done when:** a source that failed or answered slowly over the last few days is ranked lower and not waited for, and its row in Sources says so.

### 29. High priority: downloads with less tapping

- **Season download acceptance:** implemented on `season-download`, continued on `season-continue`. The confirming sheet queues the selected season, skips held episodes and saves a Smallest/Balanced/Best quality cap. A pack uses one torrent with per-file rows. Remaining: final visual review after the second critic FAIL, and physical phone/TV checks for real packs, shared boundary pieces, deleting during a recheck, restart before metadata, storage-full recovery, offline recovery, TalkBack and remote focus. Deletion still rehashes the whole pack; measure its delay and playback impact before optimizing. Opening Downloads closes Title; reopening it offers only episodes still eligible. Automated tests and build results are recorded in `design/status-history.md`.
- **Smart downloads.** No match. **Done when:** with the show's switch on, finishing a downloaded episode deletes it and fetches the next one on an allowed network, and turning the switch off stops both.
- **Watch while it downloads, from the same torrent.** Playback pauses unrelated downloads; `add` in `Torrents.kt` already reuses a live entry with the same info-hash. Check first whether a `downloadOnly` entry can be streamed. **Done when:** playing an episode that is downloading opens no second torrent and the download continues.

### 30. Medium priority: data, storage and notices

- **Data saver:** one switch for a 480p or 720p ceiling on mobile data, one torrent at a time instead of a race of three, no trailer previews and no upload.
- **Keep a watched torrent's data for a day** (capped at about 2 GB, with a row in Settings to clear it) instead of removing it 60 s after leaving (`release` in `Torrents.kt`), so a film paused in the morning resumes from disk.
- **Download notifications:** finished and failed, with Play and Retry, and one summary line for a batch. `POST_NOTIFICATIONS` is declared; the service notification only offers Resume.
- **Download schedule:** only between chosen hours, and only while charging.
- **Storage helper:** "Watched, 6.2 GB: Delete" in Downloads, and delete watched downloads after a chosen number of days.
- **Done when:** each is removed from this list as it ships, with phone and TV coverage.

### 31. Medium priority: new features

- **New episode alerts:** a daily background check of saved series against Cinemeta, a notification and a "New" mark on the poster. Pairs with item 19's Upcoming schedule. Needs a native periodic job; check WorkManager is already on the classpath before treating it as no new package.
- **Recent searches:** retain a bounded local list and offer it when opening search. Cross-source search and debounced results as you type are implemented; default all-title search and explicit Movies/Series filters are covered by phone/TV regressions (`test/discover_test.dart`, `test/tv_discover_test.dart`).
- **Because you watched** rows on Discover, built on the device from likes, favourites and history genres.
- **Send to TV / phone companion — remaining acceptance:** Redmi → Windows automatic discovery, matched-code pairing, secure pairing across both app restarts, public-domain provider startup at the requested 4:12, pause/resume, exact ±10-second seeks, volume, Stop and disconnect/background/reconnect passed on 2026-11-18; evidence: `build/remote-device-check/`, `design/phone-companion.md`. Remaining: physical title-page/episode cast button and saved-position/next-episode choice, the separate subtitle selector and pinned Stop against the real long caption list (implemented with 80-choice/larger-text regressions and renders, 2026-11-18; installation deferred at the user's request), physical Android TV and Ethernet discovery, permission denial/Windows Firewall/isolated Wi-Fi, phone-player handoff accuracy, episode Next, subtitle application, network-loss recovery, TalkBack/physical remote focus and native phone bars/fullscreen. Receiver startup now overlaps metadata and provider lookup through the existing cache. Baseline native measurements reached advancing video in 8.8 seconds (engine probe) and 12.5 seconds after the request (full player); the earlier roughly minute-long startup was not reproduced. Measure repeat installed starts after the update before claiming the network/provider delay is resolved. Receiving uses the receiver's sources and progress.
- **Safe mode:** hide adult catalogs and titles above a chosen certificate behind a switch. A PIN to turn it off would conflict with the no-accounts decision, so that is the user's call.
- **Audio-only playback** with the screen off and a media notification. Check what media_kit exposes first.

### Reviewed and excluded

- **Debrid services and scraper addons:** the user chose free options only. Free HTTP scrapers also break often: WebStreamr is deprecated, and the Stremify and Nuvio URLs tried on 2026-11-04 returned HTML rather than manifests.
- **Multi-device sync, web configurator, community sharing, CDN preview thumbnails:** these need a backend Flick doesn't have.
- **Profiles and PINs:** conflict with the no-accounts decision.

## Device verification only — features already implemented

Do not rebuild these features when asked for the next implementation item. Automated validation results and their scope are recorded in `CLAUDE.md`. That evidence is not physical-device acceptance. Reuse existing tests and acceptance scenarios. Record device/app versions and results, and retain only failing or unverified scenarios below.

For every relevant scenario, check phone/TV accessibility: TalkBack, larger text, physical remote navigation, visible focus/reveal and focus restoration. Ask before controlling the user's physical phone or using paid mobile data, as required by `CLAUDE.md`.

### 1. Continue Watching and explicit resume actions: device acceptance

- **Viewing history layout acceptance (2026-11-18):** compact header, bounded poster rows, wrapping episode details and progress are implemented with history/Settings/TV navigation regressions and normal/1.3x real-font renders. Remaining: physical phone/TV/Windows screen-reader announcements, 48-pixel remove controls, TV viewing-distance legibility, scroll/reveal and focus after removal, clear/cancel and save-failure Retry. Evidence: `design/history-layout.md`, `build/history-layout/`, `build/history-layout-regressions.log`. Do not rebuild the layout.

- **Already implemented:** Landscape artwork cards with saved thumbnails/backdrops, progress and remaining time; per-video server/file locators and direct millisecond resume across addons, Miruro and offline downloads. Fresh links are resolved from the original provider; missing or ambiguous servers offer Retry or explicit server selection without silent substitution. Resume preserves a checkpoint inside an intro. Legacy entries retain source selection. Resume/Start Over, provider-scoped custom IDs, source changes and exact parent-title lookup remain supported.
- **Watch Again (2026-11-18):** Home now retains completed titles in a poster row, grouped by movie/show, with offline title metadata and existing title/episode navigation. Verify completion → Home → replay after restart, including Miruro, physical remote/TalkBack and screen readers. Older watched marks contain only IDs and appear after another completion; metadata backfill for those marks remains a useful follow-up, with failed/removed sources leaving the marks intact.
- **Completion and replay (2026-11-18):** Rewatch, the two-choice series Restart sheet, scoped restart cursors retaining watched marks, completion suggestions and verified bundled franchise follow-ups are implemented. Remaining: real-provider movie/final-episode EOF, existing queue/Up Next priority, local download replay and episode choice offline, restart/Continue Watching after process restart, native seek-to-zero, phone fullscreen, physical TV remote/TalkBack and Windows screen-reader acceptance. Include a custom parent title with canonical episode IDs, failed startup without cursor mutation, future-episode wording and unavailable suggestion metadata. Automated evidence and coverage limits: `design/completion.md`; renders: `build/completion-visual/`. This is device acceptance, not missing implementation.
- **Remaining:** Real-provider resolution and native seek accuracy after restart on phone/TV/Windows; Start Over, seeking to zero, completion, failed opens/Retry, prolonged buffering, explicit server changes and restored/missing downloads. Include colliding custom IDs, disabled/removed providers, expired links, live exclusion, TalkBack/screen readers and physical remote focus/restoration. Automated fake-player and layout checks do not establish hardware acceptance.
- **Evidence:** `lib/history.dart`, `lib/resume_source.dart`, `lib/screens/continue_watching.dart`, `test/resume_source_test.dart`, `test/continue_watching_test.dart`, `test/player_screen_test.dart` and existing custom/history/resume/offline tests. Layout exports: `build/continue-watching-visual/`.

### 2. Saved audio/subtitle preferences: device acceptance

- **Settings pickers:** on phone/TV check the current searchable bounded audio/subtitle language selector, inline quality choices, subtitle size/background and Autoplay next with TalkBack and remote focus. Verify 1.3× text, failed-save recovery and changed defaults on the next video after restart. Automated save rollback and selected-focus tests pass; native acceptance remains outstanding.
- **Already implemented:** Persisted normalized audio/subtitle language, explicit Off, fresh-track language matching, exact current-video choices on Retry and embedded offline tracks.
- **Remaining:** Native track application after restart, episode change, Retry and offline playback; missing preferred language, failed external subtitle loading and explicit choices overriding defaults. Tracks without language metadata are remembered only within the current video.
- **Evidence:** `Settings` in `lib/state.dart`, the shared player, `test/player_tracks_test.dart` and `design/player-preferences.md`.
- **Original audio and Stereo audio (2026-11-08):** on a phone and a TV, Original picks a dubbed release's original track (a release whose default flag is set on the original), and a manual pick then replaces it. Stereo audio restores sound on a TV box that plays surround video silently, from the next video, through Up Next and Retry.
- **Subtitle options (2026-11-08):** on a phone and a TV, with Only when the audio is foreign on, an English film shows no captions and a Japanese one shows English; a film with a forced track (signs, other-language lines) shows it with captions otherwise off; Remove sound descriptions clears [door slams] and NAME: from an addon caption on Android's libmpv (checked only on the Windows build). A manual pick still wins.

### 3. Subtitle timing/readability: device acceptance

- **Already implemented:** zero-centered Earlier/Later/reset rail, saved text size and slash-marked background/outline choices, preview and inline Retry. Timing is session/subtitle-specific, retained for recognized tracks on playback Retry and reset for new videos/live sources.
- **Remaining:** Native positive/negative delay/reset, switches/Off, Retry and offline playback; appearance after restart; phone fullscreen-to-panel transition; preview versus actual rendering; adjustment/save failures. Check SRT/ASS/image tracks against the existing documented limitation: plain-text rendering flattens ASS styling and does not support image subtitles.
- **Evidence:** `lib/subtitles.dart`, `lib/screens/subtitle_adjustments.dart`, `design/subtitle-adjustments.md` and `test/subtitle_adjustments_test.dart`.

### 4. Playback, queues and transitions: device acceptance

- **Live multiview acceptance:** Check two simultaneous phone streams, four tablet streams and six TV streams with visible decoded video and only the activated tile audible. Verify add/remove, failed-server Retry/manual switching/return to live, Back during resolution, rotation without source reopen, capacity reduction retaining selected audio, background/resume preserving manual pauses, and repeated sessions without leaked decoders/proxies or download-priority ownership. Server selection now covers only its owning tile; verify the other videos stay visible/interactive, Close/Back restore server-button focus, and removing an open panel's tile leaves no stale Back handler. Record peak memory, buffering, bandwidth and device/app versions; screen size alone does not establish hardware capacity. Check TalkBack, 1.3× text, physical remote navigation, hover/focus/first-touch control reveal and focus after server selection/removal. Confirm focus alone never changes listening audio; automated reveal/audio-isolation tests pass. Automated fake-player and native session tests are documented in `design/live-multiview.md`; physical acceptance remains outstanding.

- **Moviepire acceptance:** Captured movie and episode streams decoded in Flick's native player on the authorized Redmi over Wi-Fi, with substantial buffering. Complete the corrected `/generate.php` token flow through the actual in-app movie/episode action before release; earlier unsigned candidates returned HTTP 401. The final test APK installed, then the phone disconnected before the corrected flow and original-APK restoration could be checked. After reconnection, restore `build/moviepire/phone-original.apk` without clearing data; mobile data and automatic rotation were both off at the last check. Remaining checks: forced verification/Cancel, real URL expiry and fresh Retry at the retained position, disabled-source/Back races, TV remote/TalkBack/larger text and intermittent-network recovery. Automated mapping/cancellation/explicit-action tests do not establish these device results. Evidence: `lib/moviepire.dart`, native `MoviepireBrowser.kt`, `test/moviepire_test.dart`, `test/moviepire_ui_test.dart`, `design/moviepire.md` and `swagger.md`.

- **Already implemented:** Live playback/cached seeking/recovery, automatic first-available server startup, portrait phone Live pages with embedded Queue/Server below the video, landscape fullscreen, accessible Live reconnect action, movie queues, the mobile movie queue sheet, translucent fullscreen/TV Live sidebar, live game/server switching and Up Next. Remaining native download checks belong to item 6.
- **Remaining:** Actual live picture/audio, cache-boundary seeks/no seekable range, Wi-Fi interruption/recovery and dead sources. Verify Live returns to the current broadcast after pause/rewind and without cached ranges, including failed reconnect/Retry and a pending ±10s seek. Verify streaming while downloading and Up Next handoff. Check queued movie completion/manual next through direct, torrent, fullscreen and offline routes; real-source failure/Retry and restart persistence. Check live switches/cancellation/repeated switching without leaked proxies. Verify movie-sheet dragging/dismissal and TalkBack resize actions. Check portrait Queue/Server below video, keyboard and details/recovery scrolling, plus fullscreen/TV sidebar translucency/readability, pinned tabs/Close, rotation, TalkBack and focus restoration.
- **Additional Live acceptance:** On phone/TV, select a game and verify the first available server starts once, unavailable entries are skipped, failed startup offers Retry/manual servers, and Back during loading does not open a late player or stop a newer session. On phone, verify actual picture/audio in the portrait video, readable controls/details/recovery, landscape fullscreen → portrait without restarting, server/game detail updates, PiP and restored app rotation after leaving. Check TalkBack and 1.3× text. These native/device scenarios remain unverified.
- **Sport-loader acceptance:** Sport-specific loading is implemented for event/server lookup, stream opening/retry, Queue/Server switching, buffering and pull feedback. On physical phone/TV verify all sport scenes (especially the F1 car), smooth motion, reduced-motion still frames, no animation after backgrounding, destination-sport feedback during switches, TalkBack announcements and preserved remote focus. Check portrait/fullscreen/PiP and network recovery; widget renders do not establish native-video acceptance. Evidence: `lib/kit/live_loading.dart`, `test/live_loading_test.dart` and `design/live-loading.md`.
- **Evidence:** `CLAUDE.md` device scenarios, `design/live.md`, `design/playback-queue.md`, `test/live_test.dart`, `test/live_player_test.dart` and queue/player regression tests. Emulator audio and widget previews do not establish decoded-video acceptance.

- **Custom queue identity acceptance:** Content ownership now scopes queue deduplication, source-row feedback and startup removal. On phone/TV verify colliding custom IDs from different catalogs using one stream addon, the same owned title through different stream addons, restart and offline startup. Legacy unscoped records retain their source-based identity without inferred ownership. Automated coverage: `test/queue_test.dart` and `test/movie_queue_test.dart`.

- **Movie performance acceptance:** Compare the same direct movie and torrent before/after this change, with zero, one and several background downloads (three repetitions each). Record first-frame time, total stall seconds, cached/uncached seek recovery, Wi-Fi off/on recovery, download throughput and peak memory. Verify temporary 8-second seek buffering, transient EOF recovery versus a confirmed early-end Retry at the retained position, normal completion/Up Next, PiP and source-change cancellation. No phone or emulator was connected for this work; speed and stability gains remain unmeasured.

### 5. Saved external subtitles offline: device acceptance

- **Already implemented:** Save/replace/remove the selected external caption from completed-download playback, retained stream candidates, local reopening after restart, safe sidecar cleanup/deletion across HTTP and both torrent paths, and isolated bounded caption requests.
- **Remaining:** Download → open online → select an external subtitle → Save subtitle offline → restart in airplane mode. Verify native rendering, global Off, language choices and Retry without a subtitle-server connection. Check replace/remove/video deletion across all three backends, missing files, native storage failure/Retry and interrupted saves. Renderer limitations are the same as item 3.
- **Evidence:** `lib/offline_subtitles.dart`, `lib/screens/offline_subtitles.dart`, `design/offline-subtitles.md`, `test/offline_subtitles_test.dart` and `test/offline_resume_test.dart`.

### 6. Download network/storage controls: device acceptance

- **Already implemented:** Persisted Wi-Fi-only/unmetered policy for HTTP/native torrents and restored tasks, visible network waits, capacity/usage display, known-size capacity checks, delete/cleanup and failed-download Retry.
- **Remaining:** Metered/unmetered switching and policy changes mid-transfer, TV Ethernet, background/restart transfers, manually paused tasks staying paused, unknown Content-Length, insufficient capacity and disk filling during transfer. Verify cleanup/Retry without lost records and recovery after long native waits reach Android foreground-service limits. Explicit playback uses its own connection; this policy governs downloads.
- **Evidence:** `lib/downloads.dart`, `lib/screens/download_controls.dart`, native `Torrents.kt`/`DownloadService.kt`, `test/downloads_test.dart` and `test/download_controls_test.dart`.

- **Playback-priority acceptance:** While online playback/startup owns priority, resumable HTTP and unrelated native downloads wait; the active torrent remains usable. Verify “Waiting for playback” versus network/manual pause, two HTTP transfers overall/one per host outside playback, notification Resume, new downloads, Back/Retry/overlapping routes, completed offline playback and PiP. Confirm manual pauses survive restart, automatically paused HTTP tasks resume after restart, deletion never revives a task, and existing Wi-Fi/storage rules remain effective. Nonresumable HTTP transfers intentionally continue. Native lifecycle and real-server range/ETag behavior still need device acceptance.

### 7. TV Downloads, Sources and torrent startup: device acceptance

Sources controls are also embedded in Settings, below a shared row for Autoplay previews and Viewing history. Include that entry point in the remaining add/remove/Undo/update/error, larger-text, remote reveal and TalkBack device checks; it reuses the same implementation as the standalone page.

- **Addon error-message acceptance:** Timeouts now remain distinct from transport failures in the shared client. Source setup, Browse (including pagination/partial searches), title metadata and per-source stream lookup show actionable messages without claiming the device is offline from one failed request. On phone/TV verify real slow/unreachable/failed sources, readable wrapping/announcements and retained link/query/results/remote Retry focus. Automated evidence: `test/addons_test.dart`, `test/sources_test.dart`, Browse/title phone/TV tests and `test/widgets_test.dart`. No connectivity monitor or request retry policy was added.

- **Already implemented:** TV safe-area spacing, house headings, larger rows/artwork and TV typography across HTTP/kept/legacy downloads, Sources and torrent startup. Existing Material actions retain their activation behavior with kit focus rings; traversal reveals download/file rows. Sources Remove/Undo preserves focus. Automatic torrent startup uses the episode/title label; manual file choices retain paths to distinguish files. Widget checks cover remote activation, scrolling, menu Back/focus restoration and 1.3× text.
- **Remaining:** Physical Android TV remote and TalkBack checks for mixed download backends and their state changes, deletion/confirmation/cancellation, storage Retry, Sources add/remove/Undo/update/error actions, magnet entry, torrent errors/Retry/Back and returning from playback. Check visible rings/reveal, larger text, reduced motion, keyboard dismissal and shell/route Back behavior on the device.
- **Evidence:** `lib/kit/tv_surface.dart`, the four utility screens, `test/tv_utilities_test.dart`, `test/sources_test.dart`, `test/download_controls_test.dart` and existing shell/offline regressions. No physical device was controlled.

### 8. Migrated player/download controls: device acceptance

- **Already implemented:** Clean analyzer/design gates, explicit token-file configuration, house speed/volume sheets, persistent inline player feedback and a shared download track with an unknown-size skeleton. No gate suppressions or new dependencies. Widget checks cover touch/remote selection, large text, reduced motion, semantics, focus rings and restoration.
- **Remaining:** Physical phone/TV TalkBack and remote checks for speed/volume sheets, Back and focus restoration, including fullscreen playback. Force speed/PiP failures and check feedback visibility, announcement and dismissal; verify known/unknown-size HTTP download progress. Native player mounting/fullscreen behavior is outside widget-test coverage.
- **Evidence:** `design/gates.json`, `lib/screens/player_feedback.dart`, `lib/kit/progress.dart`, `test/validation_controls_test.dart`, existing speed/volume/TV player tests and the gate results in `CLAUDE.md`.

### 10. Discover home and inline previews: device acceptance

- **Implemented:** Phone/TV reference redesign with Flick header, category pills, movie/series artwork heroes, labelled Watch Now/My List actions, swipe/indicators, unnumbered catalog rows, separate My List/Favourites, provider-aware saved actions and existing Browse/search routes. Isolated Android trailer previews parse Cinemeta trailer references and use the official YouTube embed or direct HTTP(S) video, with muted startup and artwork/external-link fallback.
- **Remaining:** Physical phone/TV video and muted autoplay, player controls/branding and TV remote access, blocked/restricted trailers and unavailable WebView fallback. Verify offscreen/tab/route/background teardown, return/resume and repeated carousel changes without background audio or leaked views. Check the branded header and Queue icon beside Search, Settings tab (preview preference and history, including Back/focus restoration), category filters and Anime/Live tab return, artwork swipe/slide indicators, labelled hero actions, My List saved-state feedback, lightweight See all links, horizontal remote traversal, focus restoration, TalkBack and larger text. Verify movie and series heroes, metadata-logo failure fallback and unobstructed preview controls. Check My List persistence. No device was connected during implementation; native builds and fake-player tests do not establish this acceptance.
- **Additional compact-control acceptance:** Check the smaller Discover category pills and Live in-player sport/Add to queue pills on phone/TV with TalkBack, remote focus and larger text; verify denser game cards remain readable. Confirm previews start off with no saved preference, explicit On/Off survives restart, and Pause/Resume still controls carousel rotation.
- **Evidence:** `design/home.md`, `lib/screens/home.dart`, `lib/screens/live_queue.dart`, `lib/state.dart`, `lib/trailers.dart`, native `TrailerView.kt` and home/trailer/saved tests.

- **Custom likes acceptance:** Likes now use catalog ownership/type for custom titles and shared canonical IDs. Legacy raw likes remain unscoped; a successful change writes the versioned collection without deleting the legacy data. Like/unlike saves commit only after success, retain the previous state on failure and use the existing inline error/Retry action. On phone/TV check colliding custom titles, migration/restart and TalkBack/remote state announcements; storage failure feedback has widget coverage. Evidence: `test/saved_test.dart`, `test/like_save_failure_test.dart` and `lib/saved.dart`.

### 11. Light Cut startup: device acceptance

- **Implemented:** 1.8-second Flutter logo/light reveal, original bundled sound, consumed touch/remote/accessibility skip, preserved home state/focus, reduced-motion bypass and lifecycle stop/no replay. Native audio is best effort: unloaded or stale requests, silent/vibrate/DND, other active audio and background playback are suppressed.
- **Remaining:** Check cold-launch native-to-Flutter logo alignment and smoothness on phone/TV; cue timing and volume on speakers/headphones; mute/silent/vibrate/DND/other audio; delayed loading; repeated cold starts; background/return and mid-intro reduced motion. Verify TalkBack exposes only Skip intro until reveal, remote skipping does not activate home, and initial home focus remains visible. Record actual app/device versions. No physical device was controlled.
- **Evidence:** `SplashHandoff` in `lib/widgets.dart`, native `IntroSound.kt`, `test/splash_test.dart`, `IntroSoundTest.kt` and generated placeholder-home frames in `build/intro/`.

### 12. Pull-to-refresh: device acceptance

- **Implemented:** Shared phone pull-to-refresh with a contrasting refresh-icon badge above skeleton/sport feedback and a screen-reader Refresh action on Discover, Browse/search/favourites, Anime catalogs/search/episodes/sources, Live events/channels, Downloads, Sources, history, the movie queue, saved-video source lookup and torrent startup/file selection. Remote-only TV layouts and player gestures retain their existing behavior. Local registries redraw their current in-memory state without reloading persisted data over pending edits.
- **Remaining:** Physical phone checks for badge visibility over artwork/lists during pulling and refresh, short/empty/error lists, refresh after network recovery, selected search/sport/genre preservation and pulling after scrolling back to the top. Verify TalkBack's Refresh action, announcements, larger text and reduced motion; check native download/storage refresh and confirm Live channel refresh does not start playback. No physical device was controlled during implementation.
- **Evidence:** `lib/kit/refresh.dart`, screen refresh handlers, `test/refresh_test.dart` and Discover/Live/home/title regressions.

### 13. Automatic streaming and skipping: device acceptance

- **Implemented:** Watch Now to loading with no list, stream ranking and racing, automatic switching, one-time IP notice and IntroDB skipping (`design/autostream.md`). Emulator evidence is in `CLAUDE.md`.
- **Phone check 2026-11-05:** results and fixes are in `CLAUDE.md` ("Automatic streaming: phone check and fixes"). Cold first frame 23.9-36.9 s against the recorded 29 s (two runs). Offline, the error card, and Wi-Fi to LTE handoff pass.
- **Remaining on a phone:** the switch toast on screen. A healthy stream never switching during a normal start or seek; tune `openLimit`/`seekLimit` if it does (a commercial 1080p torrent hit the 60 s open limit once; whether it was healthy is unknown). Up Next after a switch. Undo on the toast, real IntroDB timestamps, outro to Up Next with Autoplay on and off, and how long a torrent seek past a later intro takes. The Skip setting off makes no lookups. Whether `http_persistent=0` costs anything on FCTV and Miruro HLS. The restyled Miruro verification page. TalkBack announcements, 1.3× text, fullscreen.
- **Remaining on TV:** Watch Now, notice focus, Up to undo, toast placement, no focus theft.
- **Watch:** the foreign-language heuristic is flag-based, so note any wrong-language picks. Check that one bad session doesn't keep quality low for long (`Settings.savedSpeed` blends 50/50). Note the emulator crashes recorded in `CLAUDE.md` if anything similar appears on hardware.
- **Evidence:** `lib/stream_pick.dart`, `lib/stream_start.dart`, `lib/skip.dart`, `test/stream_start_test.dart`, `test/skip_test.dart`, `test/watch_now_test.dart`, `test/player_toast_test.dart`.

### 27. Foundations: device acceptance

- **Implemented (branch `foundations`, 2026-11-13):** the app opens when the downloader fails to start, with Retry on Downloads; addon answers are reused for ten minutes (streams two) and Home's rows are kept on disk; posters are kept on disk up to 200 MB; phone Back on another tab returns to Discover.
- **Remaining on a phone:** a cold start with Wi-Fi and data off shows Home's rows and posters; the loading title's artwork and the Home logo show offline too; each tab opens on its first visit and keeps its place after; pull-to-refresh brings new rows; Back from each tab; storage used by the image folder after a long browse. Nothing here has run on a device, and cold-start time has not been measured before or after.
- **Evidence:** `test/startup_test.dart`, `test/cached_image_test.dart`, the recent-answer tests in `test/addons_test.dart`.

### 32. Remembered release and early stream lookup: device acceptance

- **Early lookup, remaining on a phone:** time from the Watch Now tap to first frame for a film on a slow source, three runs each way. The saving is at most the time the title's details take, and has not been measured.

- **Implemented (branch `stream-memory`, 2026-11-13):** a release that stays the player's stream for two minutes is saved for its film or show (`lib/stream_memory.dart`, kept in `Settings`, 200 titles). The title's next start tries it alone before any race: the same torrent first (a season pack), otherwise the same release group from the same source. One that fails is forgotten and the normal race follows. It is not promoted above today's quality limit.
- **Remaining on a phone and a TV:** time from Watch Now to first frame for episode 2 of a show, three runs with and without a saved release; Continue Watching resuming the same film; a remembered release with no peers left costing no more than the 20 s window; Wi-Fi to mobile data not promoting a 1080p release. The time saved has not been measured.
- **Evidence:** the "release that worked" group in `test/stream_start_test.dart`; three of its tests fail with the starter change removed.
### UI polish: device acceptance (item 28)

- **Implemented (branch `ui-polish`, 2026-11-14):** startup loaders run side by side, a movie's streams are asked for while its meta loads, posters time out after 15 s and show the skeleton colour while loading, Home's loading rows are poster-shaped, and a second tap on the current phone tab scrolls it to the top.
- **Remaining on a phone:** cold-start time before and after (debug builds print each loader's time), time from opening a movie to its first stream row, the loading rows and posters on a slow connection, re-tap on each tab. Codex has not reviewed the loading row's geometry.
- **Evidence:** `test/cached_image_test.dart`, `test/title_test.dart`, `test/home_test.dart`, `test/startup_test.dart`.

### 14. Settings dial: device acceptance

- **Implemented:** four stops turned by a rim above the nav bar, linked 1:1 to a row of panels; flat tabs on TV, with TalkBack, in landscape, under 360 dp and above 1.6× text.
- **Remaining on a phone:** drag and snap feel on the wheel and on the panels, one-handed reach, whether people find the swipe (a first-use hint was cut; add it if they don't), how faint the rim looks (critic 16), the keyboard on Add a source, the subtitle sample against real captions, TalkBack tabs and adjustable text size, Switch Access on the dial's labels.
- **Remaining on TV:** the D-pad map, Up to the selected tab on all four stops, the stepper, Back, focus ring clearance, the panel fade.
- **From the critic fixes (2026-11-08):** on a phone, rows passing behind the rim and a tap above the curve reaching them, the add form opening and the dial sinking with the real keyboard, the On/Off cross-fade, the choice sheet opening on the current language, the App stop's real installed version, skeleton and a failed check. TalkBack on the choice sheet's selected option.
- **Maximum quality (App stop):** on a phone and a TV, set 720p, then Watch Now on a title with 1080p and 720p releases picks 720p, and the next episode and an automatic switch stay at or under it. On metered, 1080p still gives 720p. A tapped 1080p release still plays it. TalkBack reads the row and its value.
- **Evidence:** `lib/kit/dial.dart`, `lib/screens/settings.dart`, `test/settings_dial_test.dart`, `test/settings_failure_test.dart`, renders from `test/settings_export_test.dart`.

### 23. Backup and restore: device acceptance

- **Implemented:** Settings > App backs up My List, Favourites, likes, unfinished history, the movie queue, settings and (only if chosen each time) added sources to a file through the system picker, and restores with a preview sheet and Undo. Typed key table; a test fails on unclassified preference keys. Spec: `design/backup.md`.
- **Remaining:** the real picker on phone (local storage, Downloads, Drive), cancelling it, a backup surviving uninstall and reinstall, restoring on a second device, Leave out versus Include with a real configured source, a cloud provider failing offline, and a 16 MiB+ file. On TV: whether the picker exists at all (`noHandler` message if not), remote focus on Restore and Leave out, Back. TalkBack, 1.3x text and reduced motion on both. Kotlin compile/unit test: see `CLAUDE.md`.
- **Evidence:** `lib/backup.dart`, `lib/screens/backup.dart`, `lib/screens/backup_sheet.dart`, native `BackupFiles.kt`, `test/backup_test.dart`, `test/backup_failure_test.dart`, `test/backup_ui_test.dart`, renders from `test/backup_export_test.dart` in `build/backup/`.

## Scope notes

Live multiview, movie playback queues and the live Queue/Server sidebar, favourites/watchlist, movie/series filtering, basic subtitle/audio selection, Up Next/autoplay, buffering feedback/source-switch guidance, download pause/resume/retry and picture-in-picture already exist and are intentionally absent as new-feature suggestions. The items above describe specific remaining gaps. Do not reintroduce removed accounts or Jellyfin based on obsolete handoff entries.
