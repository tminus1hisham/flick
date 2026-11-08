// Dart port of android/app/src/main/kotlin/dev/local/flick/Http.kt: the stream server's pure helpers.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// A request's byte range against a resource, per RFC 9110 (single ranges only).
sealed class ByteRange {
  const ByteRange();
}

class FullRange extends ByteRange {
  const FullRange();
  @override
  bool operator ==(Object other) => other is FullRange;
  @override
  int get hashCode => 1;
  @override
  String toString() => 'Full';
}

class PartRange extends ByteRange {
  const PartRange(this.start, this.end);
  final int start, end;
  @override
  bool operator ==(Object other) => other is PartRange && other.start == start && other.end == end;
  @override
  int get hashCode => Object.hash(start, end);
  @override
  String toString() => 'Part($start, $end)';
}

class UnsatisfiableRange extends ByteRange {
  const UnsatisfiableRange();
  @override
  bool operator ==(Object other) => other is UnsatisfiableRange;
  @override
  int get hashCode => 2;
  @override
  String toString() => 'Unsatisfiable';
}

final _rangeSpec = RegExp(r'^bytes=(\d*)-(\d*)$');
const _maxInt = 0x7fffffffffffffff;

/// Digits that overflow 64 bits parse to null, like Kotlin's toLongOrNull.
int? _long(String s) {
  final v = BigInt.tryParse(s);
  return v == null || v.bitLength > 63 ? null : v.toInt();
}

/// Absent, malformed and multi-range headers are ignored (RFC 9110 allows serving the whole file).
ByteRange parseRange(String? header, int size) {
  final m = header == null ? null : _rangeSpec.firstMatch(header.trim());
  if (m == null) return const FullRange();
  final a = m[1]!, b = m[2]!;
  if (a.isEmpty) {
    final n = _long(b);
    if (n == null) return const FullRange(); // "bytes=-" or overflow
    return n == 0 || size == 0 ? const UnsatisfiableRange() : PartRange(max(0, size - n), size - 1);
  }
  final start = _long(a);
  if (start == null) return const FullRange();
  final end = b.isEmpty ? _maxInt : _long(b) ?? _maxInt;
  if (end < start) return const FullRange();
  if (start >= size) return const UnsatisfiableRange();
  return PartRange(start, min(end, size - 1));
}

/// Status line and headers; a HEAD response sends exactly this and no body.
String responseHead(ByteRange range, int size, String type) {
  final (status, length, extra) = switch (range) {
    FullRange() => ('200 OK', size, ''),
    PartRange(:final start, :final end) =>
      ('206 Partial Content', end - start + 1, 'Content-Range: bytes $start-$end/$size\r\n'),
    UnsatisfiableRange() => ('416 Range Not Satisfiable', 0, 'Content-Range: bytes */$size\r\n'),
  };
  return 'HTTP/1.1 $status\r\nContent-Type: $type\r\nContent-Length: $length\r\n'
      'Accept-Ranges: bytes\r\n${extra}Connection: close\r\n\r\n';
}

/// Where file byte `pos` lives: its piece, its offset in that piece, and how many bytes until the piece or range ends.
typedef Chunk = ({int piece, int start, int len});

Chunk chunk(int fileOffset, int pos, int end, int pieceLength, int Function(int) pieceSize) {
  final off = fileOffset + pos;
  final piece = off ~/ pieceLength;
  final start = off % pieceLength;
  return (piece: piece, start: start, len: min(end - pos + 1, pieceSize(piece) - start));
}

/// Pieces overlapping a file of [size] bytes at [fileOffset] in the torrent: (first, last), or null when empty.
(int, int)? pieceRange(int fileOffset, int size, int pieceLength) =>
    size == 0 ? null : (fileOffset ~/ pieceLength, (fileOffset + size - 1) ~/ pieceLength);

/// Pieces to keep deadlines on ahead of the reader: 30 s of video at [rate] bytes/s, clamped to 8–64 MiB, at least 2.
int window(int rate, int pieceLen) {
  final bytes = (30 * rate).clamp(8 << 20, 64 << 20);
  return max(2, (bytes + pieceLen - 1) ~/ pieceLen);
}

/// Deadlines (piece, ms from [now]) for the pieces from [reader] to the window's end or [last] that are not had yet:
/// each is due when the player at [rate] bytes/s will reach it. libtorrent deadlines are relative to the moment they
/// are set, so a piece already in [due] (absolute ms) is returned only when its new deadline is earlier; re-setting
/// the same relative deadline every tick would postpone it forever.
List<(int, int)> schedule(int reader, int last, int pieceLen, int rate, int now, bool Function(int) have,
    Map<int, int> due) => [
  for (var p = reader; p <= min(reader + window(rate, pieceLen), last); p++)
    if (!have(p))
      if ((1000 * (p - reader) * pieceLen ~/ rate) case final ms when due[p] == null || now + ms < due[p]!) (p, ms),
];

/// A request starting at piece [start] jumps away from [reader]; requests into the last 2 pieces are tail probes.
bool isSeek(int start, int reader, int window, int last) =>
    (start < reader - 1 || start > reader + window) && start < last - 1;

/// A run of piece bytes inside one file; [path] null means a pad file, which is all zeros and not on disk.
class Slice {
  const Slice(this.path, this.offset, this.size);
  final String? path;
  final int offset, size;
}

/// SHA-1 of the slices read from disk in 1 MiB chunks, or null if cancelled or a file is short.
Future<Uint8List?> sha1Slices(List<Slice> slices, bool Function() cancelled) async {
  final out = _DigestSink();
  final input = sha1.startChunkedConversion(out);
  const size = 1 << 20;
  for (final s in slices) {
    var left = s.size;
    if (s.path == null) {
      final zeros = Uint8List(min(left, size));
      while (left > 0) {
        final n = min(left, size);
        input.add(n == zeros.length ? zeros : Uint8List.sublistView(zeros, 0, n));
        left -= n;
      }
      continue;
    }
    final f = await File(s.path!).open();
    try {
      await f.setPosition(s.offset);
      while (left > 0) {
        if (cancelled()) return null;
        final b = await f.read(min(left, size));
        if (b.isEmpty) return null;
        input.add(b);
        left -= b.length;
      }
    } finally {
      await f.close();
    }
  }
  input.close();
  return Uint8List.fromList(out.value!.bytes);
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest d) => value = d;
  @override
  void close() {}
}

const _videoTypes = {
  'mp4': 'video/mp4', 'm4v': 'video/mp4', 'mkv': 'video/x-matroska', 'webm': 'video/webm',
  'avi': 'video/x-msvideo', 'mov': 'video/quicktime', 'ts': 'video/mp2t', 'm2ts': 'video/mp2t',
};

String mimeOf(String name) => _videoTypes[name.substring(name.lastIndexOf('.') + 1).toLowerCase()] ??
    'application/octet-stream';
