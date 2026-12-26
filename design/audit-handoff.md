# Handover: viewing-quality fixes (2026-12-26)

For the next session. Read this first, then `CLAUDE.md` for the project as a whole. Remove this file once item 40 in `improvements.md` is empty.

## Where things stand

- **Done:** every audit fix that can be built and tested on this PC. Details: the top two viewing-quality entries in `design/status-history.md`. All of it is on `main`.
- **Left:** trying the iOS native channels on an iPhone; they compile and are on `main` (`improvements.md` item 40), and the device checks in items 36 to 39, 41 and 42. **Nothing from 2026-12-26 has run on a real phone, TV or Windows window.**
- **Windows log read 2026-12-26:** the freeze (item 32) did not recur in 124 player starts; the unfocused stutter (item 33) needs an evening's log from the build installed on the laptop 2026-12-26 17:47, whose stall lines say whether the window had focus; the broken screen-reader updates in the log are fixed on `main` (item 43).

## Decisions already made

- The Windows/TV player bar's Play/Pause keeps the **outlined ring**, not the stock kit's white disc.
- After a call, playback resumes only if Flick is still on screen. After another app starts, or headphones are unplugged, it stays paused.
- The phone bars stay up while TalkBack is on, because TalkBack can't bring them back.
- Unfinished features were merged on purpose, to be finished on `main`.
- **Still the user's call:** the Data saver choices marked "to confirm" in `design/data-controls.md`, and a new design review of the stock kit (the last one failed; fixes are merged, not re-reviewed).

## Working on this machine

- **Worktree:** `.worktrees/audio-talkback` has a warm Android build and is used for this work. In a brand-new worktree run `flutter pub get --offline` first; without it, analysis silently reads the main checkout's code and reports confusing type errors.
- `windows/flutter/generated_*` changes by itself after `pub get`. Restore it with `git checkout -- windows/flutter`; don't commit it.
- **Full suite in under 4 minutes:** four parallel groups, with the script below (a copy is in the main checkout's `build/int/par.sh`, which git ignores). Run it as `bash <path>/par.sh <tag> 4` from the worktree. It writes one log per group.
- **Memory:** the PC has 16 GB. Don't run a Gradle or Windows build beside the test groups.
- **Kotlin tests:** build the debug APK first (about 5 minutes), because it creates `android/gradlew`. Then set `JAVA_HOME` to `C:\Program Files\Android\Android Studio\jbr` and run `./gradlew :app:testDebugUnitTest` in `android`.
- **Rules that catch people out:** no new packages; no `dart format`; stock Material buttons fail `test/stock_guard_test.dart`; no attribution lines in commits. Ask before merging, pushing, or touching the user's phone.
- The debug APK with the audio and TalkBack work is `.worktrees/audio-talkback/build/app/outputs/flutter-apk/app-debug.apk` (about 250 MB). It is not installed anywhere.

```bash
# par.sh <tag> <groups> [files...]: test files in parallel groups, run from the worktree under test
tag=$1; n=$2; shift 2; out=/c/Users/PC/Desktop/obed/stremio/build/int; files=("$@")
[ ${#files[@]} = 0 ] && mapfile -t files < <(ls -S test/*_test.dart)
declare -a g; for i in "${!files[@]}"; do r=$((i/n)); k=$((i%n)); ((r%2)) && k=$((n-1-k)); g[$k]+=" ${files[$i]}"; done
rm -f $out/$tag-g*.log
for ((k=0;k<n;k++)); do ( flutter test --no-pub --concurrency=1 --timeout 60s ${g[$k]} > $out/$tag-g$k.log 2>&1; echo "group $k exit $?" ) & sleep 3; done; wait
for ((k=0;k<n;k++)); do tr '\r' '\n' < $out/$tag-g$k.log | grep -aE "\[E\]|All tests passed|Some tests failed" | cut -c1-200; done
```

## Leftovers

- 47 worktrees and their branches are still there. Every branch is in `main` except `build/quicklook-gpu` (nothing to add) and `cross-platform` (its test is already on `main`).
- `stremio-gpu-recovery` and `stremio-continue` still hold uncommitted older drafts, both replaced on `main`. There is also one stash. Ask before deleting any of these.
- `backup/main-before-integration-20261226` is `main` as it was before the big merge.
