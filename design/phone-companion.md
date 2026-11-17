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

## Use

1. On the TV/Windows app, open Settings → App → Phone control. Enable receiving, name the screen and choose Pair a phone.
2. On the Android phone, tap the screen icon on Home. Select the screen (or enter its displayed local address and port).
3. Compare the code on both devices and approve both. The receiver window expires after two minutes.
4. Choose a canonical movie/episode and press Play, or use the phone player's screen button to move the current video.
5. The now-playing strip expands into controls. Disconnect leaves the receiver playing; Stop playback saves its checkpoint
   and closes the receiver player. Either side can forget the pairing. Another paired phone needs receiver-approved takeover.

No automatic history/settings sync, phone streaming proxy, Live/Anime/download transfer, arbitrary navigation or wake-on-LAN.
Only the receiver's configured sources and preferences apply to a sent title. Player volume controls Flick, not TV system volume.
Explicit external-service links keep their existing local behavior and are not redirected into receiver source selection.
