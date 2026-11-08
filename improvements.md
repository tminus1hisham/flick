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

Ideas from a review of [WuPlay](https://github.com/wuplayapp/wuplay-releases) (closed source; README, full changelog to v0.9.5 and issue list read on 2026-11-04). "No match" means a code search of `lib/` and the Android sources found nothing. Version numbers are WuPlay's. Automatic stream choice, fallback and IntroDB skipping from the same review are implemented (`design/autostream.md`).

### 16. High priority: Android TV Watch Next row and deep links

- **Gap:** No match for a Watch Next integration; the manifest shows only a launcher intent filter (`android/app/src/main/AndroidManifest.xml:34`). WuPlay: v0.8.1, v0.8.3; preview channel still requested in its issue #97.
- **Benefit:** Continue Watching appears on the TV home screen, one press from playback.
- **Done when:** unfinished videos appear in the Android TV Watch Next row, selecting one resumes it, and finished or removed videos leave the row.

### 22. High priority: Settings dial, open critic findings

- **Open, with fixes in `design/critic/settings.md`:** rows passing behind the rim's curve, where lists now end on a straight cut (8). The language sheet: house rows, a slash for selection, a selected flag for TalkBack, the current language revealed (7). The App stop's loading skeleton and failure style (6). Animating the On/Off words, the add form and the dial hiding for the keyboard (4, 5). Instant Auto-skip under reduced motion (3). One right edge (13). The 12 dp Auto-skip indent (14). The version line, only if the update plugin exposes it (15). The export test's tail render (17).
- **Then:** a second critic round. Round 1's FAIL stands until one passes.

### 17. High priority: smarter subtitles

- **Gap:** No match for subtitles only on foreign audio, forced tracks on by default or cleaning SDH labels. WuPlay: v0.4.2, v0.5.1, v0.8.2.
- **Benefit:** The right captions appear without opening a panel, without speaker labels or sound descriptions.
- **Done when:** the three behaviours work from Settings on phone and TV, an explicit choice still wins, and the existing track tests stay green.

### 18. High priority: audio preference and output

- **Gap:** No "original language" audio preference or stereo output option. WuPlay: v0.6.2, v0.9.5. Boxes without surround support can play video with no sound; mpv's `audio-channels` isn't set anywhere in `lib/`.
- **Benefit:** Anime and foreign films open in their original audio, and low-end TV boxes have a fix for silent video.
- **Done when:** both settings persist and apply on the next video, with Up Next and Retry keeping them.

### 19. Medium priority: playback and catalog controls

- **Show, hide and reorder catalogs; rename addons; catalog cache** (v0.5.0, v0.6.4). Catalog rows currently always refetch.
- **Are You Still Watching** (v0.6.5), **"Ends at" time** (v0.3.1) and a **player status line** with resolution and bitrate (v0.9.4).
- **Upcoming schedule** (v0.5.2), using the `calendar-videos` catalog already in Cinemeta's bundled manifest (`lib/addons.dart`).
- **Done when:** each is removed from this list as it ships, with phone and TV coverage.

### 20. Medium priority, optional: Trakt or Simkl sync

- **Gap:** No match. WuPlay: v0.3.0, v0.8.2. Free for the user through that service's own sign-in; Flick needs no account or backend.
- **Done when:** a user can connect and disconnect, watched state and progress sync both ways, and nothing is sent unless they connect.

### 21. Low priority

- Frame-rate matching on TV (v0.2.2) and dimmed subtitles on HDR (v0.5.0).
- Hide a title everywhere (v0.6.5) and play a random episode (v0.5.4).
- Cast, Similar and Collections (v0.4.0). These need a TMDB key, and `Meta` has no cast field.

### Reviewed and excluded

- **Debrid services and scraper addons:** the user chose free options only. Free HTTP scrapers also break often: WebStreamr is deprecated, and the Stremify and Nuvio URLs tried on 2026-11-04 returned HTML rather than manifests.
- **Multi-device sync, web configurator, community sharing, CDN preview thumbnails:** these need a backend Flick doesn't have.
- **Profiles and PINs:** conflict with the no-accounts decision.

## Device verification only — features already implemented

Do not rebuild these features when asked for the next implementation item. Automated validation results and their scope are recorded in `CLAUDE.md`. That evidence is not physical-device acceptance. Reuse existing tests and acceptance scenarios. Record device/app versions and results, and retain only failing or unverified scenarios below.

For every relevant scenario, check phone/TV accessibility: TalkBack, larger text, physical remote navigation, visible focus/reveal and focus restoration. Ask before controlling the user's physical phone or using paid mobile data, as required by `CLAUDE.md`.

### 1. Continue Watching and explicit resume actions: device acceptance

- **Already implemented:** Continue Watching, Resume/Start Over and provider-scoped custom IDs across addon, Miruro and offline playback, including source changes and exact parent-title lookup.
- **Remaining:** Real-provider resolution; restart/resume, Start Over, seeking to zero, completion, failed opens/Retry and restored downloads on native phone/TV. Include colliding custom IDs, disabled/removed providers and live exclusion.
- **Evidence:** `lib/history.dart`, `lib/screens/continue_watching.dart`, `lib/screens/resume.dart`, `test/custom_resume_test.dart` and the existing history/resume/offline tests.

### 2. Saved audio/subtitle preferences: device acceptance

- **Settings pickers:** Settings now edits audio/subtitle language (with reset to default), subtitle size/background and Autoplay next. On phone/TV check the sheets with TalkBack, remote focus, 1.3× text, save failure, and that a changed default applies on the next video after restart.
- **Already implemented:** Persisted normalized audio/subtitle language, explicit Off, fresh-track language matching, exact current-video choices on Retry and embedded offline tracks.
- **Remaining:** Native track application after restart, episode change, Retry and offline playback; missing preferred language, failed external subtitle loading and explicit choices overriding defaults. Tracks without language metadata are remembered only within the current video.
- **Evidence:** `Settings` in `lib/state.dart`, the shared player, `test/player_tracks_test.dart` and `design/player-preferences.md`.

### 3. Subtitle timing/readability: device acceptance

- **Already implemented:** Earlier/Later/reset, saved text size and background/outline, preview and inline Retry. Timing is session/subtitle-specific, retained for recognized tracks on playback Retry and reset for new videos/live sources.
- **Remaining:** Native positive/negative delay/reset, switches/Off, Retry and offline playback; appearance after restart; phone fullscreen-to-panel transition; preview versus actual rendering; adjustment/save failures. Check SRT/ASS/image tracks against the existing documented limitation: plain-text rendering flattens ASS styling and does not support image subtitles.
- **Evidence:** `lib/subtitles.dart`, `lib/screens/subtitle_adjustments.dart`, `design/subtitle-adjustments.md` and `test/subtitle_adjustments_test.dart`.

### 4. Playback, queues and transitions: device acceptance

- **Live multiview acceptance:** Check two simultaneous phone streams, four tablet streams and six TV streams with visible decoded video and only the activated tile audible. Verify add/remove, failed-server Retry/manual switching/return to live, Back during resolution, rotation without source reopen, capacity reduction retaining selected audio, background/resume preserving manual pauses, and repeated sessions without leaked decoders/proxies or download-priority ownership. Server selection now covers only its owning tile; verify the other videos stay visible/interactive, Close/Back restore server-button focus, and removing an open panel's tile leaves no stale Back handler. Record peak memory, buffering, bandwidth and device/app versions; screen size alone does not establish hardware capacity. Check TalkBack, 1.3× text, physical remote navigation, horizontally revealed controls and focus after server selection/removal. Automated fake-player and native session tests are documented in `design/live-multiview.md`; physical acceptance remains outstanding.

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

### 14. Settings dial: device acceptance

- **Implemented:** four stops turned by a rim above the nav bar, linked 1:1 to a row of panels; flat tabs on TV, with TalkBack, in landscape, under 360 dp and above 1.6× text.
- **Remaining on a phone:** drag and snap feel on the wheel and on the panels, one-handed reach, whether people find the swipe (a first-use hint was cut; add it if they don't), how faint the rim looks (critic 16), the keyboard on Add a source, the subtitle sample against real captions, TalkBack tabs and adjustable text size, Switch Access on the dial's labels.
- **Remaining on TV:** the D-pad map, Up to the selected tab on all four stops, the stepper, Back, focus ring clearance, the panel fade.
- **Maximum quality (App stop):** on a phone and a TV, set 720p, then Watch Now on a title with 1080p and 720p releases picks 720p, and the next episode and an automatic switch stay at or under it. On metered, 1080p still gives 720p. A tapped 1080p release still plays it. TalkBack reads the row and its value.
- **Evidence:** `lib/kit/dial.dart`, `lib/screens/settings.dart`, `test/settings_dial_test.dart`, `test/settings_failure_test.dart`, renders from `test/settings_export_test.dart`.

### 23. Backup and restore: device acceptance

- **Implemented:** Settings > App backs up My List, Favourites, likes, unfinished history, the movie queue, settings and (only if chosen each time) added sources to a file through the system picker, and restores with a preview sheet and Undo. Typed key table; a test fails on unclassified preference keys. Spec: `design/backup.md`.
- **Remaining:** the real picker on phone (local storage, Downloads, Drive), cancelling it, a backup surviving uninstall and reinstall, restoring on a second device, Leave out versus Include with a real configured source, a cloud provider failing offline, and a 16 MiB+ file. On TV: whether the picker exists at all (`noHandler` message if not), remote focus on Restore and Leave out, Back. TalkBack, 1.3x text and reduced motion on both. Kotlin compile/unit test: see `CLAUDE.md`.
- **Evidence:** `lib/backup.dart`, `lib/screens/backup.dart`, `lib/screens/backup_sheet.dart`, native `BackupFiles.kt`, `test/backup_test.dart`, `test/backup_failure_test.dart`, `test/backup_ui_test.dart`, renders from `test/backup_export_test.dart` in `build/backup/`.

## Scope notes

Live multiview, movie playback queues and the live Queue/Server sidebar, favourites/watchlist, movie/series filtering, basic subtitle/audio selection, Up Next/autoplay, buffering feedback/source-switch guidance, download pause/resume/retry and picture-in-picture already exist and are intentionally absent as new-feature suggestions. The items above describe specific remaining gaps. Do not reintroduce removed accounts or Jellyfin based on obsolete handoff entries.
