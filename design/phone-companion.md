# Phone companion — approved 2026-11-17

Same-network Android phone control of Windows / Android TV. Receiver opt-in, remembered revocable pairing,
independent receiver playback and confirmed handoff. No cloud, accounts, settings sync or arbitrary remote navigation.

## Integration and progress

- Preserve existing uncommitted cinematic UI work. Feature branch: `phone-companion`.
- Secure transport/discovery first, then player registration and canonical title startup, then phone/receiver surfaces.
- Only canonical `tt` movie / episode IDs are transferable; receiving sources and preferences own resolution.
- TLS certificate pinning and per-phone tokens stay in secure storage, outside app backup. First pairing requires an
  explicitly opened receiver window and a matching exchange code approved on both screens. No global certificate bypass.
- Commands identify the current player session; receiver state is authoritative. Disconnect never issues stop.
- The receiver reports progress before the phone pauses during handoff; failures leave the phone playing.
- Ruling: implement inline after the transport worker reported no tool access. No worker code was produced.
- Ruling: the approved Windows storage package's unused native migration bridge needs missing ATL headers. Use its
  unchanged Dart/DPAPI implementation with Dart-only registration in the local platform-package override. Keep the
  upstream LICENSE and FLICK.md. Existing Flick versions have no secure-storage records to migrate.
- Playback review: reserve pending starts, recheck authorization after metadata lookup, require two advancing reports
  after a seek jump, and guard the originating phone player before pausing. Automatic local movie-queue continuation
  explicitly stays local. The default-off companion has no periodic player publishing work until receiving is enabled.

## UX delta and state matrix

Reuse Afterglow sheets, task panels, ledger rows and focus controls. No new visual direction or theme.
Phone: screen sheet (searching, empty/manual address, connecting/pairing, connected, inline failure), compact now-playing
strip, expanded controls. Receiver: Settings phone-control sheet, pairing window, approval/takeover task panels.
Device/phone lists and expanded controls may scroll at large text; actions stay reachable in the house task panel.
All icons have labels and 48 dp targets. TV uses the existing focus ring and InitialFocus. Back dismisses without approving.
Disconnect and Stop are distinct. Replacing an active title requires confirmation against that exact session.

Applied: UI/UX Pro Max — labelled targets, inline errors, larger text and safe areas; Apple design — predictable sheets,
explicit destructive transitions and immediate feedback; Emil design engineering — restrained surfaces, shared motion,
and no animation on repeated controls. Ponytail — existing controls and player actions, three approved dependencies only.

## Verification ledger

- 70 focused transport/registry/UI/Watch Now/player checks pass (`build/companion-last-regressions.log`), including the
  receiver prompt arriving while idle, confirmed handoff, external links staying local and sending without phone sources.
  All 14 Sources/Settings checks pass (`build/companion-settings-final.log`), including scrolling to Phone control on the
  small TV layout while keeping Check for updates visible. Real-font 360×640 / 1.3× phone and 960×540 / 1.3× receiver
  exports are under `build/companion-visual/`; inspected locally. No independent visual critic ran.
- Final Android and Windows debug builds pass (`build/companion-android-verified.log`, `build/companion-windows-verified.log`),
  after the Windows DPAPI registration fix. Artifacts: `build/app/outputs/flutter-apk/app-debug.apk` and the complete
  `build/windows/x64/runner/Debug/` bundle. Kotlin unit tests pass (`build/companion-kotlin.log`). Nothing was installed or launched.
- All 1,436 Flutter tests pass (`build/companion-suite-verified.log`); app/test analysis is clean
  (`build/companion-analysis-verified.log`). Both design gates pass with zero violations or suppressions
  (`build/companion-design-verified.log`).
- Physical Android phone/TV discovery, Wi-Fi isolation, firewall behavior and real provider handoff remain device acceptance.
  Do not drive or install on the user's phone without permission, or interrupt the existing Windows playback instance.

## Physical Redmi → Windows acceptance (2026-11-18)

The user authorized testing with the connected phone and updating the desktop. Built the current checkout with
`flutter build windows --release`, backed up the previous installed bundle, copied the release to `%LOCALAPPDATA%/Flick`,
and compared SHA-256 for every release file. Backup: `build/desktop-before-remote-update-20261118-121550/`.
The phone already had the companion-capable 1.0.2 build (last installed 2026-11-18 02:06); no APK installation or data reset.

On Redmi 2201116TG and this Windows laptop, using the existing LAN (Windows profile Public), automatic discovery and
matching-code approval on both screens worked without changing firewall/network settings. Selecting The Kid on the
phone started independent receiver playback at the requested 4:12, duration 53:29. Startup buffered for roughly a minute;
subsequent captures show decoded video and advancing position. This does not establish startup performance or audible
sound quality. Pause held at 5:27 across separate inspections; Forward moved to 5:37 and Back returned to 5:27 while
paused. Resume and volume changes to 90% and back to 100% worked. Disconnect, phone background/resume and phone process
restart left desktop video running. Remembered reconnection worked without a new code. Stop closed the receiver player.
After a graceful desktop restart, receiving and pairing persisted and the phone reconnected without pairing again.
The final desktop app is open and paired, with test playback stopped.

At this acceptance, dozens of subtitle rows put Stop after six upward swipes. The follow-up below implements a
separate selector and fixed Stop; its physical acceptance is still pending. Phone-player handoff, Next, actual subtitle loading, other providers/encodings, long interruptions,
TV, permission/firewall failure paths, TalkBack and physical remote acceptance remain unverified.

Evidence: `build/remote-device-check/` (desktop video, pause, disconnect, background, restart and Stop screenshots;
phone reconnection/persistence screenshots and exact seek-state text), `build/remote-desktop-release.log`,
`build/remote-companion-tests.log` (22 passing tests), `build/remote-analysis.log` (no issues).
The full current-source Flutter suite passes all 1,478 tests (`build/remote-full-tests.log`, exit 0). Existing VM shutdown
diagnostics also appear in the earlier passing companion/completion suite logs; they remain unresolved.
Android's UI dump intermittently exited 137; captured-screen input completed the remaining checks. This was a test
inspection failure, with no corresponding observed app crash.

## Title casting and remote-control follow-up (2026-11-18)

The phone Title header now includes the existing cast button next to Sources, pinned while scrolling. Movies send the
opened title; shows use the same next/unfinished episode selection as Watch Now, refreshed when history changes. Episode
Streams also has a cast button for that exact episode. The sheet names the title/episode and offers Play on the selected
screen at the scoped saved position. Pairing/discovery, receiver-owned sources, canonical-ID restrictions and confirmation
before replacing another session are unchanged. Details still loading or no available episode disable title sending.

Stop playback now lives in FlickTaskPanel's fixed actions with Disconnect and Close. Caption choices moved to a separate,
bounded house sheet using FlickChoice, with selected state and a fixed Close. Selection captures the original receiver
session so a changed player cannot receive an old subtitle choice. No provider, dependency or transport format was added.

Startup investigation: the isolated production-engine run reached advancing video at 8.819 seconds, with metadata ready
at 0.726 seconds, source ready at 5.627 seconds and player open at 5.643 seconds (`build/cast-startup-timing.jsonl`). The
full receiver/player baseline advanced 12.455 seconds after the request (`build/cast-full-startup-timing.jsonl`); provider
lookup started only after metadata and player initialization. The receiver now calls existing addons.warmStreams before
awaiting metadata, allowing cache-coalesced provider requests to run concurrently. A regression pins validation before
lookup and provider requests occurring before metadata completes. No speculative torrent/buffer/decoder tuning was made.
These baseline runs do not establish a speedup or fix for the earlier minute-long provider/swarm startup.

Verification: focused title/companion regressions pass (`build/cast-focused-final.log`, 52 tests). Final revised-control,
resume-position title-cast and startup-order checks pass (`build/cast-ui-final.log`, 13 tests). Reviewed real-font renders
at 360×640 / 1.3× include movie/series title buttons, send sheets and the compact remote (`build/companion-visual/`). The
80-caption regression verifies Stop is tappable without scrolling, the last caption is selectable, the command retains
the original session, and the list closes. App/test analysis and final design gates pass. Complete regression and final
artifact details are recorded in the latest work-history entry.

The user requested waiting before installing/restarting either device. Both final app builds are staged under `build/cast-ready/`; physical update and
new title-casting/subtitle/Stop acceptance remain pending. The prior physical acceptance section applies to the preceding
installed version. The phone's pre-update APK is backed up at `build/cast-device-check/phone-before.apk`.

## Use

1. On the TV/Windows app, open Settings → App → Phone control. Enable receiving, name the screen and choose Pair a phone.
2. On the Android phone, tap the screen icon on Home. Select the screen (or enter its displayed local address and port).
3. Compare the code on both devices and approve both. The receiver window expires after two minutes.
4. Open a title and tap its cast icon, choose/connect the screen, then Play on that screen. A show uses Watch Now's next/unfinished episode; the episode Streams page can send a specific episode. The phone player's screen button moves the current video.
5. The now-playing strip expands into controls. Disconnect leaves the receiver playing; Stop playback saves its checkpoint
   and closes the receiver player. Either side can forget the pairing. Another paired phone needs receiver-approved takeover.

No automatic history/settings sync, phone streaming proxy, Live/Anime/download transfer, arbitrary navigation or wake-on-LAN.
Only the receiver's configured sources and preferences apply to a sent title. Player volume controls Flick, not TV system volume.
Explicit external-service links keep their existing local behavior and are not redirected into receiver source selection.
