# Cinematic controls refinement — 2026-11-16

Implements the approved cinematic-controls plan within Afterglow, using Flutter and the existing focus kit. No dependencies, native bridge changes or persistence schema changes. Existing Home hero typography and user subtitle sizes remain independent of utility typography.

## Before/After audit

| Area/state | Before | After | Verification |
| --- | --- | --- | --- |
| Desktop/TV utility hierarchy | Shared TV-scale headings and icons on Windows | Platform-based page/section/body/metadata sizing: Windows 20/18/14/12; TV 24/20/16/14. Glyphs shrink separately from interaction targets. | App/test analysis; Home, TV shell and control regressions; real-font player exports |
| Player tools | Stacked detailed controls; Chapters opened another sheet | Compact index and one detail view; pinned Back/Close; undimmed 360 dp Windows / 400 dp TV popover capped at 70% height. Portrait phone retains content-sized bottom placement. | cinematic_controls_test; player_screen_test; bright/dark exports |
| Speed | Stock slider / earlier speed grid | Five-position reel with center ticks, legible actionable neighbors and fading decorative neighbors; three positions at very large text. Swipe left reveals higher speeds. Bounds remain 0.25–4 in quarter steps. | speed_test: pointer, wheel, keys, semantics, bounds, async coalescing/failure, dismissal/fullscreen; phone portrait/landscape exports at 1/1.3/2x |
| Pending speed/error | Requested and engine-confirmed speeds could look identical | Pending readout and semantic value distinguish both; failed latest request returns to confirmed speed with inline announcement. Older failures retain newer requests. | speed_test async regressions |
| Volume | Standard slider sheet | Calibrated meter with percentage, mute, explicit decrease/increase and semantic actions. | cinematic_controls_test; validation_controls_test; exports |
| Picture / sleep / sync | Generic stacked choices and steppers | Small aspect illustrations; duration strip and shared remaining-time readout; zero-centered timing calibration rails. Existing persistence, limits and Retry retained. | picture/sleep/sync tests; tools integration; exports |
| Chapters | Second sheet over tools | Embedded bounded ledger, current marker, time column and initial current selection; selection seeks and closes the surface. | chapters_test; player_screen_test |
| Audio/subtitles | Long mixed panel and duplicated phone UI | Current summary first; track, language and adjustment views; pinned navigation; shared phone/TV content. Explicit Off, offline captions, preview and error recovery retained; audio failure gains inline Retry. | player_screen_test; subtitle/track regressions; bright/dark exports |
| Queue / Up Next / Skip | Mixed control styling and stock switch | House typography and choices; existing ledger On/Off treatment; handoff/countdowns unchanged. | queue/upnext/skip/player regressions |
| Multiview selection | Repeated Live title/search chrome | Embedded Live selection without duplicate heading; compact selection count and Watch header. | multiview_test |
| Multiview playback | Persistent tile toolbars | Compact captions and listening marker; hover, keyboard focus, accessible navigation or first touch reveals full controls. Touch reveals before activation; focus never changes audio. | multiview_test: stable video instances, exclusive audio, tile-local server panels, reveal/focus, resize |
| Browse / Anime / Live / Title | Stock chips and inconsistent density | Slash-marked choices, selected semantics, focus reveal; Title filters wrap and preserve remote traversal. | anime/discover/title/resume/Live regressions |
| Settings | Short choice sheets interrupt the ledger | Inline quality choices; searchable bounded language selector with current selection and pinned Close. Save rollback/Retry retained. | settings_failure_test; settings tests |
| Sources | Tall ledger rows on desktop | Tighter Windows ledger geometry; existing editing/errors/Undo retained. | sources tests |
| Downloads | Stock overflow and tall quality choices | Anchored custom action list; download/file-specific explicit confirmation, Cancel initially focused; compact season choices and pinned decisions. | downloads/native_downloads/season tests |
| Resume / incoming / torrent notices | Decisions could move with long details | Shared content-sized task panel with pinned actions and scrollable detail. Validation and destructive confirmations preserved. | resume/incoming/torrent notice tests; large-text task panel regression |
| History / backup / restore / empty-error-loading states | Utility sizing and surface geometry inconsistent | Shared hierarchy and bounded task surfaces. Existing custom backup footer, artwork-led loading and explicit data-loss protections retained. | history/backup/export tests; source audit |

## Interaction contract

Only one player surface owns input. Detail replaces the tools index. Back/Escape returns to the index then closes; Close and outside click close the whole surface. Outside dismissal consumes its click. Trigger focus is restored, controls remain visible, and conflicting player seek shortcuts are suppressed. Active Navigator ownership preserves fullscreen. Keyboard navigation is immediate; reduced motion removes decorative travel.

`FlickChoice`, `CalibrationRail`, `FlickTaskPanel` and `showFlickPopover` are small additions to the existing kit. Native text fields and platform accessibility behavior are retained. No playback engine or session-ownership logic was redesigned.

The state audit includes catalog/search loading and empty results, independently failing sources, track discovery and failed audio/subtitle choices, offline captions, unavailable chapters, empty queues, Settings save failures, download hydration/progress/failure/deletion and backup/restore validation. Existing artwork-led loaders and inline recovery remain; utility text inherits the compact hierarchy. The named feature tests in the table cover recovery behavior; the exports cover representative successful and failure layouts rather than claiming every state was photographed.

## Evidence and acceptance limits

The repeatable real-font export is `flutter test test/cinematic_export_test.dart --dart-define=EXPORT_CINEMATIC=true`. Its 134 captures under `build/cinematic-visual/` cover phone portrait/landscape speed at 1/1.3/2x and integrated 960×540 TV, 1280×720 and 1920×1080 desktop player surfaces at 1/1.3x over bright/dark simulated video, plus hidden/revealed Multiview at all five viewports. Settings and season-download exports add 20 and 12 captures respectively. Physical TV Multiview now uses the existing overscan inset; desktop retains compact edge spacing. These are actual widgets with a fake engine, not screenshots of real decoding.

Manual capture review corrected reel text wrapping and redundant tools summary text. A source-only critic identified pending-speed semantics and screen-reader reveal gaps, both corrected. It had no screenshot/runtime access; no independent visual score or hardware acceptance is claimed.

Physical TV viewing distance, remote/TalkBack, Windows screen reader, real phone media_kit bars/fullscreen/rotation and real-engine playback acceptance remain separate. Existing user playback sessions and installation are not validation fixtures. Native tests need not be repeated for this Dart-only presentation change.

Final automated check results are recorded in the matching `design/status-history.md` entry; generated evidence/logs remain under `build/`.

Applied: Emil Kowalski — direct input, restrained motion and detail continuity; UI/UX Pro Max — semantic hierarchy, focus visibility and preserved targets; Apple design — current state first, bounded tasks and progressive disclosure; existing Afterglow design contract — slash markers, token-only color and house controls.
