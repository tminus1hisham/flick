# QA critic: Backup and restore

## Round 1 (2026-11-08): FAIL

distinct 6, hierarchy 7, motion 6, craft 7, states 6, theme 8, a11y 8, space 7. Judged from the renders in `build/backup/` and the code; no device or video.

1. [distinct] Both sheets read as a generic confirm sheet (handle, title, grey text, hairline rows, Cancel plus a filled button); only the red slash and red Restore say Flick. Fix: counts as a grid of big tabular figures with labels under them, the date on the heading line in mono; show each source's link with its key masked, in stream mono.
2. [states] The spec promises "always Settings", but there is no Settings row, so a settings-only backup shows nothing but a line. Fix: always show a Settings row.
3. [motion] The error line, Restore → Undo and the status lines change with no transition. Fix: AnimatedSize plus AnimatedSwitcher at `stateDuration`/`curveIn`, skipped under reduced motion (as `settings.dart` does for auto-skip).
4. [craft] Retry after a picker, file or save error repeats the row's own button. Fix: show those errors without their own Retry; keep Retry for a failed restore and a failed Undo.
5. [hierarchy] "Replaces what's here…" is as grey as the date, and six bold count labels outweigh it. Fix: note in body `textPrimary`, date in metadata, count labels at w500; phone and TV weights should match.
6. [space] Six untappable count rows forced to 48 dp push the sheet to about 548 of 640 dp. Fix: no minimum height, or the grid from 1.
7. [craft/tv] TV actions sit 20 dp from the bottom, inside the 27 dp overscan margin. Fix: `FlickTv.insetV`.
8. [theme] Count size set by hand (`fontSize: tv ? 18 : 14`). Fix: derive it from a type token.
9. [a11y/evidence] TV renders show no focus ring. Fix: render with keyboard highlight so the ring shows.
10. [space] The sources sheet's count repeats what the names say. Fix: drop it.

### Round 1 changes (Claude, Codex unavailable)

All ten taken. 1: count grid in heading-size mono and the date in mono on the heading line; each source shows its link with the configuration masked. 2: rather than a count-less Settings row at the fold (it was cut off on TV, where a remote can't scroll unfocusable text), the consequence line now says "including your settings", and a backup with no lists reads "Only settings". 3: failures open with AnimatedSize, status lines crossfade (`LedgerRow.crossfade`, opt-in so other rows are unchanged), Restore/Undo crossfades; instant under reduced motion. 4: Retry only for a failed restore or Undo. 5: the consequence in body textPrimary, above the counts. 6: the grid. 7: `FlickTv.insetV` under the TV actions. 8: figures derived from type tokens. 9: TV renders use keyboard highlight, so the ring shows. 10: no count in the sources sheet.

## Round 2 (2026-11-08, on Sonnet: the user declined Opus): FAIL

distinct 7, hierarchy 8, motion 7, craft 8, states 8, theme 8, a11y 8, space 8. Judged from the renders and code; no device or video. Round 1: 1 partly, 2 fixed, 3 partly, 4 fixed, 5 fixed, 6 fixed, 7 fixed, 8 fixed, 9 fixed for the sheets (open for the rows), 10 fixed in the sources sheet.

1. [distinct] Still a stock confirm-sheet skeleton dressed in Flick tokens; the mono grid, mono date and masked links are the ownable parts. Fix: a ledger of what changes, `19 → 24 My List`, `3 → 2 Sources`, in mono with the change in accent.
2. [motion] `LedgerRow.crossfade` stacks old over new, then the row snaps from about 138 to 128 dp when the old line goes, moving the rows below. Fix: wrap it in AnimatedSize (skipped under reduced motion).
3. [motion] The sheet closes, then the status fades in on its own. Fix: name it as a limit, or delay the first status fade by the sheet's exit.
4. [a11y/states] On TV, initial focus on Restore makes a stray Select destructive. Fix: Cancel first; Restore is one Right press away.
5. [states] Missing evidence: Saved, Saving/Reading, restore failed with Retry, TV no-picker, too new. Busy states are bare text. Fix: export them; state in the spec that busy is text.
6. [hierarchy] Restore sheet shows "2 Sources" and then lists them. Fix: drop one.
7. [hierarchy] Leave out and Include are identical, so the sheet's end has no focal point. Fix: accent outline on Include, or Leave out filled as the safe default.
8. [a11y/evidence] TV rows render without a focus ring. Fix: re-export with keyboard highlight.

Reaching 8: items 1 and 2, and 4 recommended. Item 5 is evidence only.
