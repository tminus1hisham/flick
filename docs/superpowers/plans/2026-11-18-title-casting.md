# Title casting and remote controls implementation plan

Goal: keep remote Stop reachable, cast the opened movie/next episode from its title page, and remove demonstrated startup delays.
Architecture: reuse CompanionButton/showCompanion, videoToWatch, episodePlayback, the existing secure companion protocol and FlickTaskPanel. Receiver sources stay authoritative; replacement confirmation and stale-session checks stay intact. No dependencies or configuration changes.

1. Add regressions to test/companion_ui_test.dart for 80 subtitles with reachable Stop, bounded subtitle selection and movie/series title casting without phone sources. Run to demonstrate failure.
2. In lib/screens/companion.dart move Stop to pinned actions, put subtitle choices in a nested house sheet, and label title sending separately from active-player handoff.
3. In lib/screens/title.dart add the existing cast button to the pinned phone title header and episode stream toolbar; use metadata, videoToWatch and scoped history for the selected playback and resume position. Keep unsupported identities subject to existing protocol validation.
4. Measure startup through real configured metadata/providers, StreamStarter/native torrents and media_kit. Pin and correct demonstrated shared-code delays, preserving ranking, cancellation, source selection and trust boundaries. Do not tune buffering blindly.
5. Run focused and full regressions, analysis, design gates and platform builds. Update the desktop and phone without clearing data, repeat physical casting/Stop/subtitle checks, then refresh design/phone-companion.md, history and the backlog with actual results and remaining limits.

Status: implementation, focused tests/renders, analysis, design gates and both normal app builds are complete. The full suite passes 1,483 tests; final focused checks cover the last shared-choice refinement. Installation and physical after-update testing are deferred at the user's explicit request. Artifacts and hashes: build/cast-ready/. Android host unit tests pass (78 tests; unchanged task up-to-date).
