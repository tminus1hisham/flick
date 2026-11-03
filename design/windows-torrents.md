# Torrent streaming on Windows (Phase 3)

Android keeps libtorrent4j + Kotlin (`Torrents.kt`, `StreamServer.kt`, `Http.kt`). Windows gets the same
behaviour from two halves:

- a **thin native bridge** in the Win32 runner (C++, libtorrent-rasterbar 2.1 from vcpkg, triplet
  `x64-windows-static-md`), MethodChannel `flick/libtorrent`, below;
- a **Dart engine** (`LibtorrentEngine implements TorrentEngine`) that ports the Kotlin `Entry`,
  stream/stop/release/remove, the 1 s reschedule tick, the bitrate window and the loopback `StreamServer`
  (Range, seek vs tail-probe, SHA-1 verification of each piece before it is served). iOS reuses it later.

Scope: **streaming only**. Kept/torrent downloads (`keep`, `resumeKept`, `download`, `progress`, `pause`,
`resume`, `delete`, `downloadEnvironment`, `setDownloadWifiOnly`, `setPlaybackPriority`) stay Android-only.

## `flick/libtorrent` contract

All arguments are maps. An id the bridge does not know raises `PlatformException(code: 'gone')`.

| Method | Arguments | Result |
|---|---|---|
| `add` | `magnet` String, `dir` String | int id. Parses the magnet (bad magnet → `PlatformException(code: 'magnet')`), creates `dir`, save path `dir`, flags `default_dont_download` + `duplicate_is_error`, not auto-managed, resumed. Duplicate info-hashes are the Dart engine's job (it reuses its live entry). |
| `metadata` | `id` | null until metadata arrives, then `{name, pieceLength, numPieces, totalSize, v1, hashes, files}`. `hashes` is a `Uint8List` of 20 × numPieces v1 SHA-1 piece hashes (empty when not v1). `files` is a list of `{index, path, offset, size, pad}`; `path` is relative to `dir` (Windows separators), `offset` is the file's byte offset in the torrent. |
| `status` | `id` | `{peers, rate, hasMetadata, error}`: connected peers, download bytes/s, whether metadata is in, the torrent's error message or null. |
| `pieces` | `id` | `Uint8List` of numPieces bytes, 1 where the piece is downloaded (empty before metadata). |
| `prioritize` | `id`, `ranges` List of `[first, last]` piece ranges | Every file priority default (4) so boundary pieces land in real files, piece priority default inside any range and 0 elsewhere (Kotlin `want`). Non-empty ranges also set `sequential_download` and resume. No-op before metadata. |
| `deadlines` | `id`, `clear` bool, `set` List of `[piece, ms]` | `clear_piece_deadlines()` when `clear`, then `set_piece_deadline(piece, ms)` for each pair. |
| `remove` | `id`, `deleteFiles` bool | Pauses and removes the torrent, deleting its files when asked. |

Session settings: libtorrent defaults plus `close_redundant_connections = false` (see Torrents.kt `engine()`:
a stopped, "finished" torrent otherwise drops its seeds for 60 s).

## Device flags

- `device.torrents` (torrent streams are playable): Android and Windows.
- `device.torrentDownloads` (new): Android only. Gates native priority/restore/environment calls in
  downloads.dart and every UI entry point that keeps or downloads a torrent.
