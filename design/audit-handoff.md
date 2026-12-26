# Handover: viewing-quality fixes (2026-12-26)

For the next session. Read this first, then `CLAUDE.md` for the project as a whole. Remove this file once item 40 in `improvements.md` is empty.

## Where things stand

- `main` holds everything that was unmerged, plus the first two audit fixes. The code was pushed as `ebe35c2`.
- **Done:** Android audio focus and headphone unplugging; TalkBack labels on the phone player. Details: the top entry in `design/status-history.md`.
- **Next:** recovery for stalled Live streams. Offered to the user, who asked for this handover first and has not approved the build yet. **No code is written.**
- **Nothing from 2026-12-26 has run on a real phone, TV or Windows window.** The checks owed are in `improvements.md` items 36 to 39 and 41.
- Last full run, on `92cc744` (only notes have changed since): analysis clean, 1,759 Flutter tests, 87 Kotlin tests, `gates.py` clean, debug APK built. The Windows release was last built on `59abad1`, before the audio change.

## Next task: Live stall recovery

**Problem.** A Live stream that stalls can show Buffering forever. Nothing retries it and nothing offers Retry.

**Why**, all in `lib/screens/player.dart`; line numbers as of `ebe35c2`:

| Where | What happens for Live |
|---|---|
| `initState`, 879-893 | `_checkpoint`, the 5 s timer that calls `_watchStuck`, is only created when `!widget.live`. A picture that freezes while "playing" is never noticed. |
| `_poll`, 1952 | Switching and giving up both need `widget.starter`, which Live doesn't have. The wait has no end. |
| `_showFailure`, 1882 | The silent retries (2, 4, 6 s) exclude Live, and need `!_started`, so they never cover a mid-stream drop. |
| `_retry`, 2879 | Already does the right thing for Live: resolves the channel again (`liveClient.resolve`, or `resolveLive`) and opens it at the live edge. Reuse it. If it fails for Live it calls `_fatalError`, which shows the failure at once (`onStreamFailure` in `lib/stall.dart`). |

**Suggested approach** (a proposal; not agreed with the user)

1. Run `_watchStuck` for Live too, on its own timer. Don't start `_saveProgress`; Live has no history.
2. In `_poll`, when a Live stall passes a limit, call `_retry()` after 2, 4, then 6 s. After three failed attempts, pause and show the existing failure screen with Retry and the server list.
3. Reset the attempts only after steady playback, not on the first frame, or a stream that dies every few seconds retries forever.
4. Put the limit and the attempt rule in `lib/stall.dart` as a pure function, as `switchDue` and `stallGaveUp` are, and test it there.

**Take care**

- Do nothing while offline, while paused (by the viewer, or by a call through `lib/audio_focus.dart`), during `_retrying`, during a server or game change, or after dispose. `_poll` already works out most of these for `stallGaveUp`.
- A paused Live player can rewind within its cached range. An automatic retry jumps to the live edge, so it must never run on a player that is only paused.
- `resolve` starts a native session. Overlapping calls would fight over it, so keep one attempt at a time and cancel its timer in `dispose`, beside `_silentRetry`.
- Multiview has its own player code (`LiveTile` in `lib/multiview.dart`). It reports errors and ended streams, but not a stall. Decide with the user whether it is in scope.

**Done when:** tests show a stalled Live stream retrying, recovering, and giving up with Retry; none of it happens while paused or offline; the tests fail without the fix; and the phone and TV check is added to `improvements.md`.

**Tests.** `test/player_screen_test.dart` has the fake player and `open(tester, live: true)` (used at line 1461). `test/audio_focus_test.dart` shows a shorter setup that imports the fake from `media_controls_test.dart`.

## After that

In this order, from `improvements.md` item 40:

1. **TV:** every position report rebuilds all the controls, even hidden ones (`_tvRefresh`, `_buildTv`). Measure on a TV before and after.
2. Caption size on phones, M to mute and mouse-wheel volume, team crests that push titles sideways, and `hls-bitrate`.
3. The low-priority items.

The Windows picture freeze (item 32) and the unfocused stutter (item 33) need `flick.log` from the user's PC before any code changes.

## Decisions already made

- The Windows/TV player bar's Play/Pause keeps the **outlined ring**, not the stock kit's white disc.
- After a call, playback resumes only if Flick is still on screen. After another app starts, or headphones are unplugged, it stays paused.
- The phone bars stay up while TalkBack is on, because TalkBack can't bring them back.
- Unfinished features were merged on purpose, to be finished on `main`.
- **Still the user's call:** the Data saver choices marked "to confirm" in `design/data-controls.md`, and a new design review of the stock kit (the last one failed; fixes are merged, not re-reviewed).

## Working on this machine

- **Worktree:** `.worktrees/audio-talkback` is clean, level with the pushed code and already has a warm Android build. Reuse it: `git fetch`, then `git switch -c live-recovery main` inside it. In a brand-new worktree run `flutter pub get --offline` first; without it, analysis silently reads the main checkout's code and reports confusing type errors.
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
