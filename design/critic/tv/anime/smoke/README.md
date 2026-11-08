# TV Anime emulator smoke test — 2026-10-31

Device: emulator-5554, sdk_google_atv64_x86_64, 1920x1080. Remote input only via adb key events. No app data cleared.

Verified before traversal correction:
- Cold launch -> rail -> Anime: Trending initially focused; Kitsu-only grid, no search (01-entry.png).
- Airing, Popular and Top rated load distinct catalogs; focus remains on activated chip (02, 10-*).
- Select poster opens correct Kitsu metadata/episodes (04-title.png). Back restores same poster focus (03/05).
- Scrolling back up restores the full heading and chips (09-up-3.png).
- At 1.3x text the heading/chips and poster captions fit (11/12). Back -> rail, Right -> same poster (13/14).
- Font scale restored to 1.0.

Found: Down could leave the grid for the rail when the next row was unbuilt or at the bottom (06-deep.png). Reproduced with widget test 20 (failed before fix). Shared CatalogFeed traversal now resolves vertical poster targets first and stays on the last row; Left and Back retain rail access. Final corrected-build emulator captures follow below.

Title currently uses the phone layout; its TV redesign is a separate planned task. Playback, forced network failures and physical TV hardware are outside this smoke test.


Corrected-build retest: PASS.
- Nine Down presses reached the final row; five more retained the same poster (15/16), with no rail escape.
- Left selected the Anime rail destination; Right restored the same final-row poster (17/18).
- Repeated Up restored the complete heading and chip row (19).
- Logcat inspection found no Flutter exception, overflow, duplicate-Hero error or Android fatal crash in the inspected session log.
- Analyzer clean; all 197 Flutter tests passed; debug APK rebuilt and installed. Test 20 fails before the shared fix and passes after it. Focused independent code review found no blocking issue.
- Kotlin suite not repeated for this Dart-only correction (22 tests passed in the preceding task). Forced pagination-error footer navigation remains untested on-device.
