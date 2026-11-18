# Viewing history layout implementation plan

> **For agentic workers:** Use executing-plans to implement this single task in the current session.

**Goal:** Implement the approved compact poster list without changing history storage or actions.
**Architecture:** Keep HistoryScreen's existing mutations, confirmation and retry. Recompose its header and entries with house artwork, progress, focus and icon controls.
**Tech Stack:** Flutter, existing Flick tokens and controls; no dependency changes.
**Spec:** `design/history-layout.md`

## Global constraints

Maximum content width: 960 logical pixels. Posters: 2:3. Remove targets: at least 48 pixels.
Preserve next-episode wording, unknown-duration behavior, failed-save Retry, watched-only Clear all and TV focus return.

## Review focus

Long labels on a 320-pixel phone; 1.3x text; progress with unknown duration; no poster; removing the last entry after a failed save.

## Task 1: History layout and verification

- [x] Update `test/history_screen_test.dart` to find title-specific remove controls and assert bounded width, progress/next behavior, target size and no narrow/large-text overflow. Layout-only assertions were added alongside the layout; an initial scrolling-test error was corrected before the passing run.
- [x] Modify `lib/screens/history.dart`: centred bounded column, compact header, poster rows, trailing labelled removal, progress, improved empty state. Retain mutation methods and existing action semantics.
- [x] Run history and Settings/TV route regressions, app/test analysis and design gates. Export real-font phone/wide renders and inspect them. Review the final diff independently.
- [x] Record verification and physical-device limits in `design/status-history.md`, `CLAUDE.md` and relevant `improvements.md` acceptance items.

Ruling: approval of the layout authorizes this implementation in the current session; no further execution-method approval is needed. Keep unrelated existing workspace edits intact and do not commit them.

Verification: 45 affected regressions pass; final 11 history tests and render export pass; full app/test analysis and design gates are clean. Independent review used a supplied code excerpt because the reviewer lacked filesystem tools; no concrete issues found. Render evidence and remaining hardware limits are recorded in the work history.
