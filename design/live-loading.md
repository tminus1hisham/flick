# Live sport loading

The approved Live loading treatment replaces skeleton feedback with local sport scenes on phone and TV. It is an explicit exception to the skeleton rule in `RULES.md`; the existing Afterglow colours, typography, recovery actions and playback state rules remain in use.

## Shared component

`LiveLoading(sport: ..., label: ..., compact: ...)` uses the existing numeric Live sport IDs. Unknown IDs use the Other trophy. There are no image requests, new assets or dependencies. Bundled Material glyphs cover familiar balls and athletes; small canvas drawings provide the F1 car, racket/ball, bat/ball, oval balls, hockey stick/puck, shuttlecock, bicycle, golf flag/ball and dart/board.

Football rolls; basketball, volleyball and handball bounce; tennis bounces its ball beside a racket; baseball spins; cricket passes a ball beside a bat; the F1 car traverses its track. Rugby and Australian football tumble, American football rocks in a spiral, hockey slides its puck and badminton arcs its shuttlecock. Fighting jabs paired gloves, cycling turns its wheel spokes, golf rolls toward a flag, darts approaches its board, athletics steps its running glyph and Other pulses its trophy.

## Integration

- Live events and channel lookup/opening use the selected sport or event sport. Pull feedback accepts a compact custom scene through `FlickRefresh.feedback`; the regular busy state replaces that overlay once the request starts, avoiding duplicate loaders.
- Queue/Server lookups use the chosen event sport, falling back to the selected filter. Compact lookup feedback stays beneath the pinned tabs; during source preparation it shows the destination sport. The list retains its key and focus state. Success updates the current event; failure or cancellation clears the pending target.
- `BufferingPanel.liveSport` replaces artwork only for Live. Portrait, fullscreen and TV pass the current/pending sport. Existing Starting, Buffering and Waiting for connection messages, suppression timing, source actions and movie artwork remain. Live retries also show the scene while resolving.
- One controller drives each scene using `FlickTokens.liveLoadingDuration`. Repaint boundaries isolate motion. Reduced motion displays the initial still frame; lifecycle and TickerMode changes stop animation. Decorative scenes ignore pointer input and expose one sport/status semantics label outside the animated subtree.
- Reduced motion bypasses `AnimatedSize` in the buffering card: resizing a zero-duration animation can assert during layout when sport artwork changes.

## Verification

Tests cover every sport and unknown IDs, changing animation frames, reduced motion, lifecycle/TickerMode/disposal, buffering artwork compatibility and recovery, refresh feedback, and a cancelled cross-sport switch. Existing Live/queue/player tests retain failure, Retry, late-result and navigation coverage.

Run `flutter test test/live_loading_test.dart --dart-define=EXPORT_LIVE_LOADING=true` to export the real-font sport overview and phone/TV layouts at 1.0 and 1.3 text scale into `build/live-loading/`.

Physical phone/TV video, animation smoothness, TalkBack and remote acceptance remain device checks in `improvements.md` item 4. Widget renders do not prove native playback acceptance.

## Recorded validation

The full Flutter suite passes 528 tests. The six final loader/render checks, 33 Live/shell checks, full app/test analysis, final loader analysis and both design gates pass. All 51 Android unit tests and final debug assembly pass. The review APK is `build/live-loading/app-debug.apk`.

Android validation used `build/ll/` to avoid caches locked by concurrent builds. Its application source and assets exactly matched the working project at final verification; only temporary build settings differ (2 GB heap, one worker, in-process compiler, incremental compilation disabled). The main project configuration and other builds were preserved. A final concurrent native fix was included and retested before copying the APK. Physical-device acceptance remains outstanding.
