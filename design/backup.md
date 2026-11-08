# Backup and restore: brief and spec delta

Follows `design/RULES.md` and `design/settings.md`. Uses the existing Afterglow tokens and kit: no new directions, presets or packages.

## Brief

**Job:** My List, sources, history and settings are lost on uninstall. Someone saves them to a file before a reinstall or a new phone, then opens that file on the new install, and everything is back.

**Who:** a phone user, usually in one sitting and rarely more than a few times. Also a TV user where the TV has a file picker.

**Inventory: Settings > App, below Check for updates**

| Row | Subtitle at rest | Button |
|---|---|---|
| Back up to a file | `My List, sources, history and settings.` | Back up |
| Restore from a file | `Replaces My List, sources, history and settings here.` | Restore |

**In the file:** My List, Favourites, likes, unfinished history, movie queue, added sources and which sources are switched on, all portable settings.

**Not in the file:** downloads and their subtitles (the files stay on the device), Wi-Fi only (held natively with the downloads), measured speeds (they describe this network), the one-time torrent notice (a new install should show it again), notification-prompt state.

**Flows**
```
Back up ─┬─ no added sources ─────────────────────────► system file picker ─► saved: "Saved <file name>"
         └─ added sources ─► sheet: Include / Leave out ─┘                  └─ cancelled: nothing changes, nothing is said
                             Back: nothing happens
Restore ─► system file picker ─► sheet: what the file holds ─► Restore ─► "Restored the 6 Nov backup" + Undo
                               │                            └─ Cancel or Back: nothing changes
                               └─ not a backup: inline reason, Retry
Undo ─► exactly what was here before, button returns to Restore
```

**State matrix**

| State | Back up | Restore | Sheet |
|---|---|---|---|
| Loading | `Saving…`, button disabled | `Reading…`, then `Restoring…`, button disabled | None: the file is already read |
| Empty | Works: a fresh install still has settings | A backup with no lists still restores settings | Only non-zero counts; with none, `Only settings` |
| Error | Inline with Retry: `Couldn't save the backup. Try another location.` | Inline with Retry: `That isn't a Flick backup.` / `This backup is from a newer version of Flick. Update Flick, then try again.` / `Couldn't read that file. Pick it again.` / `Couldn't restore, so nothing changed.` | n/a |
| No picker | Inline, no Retry: `This TV has no file picker, so it can't save or open backup files.` | Same | n/a |
| Offline | Works; a cloud location may fail, which is the save error | Same as save | Works |
| Success | `Saved <file name>` | `Restored the 6 Nov backup` + Undo; after Undo, `Put back what was here before` | n/a |

**Allowed to scroll:** the sheet (a landscape phone is 360 dp tall, and source names can be long). The App panel already scrolls; its three rows fit at normal text (64 + 2×88 of about 404).

**Interaction**
- Cancelling a system picker is never a failure.
- A sheet for the restore decision, because it replaces data and needs a contained Back. No dialog or snackbar.
- **Source links (the user's decision, 2026-11-07: ask each time).** A source's link can hold private keys, and this file is plain text that may end up anywhere. With added sources, Back up first asks: `Include your added sources?` / `Their links can contain private keys. Anyone with this file can use them.` / `Leave out`, `Include`. Back or a dismissal cancels the backup. Focus starts on Leave out. With no added sources it goes straight to the picker.
- Forgiveness over warnings: Undo after a restore, in the row that did it, until the App panel is disposed.
- Haptics: `mediumImpact` when a restore commits, phone only. None for anything else.
- TV: the sheet opens with focus on Restore; Back closes it and focus returns to the row's button. Status lines are spoken through a live region and never take focus.

### Applied
- **ui-ux-pro-max:** `undo-support`, `error-clarity` and `error-recovery` (cause plus next step), `confirmation-dialogs` (one, with what it replaces), `escape-routes`, `aria-live-errors`, `success-feedback`, `dynamic-type`, `loading-states` (no flash indicator for near-instant work: status text, not a skeleton).
- **apple-design:** Agency (undo first; a confirmation only where it's truly replacing data), Responsibility (say what's in the file, and warn that source links can hold keys, at the moment it matters), Simplicity (fewer steps, common path first), Wayfinding (every state says what happens next), feedback kinds (status, completion, warning, error).
- **emil-design-eng:** a rarely used surface may animate but stays under 300 ms (`sheetDuration`); no animation on status text that changes in milliseconds beyond `stateDuration`; ease-out on entry; respond on press; reduced motion means instant.

## Spec

### Files
| File | Holds |
|---|---|
| `lib/backup.dart` | `backupKeys`, `deviceOnlyKeys`, `encodeBackup`, `parseBackup`, `BackupSummary`, `applyBackup`, typed channel wrapper |
| `lib/screens/backup.dart` | `BackupRows` (state machine, inline status) and `BackupSheet` (the decision) |
| `android/.../BackupFiles.kt` | `flick/backup`: Storage Access Framework create/open, bounded IO off the main thread |
| `lib/screens/settings.dart` | One row: `BackupRows` in the App panel, with a callback that rebuilds Settings |
| `lib/addons.dart`, `lib/saved.dart` | `load()` notifies listeners; `sanitizeAddonRecords` |

### File format
```json
{"app":"flick","version":1,"created":"2026-11-06T09:30:00.000Z","data":{"myList":"[...]","autoplayNext":true}}
```
Values are the raw stored values, so a store's own format changes need no change here. Name: `flick-backup-2026-11-06.json`, local date, `application/json`. Nothing from `flutter_secure_storage`: Flick doesn't use it.

### Leaving sources out
`sourcesLeftOut: true` at the top level. It isn't enough to drop `addons`, because source links also reach other stores: `QueuedMovie.provider` is `addon.base`, and an addon can serve posters from its own configured URL. So `withoutSources` goes through My List, Favourites, history and the queue: a row holding an added source's base URL loses its poster, and if it still holds one (a queue row's provider), the row is dropped, since it can't play without that source. A test asserts that no added source's base URL appears anywhere in the encoded file.

Restoring such a file keeps the sources on the device instead of removing them, and the sheet says so. Rows from a source that isn't here report it when opened, as they do when a source is removed.

### Which keys
A typed table, never "every key": a restored file is untrusted, and `Settings`' getters cast, so a wrong-typed value would throw at startup.

- `backupKeys`: key → type. Unknown keys in a file are ignored; a known key of the wrong type is dropped.
- `deviceOnlyKeys`: everything deliberately left out.
- `test/backup_test.dart` scans `lib/` for literal keys passed to preference `get`, `set` and `remove` calls, and fails naming any key in neither set. So another branch's new setting can't be silently missed: the merge's full run says exactly what to add. A key passed through a variable isn't caught, so keys stay literal at their call site.

### Restoring
`parseBackup` rejects anything that isn't a map with `app == 'flick'` and a positive integer `version`; `version` above the current one reads as too new. Added sources pass `sanitizeAddonRecords`: http(s) URL, valid manifest, string or absent `scopeId`, no repeated manifest ID. A bad record costs that record, not all sources (`Addons.load` otherwise drops every source on one cast failure). Other lists are left to their stores, which already drop damaged rows.

`applyBackup` replaces every key in `backupKeys`, writing those in the file and removing the rest, except `addons` when the file left sources out. If a write fails it puts back the values it captured first, reloads and reports `Couldn't restore, so nothing changed.` SharedPreferences updates its cache before writing, so the failure path also calls `reload`. Then it reloads `saved`, `addons`, `history` and `movieQueue`; `settings` reads straight from preferences, and the callback rebuilds its panels.

**Undo** is `applyBackup` with the values captured before the restore.

### Native
`flick/backup`, in `BackupFiles.kt`, with results through `MainActivity.onActivityResult`.
- `save(name, text)`: `ACTION_CREATE_DOCUMENT`, then writes on a worker thread; returns the display name, or null if cancelled. A failed write deletes the new document where it can.
- `open()`: `ACTION_OPEN_DOCUMENT`, types `application/json`, `application/octet-stream`, `text/plain`; reads at most 16 MiB; returns bytes, or null if cancelled.
- Errors: `noHandler` (no picker, as on some TVs), `tooLarge`, `io`, `busy`.

No permissions: the picker grants access to the one document. No `<queries>` entry: `startActivityForResult` isn't affected by package visibility, and `ActivityNotFoundException` is the check.

### Sheet (visual by Codex)
Through `showFlickSheet`. Heading `Restore this backup?` with the date in mono at the end of its line (spoken `Made 6 Nov 2026`). The counts are a grid of figures, the number in mono at heading size with its label under it, three columns on a phone and six on TV, non-zero only: My List, Favourites, Likes, Continue Watching, Queue, Sources; then the source names (two lines at most). No counts at all reads `Only settings`. Under the date and above the counts, so it's read first and never falls below a TV's fold: `Replaces what's here, including your settings. Downloads stay as they are.`, or `… Downloads and your added sources stay as they are.` for a file that left sources out. The counts scroll; Cancel and Restore stay pinned below them. Actions: Cancel, Restore. Must fit 360×640 at 1.3× text without clipping, by scrolling if it has to.

The source-links sheet (`BackupSourcesSheet`) shares its language: heading, one line of reason, then each added source with its link in stream mono and its configuration masked (`torrentio.strem.fun/•••••`), so the risk is shown rather than described. `Leave out` and `Include` carry equal weight: neither is the wrong answer.

Rows: a picker, file or save failure shows under its row without a Retry of its own, because the row's button already does that; a failed restore or Undo keeps Retry, which repeats that exact restore. Failures open with `AnimatedSize`; status lines and the Restore/Undo label crossfade at `stateDuration`; all instant under reduced motion. Critic round 1 and what changed: `design/critic/backup.md`.

Source names are shown because a source is a server Flick will contact; a backup someone else made shouldn't add one unseen.

### Motion
| Moment | Value |
|---|---|
| Sheet | `showFlickSheet`, `sheetDuration` |
| Status line | Changes in place; a live region announces it |
| Reduced motion | Sheet instant |

### Ponytail
- `cut: merging a backup into existing data → replace, with Undo`. Merge rules for settings and history have no good answer, and the main use is a fresh install.
- `cut: choosing which parts to restore → all of it`. Add if people ask.
- `cut: encryption with a passphrase → asking whether to include source links`. A passphrase is one more thing lost on reinstall.
- `cut: automatic backups → explicit`. Needs a persistent location grant and a schedule. Android Auto Backup also stays off; this is the user's file.
- `cut: a TV fallback without a picker → an honest message`. Saving to public Downloads can't be read back after a reinstall on current Android, so it would produce a file Flick can't open.
- `cut: a "Reading…" skeleton → status text`. The work takes milliseconds.
- `kept: Undo, because a wrong file would otherwise wipe My List, and it costs one call`.
- `kept: the sheet, because restoring replaces data; a stray tap must not`.
- `kept: the source-links question, because the user chose it over a warning they could miss`.
- `kept: source names in the sheet, because a file can add servers`.

## Not verifiable here
No device is attached. The system picker, cloud providers, a real reinstall, TV picker availability, TalkBack and remote use are device acceptance. `improvements.md` records them.
