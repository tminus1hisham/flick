# Moviepire native source

The user approved a bundled, switchable, streams-only Moviepire source for existing IMDb movie/episode titles, using the published TMDB key and allowing provider verification inside Flick. Catalogs, external-player fallback, additional providers and downloads are excluded.

## Interaction and states

- Sources and Settings reuse the existing bundled-source switch. Cinemeta remains first and locked; Moviepire has no catalogs.
- A title/episode initially shows the existing source heading and notice with **Find Moviepire sources**. Loading title details, refreshing, opening a queue and Up Next prefetch never initiate Moviepire verification.
- Explicit lookup reuses source skeletons. A temporary native browser, following the Miruro presentation pattern, handles provider loading/verification and exposes Cancel/Back. Native media requests are captured and preflighted before the browser is destroyed.
- Missing matches retain the explicit lookup action. HTTP, malformed-response, browser, timeout and cancellation failures use the source's existing inline Retry notice. One source failure does not change other groups.
- Resolved HLS uses the existing native source row, player and movie queue action. There is no download action. Automatic queue handoff waits for Play next before Moviepire lookup. Retry resolves a fresh URL and retains position.
- All Flutter presentation uses the existing notice, skeleton, typography, focus, spacing and controls. No new theme or motion. Long source lists retain their existing scrolling; phone/TV, empty results and persisted queue identity have widget coverage.

## Contracts and limits

- Canonical IMDb IDs remain the saved/history identity. TMDB Find by IMDb supplies only the provider's numeric ID; unsupported custom IDs, incomplete episodes and absent matches return no source.
- Moviepire's adapter lives behind the existing addon client; `https://moviepire.sc` is its stable source identity, not a hosted Stremio manifest.
- The native channel accepts owned requests with validated type/ID/episode coordinates. It permits only known provider/verification pages and required assets, blocks popups/downloads/unrelated navigation, preserves TLS checks, and accepts only bounded preflighted HTTPS HLS master playlists on public hosts. No JavaScript-to-native interface is exposed.
- Each request has route ownership and a deadline. Cancel/disposal closes the browser and rejects late results. Only the media URL and its scoped request headers leave the browser; queue/history records never contain those values.
- Screenfetch CDN routing and player hosts can change. The current strict host/path policy fails closed. The published TMDB key may be revoked. Returned sources have shown substantial buffering; source resolution is not a reliability guarantee.

## Verification

Detailed test/build/device results and remaining acceptance belong in `CLAUDE.md`, `swagger.md` and `improvements.md`. Native playback proof must distinguish decoded video from an advancing audio-only emulator. The connected phone was explicitly authorized for Wi-Fi-only testing; restore its original APK and settings after verification.

Release acceptance remains blocked on the disconnected Redmi: confirm the corrected CDN `/generate.php` token request through the actual movie and episode action, then restore its original APK. Captured-source native decoding passed; this does not substitute for the corrected browser handoff. The final retry-position edit has focused-test and analysis coverage, but needs a refreshed APK before delivery.
