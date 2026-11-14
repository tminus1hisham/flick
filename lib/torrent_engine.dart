// Dart port of the streaming half of Torrents.kt and StreamServer.kt over the native bridge in
// design/windows-torrents.md (MethodChannel flick/libtorrent). Streaming only: downloads stay on Android.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'torrent.dart';
import 'torrent_http.dart';

const _defaultRate = 1 << 20;

Never _fail(String message) => throw PlatformException(code: 'torrent', message: message);

Never _unsupported() => throw UnsupportedError('Torrent downloads need the Android app');

class _File {
  _File(Map<Object?, Object?> m)
      : index = m['index'] as int, path = m['path'] as String, offset = (m['offset'] as num).toInt(),
        size = (m['size'] as num).toInt(), pad = m['pad'] == true;
  final int index, offset, size;
  final String path;
  final bool pad;
}

class _Meta {
  _Meta(Map<Object?, Object?> m)
      : name = m['name'] as String? ?? '', pieceLength = m['pieceLength'] as int, numPieces = m['numPieces'] as int,
        totalSize = (m['totalSize'] as num).toInt(), v1 = m['v1'] == true, hashes = m['hashes'] as Uint8List,
        files = [for (final f in m['files'] as List) _File(f as Map<Object?, Object?>)];
  final String name;
  final int pieceLength, numPieces, totalSize;
  final bool v1;
  final Uint8List hashes;
  final List<_File> files;

  int pieceSize(int p) => p == numPieces - 1 ? totalSize - p * pieceLength : pieceLength;

  /// The file runs that make up piece [p]; pad files have a null path (zeros, never on disk).
  List<Slice> slices(int p, String dir) {
    final from = p * pieceLength, to = from + pieceSize(p);
    return [
      for (final f in files)
        if (f.size > 0 && f.offset < to && f.offset + f.size > from)
          Slice(f.pad ? null : '$dir${Platform.pathSeparator}${f.path}', max(from, f.offset) - f.offset,
              min(to, f.offset + f.size) - max(from, f.offset)),
    ];
  }
}

/// One torrent. [gen] changes whenever playback starts, stops or the torrent is removed, so stale HTTP readers stop.
class _Entry {
  _Entry(this.dir, this.hash);
  final String dir;
  final String? hash;
  var alive = true;
  var gen = 0;
  int? activeFile;
  _Meta? meta;
  final verified = <int>{};
  final conns = <_Conn>{};

  /// Piece of the latest non-probe read, the player's bytes/s, and the absolute ms each deadline was set for.
  var reader = 0;
  var rate = _defaultRate;
  final due = <int, int>{};

  void closeConns() {
    for (final c in conns.toList()) {
      c.cancel();
    }
    conns.clear();
  }
}

class _Cancelled implements Exception {}

/// One HTTP connection. Destroying it unblocks a write stalled by a paused player.
class _Conn {
  _Conn(this.socket);
  final Socket socket;
  var cancelled = false;

  /// The client hung up (end of stream or a reset); only that ends a waiting request.
  var gone = false;
  var lastProgress = DateTime.now();

  void cancel() {
    cancelled = true;
    socket.destroy();
  }
}

/// The streaming engine off Android: libtorrent-rasterbar behind `flick/libtorrent`, Entry/stream/release from
/// Torrents.kt and a loopback server like StreamServer.kt. [releaseDelay] and [stall] are test seams.
class LibtorrentEngine implements TorrentEngine {
  LibtorrentEngine({this.releaseDelay = const Duration(seconds: 60), this.stall = const Duration(seconds: 60)});
  final Duration releaseDelay, stall;
  static const _ch = MethodChannel('flick/libtorrent');

  final _entries = <int, _Entry>{};
  final _releases = <int, Timer>{};
  final _allConns = <_Conn>{};
  ServerSocket? _server;
  Timer? _tick, _watchdog;

  int get _now => DateTime.now().millisecondsSinceEpoch;

  @override
  Future<int> add(String magnet, String dir, {bool downloadOnly = false}) async {
    if (downloadOnly) _unsupported();
    final hash = infoHashOf(magnet);
    for (final MapEntry(key: id, value: e) in _entries.entries) {
      if (e.alive && hash != null && e.hash == hash) {
        _releases.remove(id)?.cancel();
        // A non-recursive delete only removes an empty directory; never delete the live entry's data.
        if (Directory(dir).absolute.path != Directory(e.dir).absolute.path) {
          await Directory(dir).delete().then((_) {}, onError: (_) {});
        }
        return id;
      }
    }
    if (_tick == null) await _start(dir);
    final id = await _ch.invokeMethod<int>('add', {'magnet': magnet, 'dir': dir});
    _entries[id!] = _Entry(dir, hash);
    return id;
  }

  /// Only streaming sessions are disposable: sweep what a killed process left in flick-torrents, then tick.
  Future<void> _start(String dir) async {
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    final root = Directory(dir).parent;
    if (root.path.split(RegExp(r'[/\\]')).last != 'flick-torrents') return;
    try {
      await for (final f in root.list()) {
        await f.delete(recursive: true).then((_) {}, onError: (_) {});
      }
    } on FileSystemException {
      // nothing to sweep
    }
  }

  Future<void> _onTick() async {
    for (final e in _entries.values.toList()) {
      if (!e.alive || e.activeFile == null) continue;
      try {
        await _reschedule(e);
      } catch (err) {
        debugPrint('torrent tick failed: $err');
      }
    }
  }

  Future<_Meta?> _meta(int id, _Entry e) async {
    if (e.meta != null) return e.meta;
    final m = await _ch.invokeMapMethod<Object?, Object?>('metadata', {'id': id});
    return m == null ? null : e.meta = _Meta(m);
  }

  Future<Uint8List> _pieces(int id) async => await _ch.invokeMethod<Uint8List>('pieces', {'id': id}) ?? Uint8List(0);

  Future<void> _deadlines(int id, {bool clear = false, List<(int, int)> set = const []}) =>
      _ch.invokeMethod('deadlines', {'id': id, 'clear': clear, 'set': [for (final (p, ms) in set) [p, ms]]});

  int _idOf(_Entry e) => _entries.entries.firstWhere((m) => identical(m.value, e)).key;

  /// Forgets had and passed deadlines, then sets new ones ahead of the reader. Only while alive and streaming.
  Future<void> _reschedule(_Entry e) async {
    final meta = e.meta, file = e.activeFile;
    if (meta == null || file == null || !e.alive) return;
    final id = _idOf(e);
    final f = meta.files[file];
    final last = pieceRange(f.offset, f.size, meta.pieceLength)!.$2;
    // One call for the whole bitfield instead of one have-piece per piece.
    final have = await _pieces(id);
    if (!e.alive || e.activeFile != file) return;
    bool had(int p) => p < have.length && have[p] == 1;
    final now = _now;
    e.due.removeWhere((p, _) => p < e.reader || had(p));
    final set = schedule(e.reader, last, meta.pieceLength, e.rate, now, had, e.due);
    for (final (p, ms) in set) {
      e.due[p] = now + ms;
    }
    if (set.isNotEmpty) await _deadlines(id, set: set);
  }

  /// Real priorities for every file, so boundary pieces land in real files and can be hash-verified; piece
  /// priorities then limit the download to the played file.
  Future<void> _want(int id, _Entry e) async {
    final meta = e.meta, file = e.activeFile;
    if (meta == null) return;
    final r = file == null ? null : pieceRange(meta.files[file].offset, meta.files[file].size, meta.pieceLength);
    await _ch.invokeMethod('prioritize', {'id': id, 'ranges': [if (r != null) [r.$1, r.$2]]});
  }

  @override
  Future<TorrentStatus?> status(int id) async {
    final e = _entries[id];
    if (e == null || !e.alive) return null;
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('status', {'id': id});
      if (m == null || !e.alive) return null;
      final hasMetadata = m['hasMetadata'] == true;
      // The name comes from the metadata, as on Android.
      final meta = hasMetadata ? await _meta(id, e) : e.meta;
      return (
        name: meta?.name ?? '',
        peers: m['peers'] as int,
        rate: m['rate'] as int,
        hasMetadata: hasMetadata,
        error: m['error'] as String?,
      );
    } on PlatformException catch (err) {
      if (err.code == 'gone') return null;
      rethrow;
    }
  }

  @override
  Future<List<TorrentFile>> files(int id) async {
    final e = _entries[id];
    if (e == null || !e.alive) return const [];
    final meta = await _meta(id, e);
    return [
      for (final f in meta?.files ?? const <_File>[])
        if (!f.pad) (index: f.index, name: f.path.replaceAll(r'\', '/'), size: f.size),
    ];
  }

  @override
  Future<String> stream(int id, int file) async {
    final e = _entries[id];
    if (e == null || !e.alive) _fail('torrent was removed');
    // Server first: if it cannot start, nothing has been activated yet.
    final server = _server ??= await _listen();
    try {
      final meta = await _meta(id, e);
      if (!e.alive) _fail('torrent was removed');
      if (meta == null) _fail('metadata not ready');
      if (!meta.v1) _fail('v2-only torrents are not supported');
      if (meta.pieceLength > 32 << 20) _fail('piece size ${meta.pieceLength} not supported');
      if (file < 0 || file >= meta.files.length || meta.files[file].pad) _fail('no file $file');
      final f = meta.files[file];
      final (first, last) = pieceRange(f.offset, f.size, meta.pieceLength) ?? _fail('no file $file');
      e.closeConns();
      e.gen++;
      e.activeFile = file;
      // Reset with activeFile, so a tick during the awaits below schedules from this file's head, not the old reader.
      e.due.clear();
      e.rate = _defaultRate;
      e.reader = first;
      await _want(id, e);
      // The window covers the head mpv reads first; the last piece holds MKV cues or an MP4 moov, which mpv
      // probes at startup. The player reports the real bitrate once it knows the duration.
      await _deadlines(id, clear: true);
      e.due.clear();
      await _reschedule(e);
      final have = await _pieces(id);
      if (!(last < have.length && have[last] == 1) && !e.due.containsKey(last)) {
        e.due[last] = _now;
        await _deadlines(id, set: [(last, 0)]);
      }
    } catch (_) {
      await _stop(id, e).catchError((Object _) {}); // roll back a partial activation so nothing keeps downloading
      rethrow;
    }
    return 'http://127.0.0.1:${server.port}/$id/$file';
  }

  Future<void> _stop(int id, _Entry e) async {
    e.gen++;
    e.activeFile = null;
    e.closeConns();
    if (!e.alive) return;
    e.due.clear();
    await _deadlines(id, clear: true);
    await _want(id, e);
  }

  @override
  Future<void> stopStream(int id) async {
    final e = _entries[id];
    if (e != null) await _stop(id, e);
  }

  @override
  Future<void> release(int id) async {
    final e = _entries[id];
    if (e == null) return;
    // Scheduled before the awaits in _stop, so an add that reuses this torrent meanwhile cancels the removal.
    _releases.remove(id)?.cancel();
    if (e.alive) {
      late final Timer pending;
      pending = Timer(releaseDelay, () {
        if (identical(_releases[id], pending) && e.alive) remove(id).catchError((Object err) => debugPrint('$err'));
      });
      _releases[id] = pending;
    }
    await _stop(id, e);
  }

  @override
  Future<void> remove(int id, {bool unlessKept = false}) async {
    _releases.remove(id)?.cancel();
    final e = _entries[id];
    if (e == null || !e.alive) return;
    e.alive = false;
    e.gen++;
    e.closeConns();
    _entries.remove(id);
    try {
      await _ch.invokeMethod('remove', {'id': id, 'deleteFiles': true});
    } on PlatformException catch (err) {
      if (err.code != 'gone') rethrow;
    }
  }

  @override
  Future<void> bitrate(int id, int bytesPerSec) async {
    final e = _entries[id];
    if (e == null || !e.alive) return;
    e.rate = max(bytesPerSec, 256 << 10);
    if (e.activeFile != null) await _reschedule(e);
  }

  @override
  Future<void> setPlaybackPriority(bool active, List<int> streamingIds) async {}

  @override
  Future<Map<String, Object?>> downloadEnvironment() async => _unsupported();
  @override
  Future<void> setDownloadWifiOnly(bool on) async => _unsupported();
  @override
  // Nothing is ever kept here, so no torrent is a finished download. The stream race asks this of every entry.
  Future<TorrentProgress?> downloadStatus(int id) async => null;
  @override
  Future<KeptTorrent> keep(int id, int file, {required String titleJson}) async => _unsupported();
  @override
  Future<List<KeptTorrent>> resumeKept() async => _unsupported();
  @override
  Future<void> download(int id, int file) async => _unsupported();
  @override
  Future<NativeTorrentProgress?> progress(int id, int file) async => _unsupported();
  @override
  Future<void> pause(int id) async => _unsupported();
  @override
  Future<void> resume(int id) async => _unsupported();
  @override
  Future<void> delete(int id) async => _unsupported();
  @override
  Future<bool> deleteFile(int id, int file) async => _unsupported();
  @override
  Future<bool> requestNotifications() async => _unsupported();

  // ---- Loopback server (StreamServer.kt). URLs are /<torrent id>/<file index>; only the active file is served.

  Future<ServerSocket> _listen() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((socket) {
      final c = _Conn(socket);
      _allConns.add(c);
      _serve(c).catchError((Object err) {
        // mpv drops connections it no longer needs (a seek, a probe); a write to a hung-up client is not a failure.
        if (!c.cancelled && err is! _Cancelled && err is! SocketException) debugPrint('torrent-http: request failed: $err');
      }).whenComplete(() {
        c.cancel();
        _allConns.remove(c);
      });
    });
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      final now = DateTime.now();
      for (final c in _allConns.toList()) {
        if (now.difference(c.lastProgress) > stall) c.cancel();
      }
    });
    return s;
  }

  /// Closes the server and every connection; for tests and shutdown.
  @visibleForTesting
  Future<void> close() async {
    _tick?.cancel();
    _watchdog?.cancel();
    for (final t in _releases.values) {
      t.cancel();
    }
    for (final c in _allConns.toList()) {
      c.cancel();
    }
    await _server?.close();
  }

  /// Request line and headers, at most 8 KiB and 64 lines within 10 s; null if the client sends more or hangs up.
  /// Bytes after the head are ignored; the stream ending afterwards marks the client gone.
  Future<List<String>?> _readHead(_Conn c) {
    final head = Completer<List<String>?>();
    final buf = BytesBuilder(copy: false);
    c.socket.listen((data) {
      if (head.isCompleted) return;
      buf.add(data);
      final bytes = buf.toBytes();
      final end = _indexOf(bytes, const [13, 10, 13, 10]);
      if (end < 0) {
        if (bytes.length > 8192) head.complete(null);
        return;
      }
      if (end > 8192) return head.complete(null);
      final lines = latin1.decode(bytes.sublist(0, end)).split('\r\n');
      head.complete(lines.isEmpty || lines.first.isEmpty || lines.length > 64 ? null : lines);
    }, onDone: () {
      c.gone = true;
      if (!head.isCompleted) head.complete(null);
    }, onError: (Object _) {
      c.gone = true; // reset: the client closed with response bytes unread
      if (!head.isCompleted) head.complete(null);
    }, cancelOnError: true);
    return head.future.timeout(const Duration(seconds: 10), onTimeout: () => null);
  }

  Future<void> _serve(_Conn c) async {
    final head = await _readHead(c);
    if (head == null) return;
    final parts = head.first.split(' ');
    final method = parts.first;
    if (method != 'GET' && method != 'HEAD') {
      return _write(c, 'HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n');
    }
    final path = RegExp(r'^/(\d+)/(\d+)$').firstMatch(parts.length > 1 ? parts[1] : '');
    final id = int.tryParse(path?[1] ?? '');
    final e = id == null ? null : _entries[id];
    final file = int.tryParse(path?[2] ?? '');
    final meta = e?.meta;
    // No cancelling of other requests here: mpv probes the file's tail on a second connection while the head
    // request still waits. A waiting request ends when its own client hangs up (_awaitVerified).
    if (e == null || file == null || meta == null || !e.alive || e.activeFile != file) {
      return _write(c, 'HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n');
    }
    e.conns.add(c);
    try {
      await _body(c, id!, e, e.gen, meta, file, method, head);
    } finally {
      e.conns.remove(c);
    }
  }

  Future<void> _write(_Conn c, String s) async {
    c.socket.add(latin1.encode(s));
    await c.socket.flush();
  }

  void _check(_Entry e, int gen) {
    if (!e.alive || e.gen != gen) throw _Cancelled();
  }

  Future<void> _body(_Conn c, int id, _Entry e, int gen, _Meta meta, int file, String method, List<String> head) async {
    final f = meta.files[file];
    final range = parseRange(
        head.skip(1).where((h) => h.toLowerCase().startsWith('range:')).map((h) => h.substring(6)).firstOrNull, f.size);
    await _write(c, responseHead(range, f.size, mimeOf(f.path)));
    if (method == 'HEAD') return;
    final (from, to) = switch (range) {
      FullRange() => (0, f.size - 1),
      PartRange(:final start, :final end) => (start, end),
      UnsatisfiableRange() => (-1, -2),
    };
    if (to < from) return;
    final pieceLen = meta.pieceLength;
    final last = pieceRange(f.offset, f.size, pieceLen)!.$2;
    final start = (f.offset + from) ~/ pieceLen;
    final probe = start >= last - 1; // mpv reading the tail for MKV cues or an MP4 moov
    _check(e, gen);
    if (isSeek(start, e.reader, window(e.rate, pieceLen), last)) {
      // Deadlines for the old position would keep competing with the pieces the player now needs.
      e.due.clear();
      e.reader = start;
      await _deadlines(id, clear: true);
      await _reschedule(e);
    }
    var pos = from;
    RandomAccessFile? opened; // libtorrent creates the file on its first write
    try {
      while (pos <= to) {
        final ch = chunk(f.offset, pos, to, pieceLen, meta.pieceSize);
        // Forward only, within the window: a stale request elsewhere in the file must not drag the reader.
        if (!probe && e.alive && e.gen == gen && ch.piece > e.reader && ch.piece <= e.reader + window(e.rate, pieceLen)) {
          // A jump leaves deadlines on the skipped pieces; they would sort first and download first.
          final jump = ch.piece > e.reader + 1;
          if (jump) e.due.clear();
          e.reader = ch.piece;
          if (jump) await _deadlines(id, clear: true);
          await _reschedule(e);
        }
        await _awaitVerified(c, id, e, gen, meta, ch.piece);
        final raf = opened ??= await File('${e.dir}${Platform.pathSeparator}${f.path}').open();
        await raf.setPosition(pos);
        var left = ch.len;
        while (left > 0) {
          final b = await raf.read(min(left, 1 << 20));
          if (b.isEmpty) throw const FileSystemException('short read');
          if (c.cancelled) throw _Cancelled();
          c.socket.add(b);
          await c.socket.flush();
          c.lastProgress = DateTime.now();
          left -= b.length;
          pos += b.length;
        }
      }
    } finally {
      await opened?.close();
    }
  }

  /// Waits until piece [p] is downloaded and its bytes on disk hash to the torrent's piece hash: libtorrent can
  /// report a piece before its last blocks leave the store buffer, so a downloaded piece is not yet readable.
  /// Ends when the client hangs up; while it stays connected the wait counts as progress for the watchdog.
  /// A piece without a deadline (outside the reader's window, or cleared by a seek) gets one for now.
  Future<void> _awaitVerified(_Conn c, int id, _Entry e, int gen, _Meta meta, int p) async {
    var mismatches = 0;
    while (true) {
      if (c.cancelled) throw _Cancelled();
      _check(e, gen);
      if (e.verified.contains(p)) return;
      final bits = await _pieces(id);
      _check(e, gen);
      final have = p < bits.length && bits[p] == 1;
      if (!have && !e.due.containsKey(p)) {
        e.due[p] = _now;
        await _deadlines(id, set: [(p, 0)]);
      }
      if (have) {
        Uint8List? digest;
        try {
          digest = await sha1Slices(meta.slices(p, e.dir), () => c.cancelled);
        } on FileSystemException {
          digest = null;
        }
        if (digest != null && listEquals(digest, Uint8List.sublistView(meta.hashes, p * 20, p * 20 + 20))) {
          e.verified.add(p);
          return;
        }
        if (c.cancelled) throw _Cancelled();
        if (++mismatches >= 50) throw FileSystemException('piece $p does not verify');
      }
      // Still waiting: only the client hanging up ends it, so the watchdog must not count this as a stall.
      if (c.gone) {
        c.cancel();
        throw _Cancelled();
      }
      c.lastProgress = DateTime.now();
      await Future<void>.delayed(Duration(milliseconds: have ? 100 : 50));
    }
  }
}

int _indexOf(Uint8List b, List<int> pat) {
  outer:
  for (var i = 0; i + pat.length <= b.length; i++) {
    for (var j = 0; j < pat.length; j++) {
      if (b[i + j] != pat[j]) continue outer;
    }
    return i;
  }
  return -1;
}
