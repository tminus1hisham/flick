import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

const _chunk = 64 * 1024;

typedef FileHash = ({String hash, int size});

/// The OpenSubtitles hash: the file size plus the little-endian uint64 words of its first and last 64 KiB,
/// wrapping at 2^64, as 16 lowercase hex digits. Null for a file under 64 KiB, which has no hash.
String? subtitleHash(int size, Uint8List head, Uint8List tail) {
  if (size < _chunk || head.length != _chunk || tail.length != _chunk) return null;
  var sum = size; // Dart ints are 64-bit and wrap.
  for (final bytes in [head, tail]) {
    final words = ByteData.sublistView(bytes);
    for (var i = 0; i < _chunk; i += 8) {
      sum += words.getUint64(i, Endian.little);
    }
  }
  return BigInt.from(sum).toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

/// Hash of a local file; null when it is missing, too small or unreadable.
/// Two 64 KiB reads take well under a millisecond, so they run synchronously: no handle outlives the call.
Future<FileHash?> hashFile(String path) async {
  try {
    final file = File(path).openSync();
    try {
      final size = file.lengthSync();
      if (size < _chunk) return null;
      final head = file.readSync(_chunk);
      file.setPositionSync(size - _chunk);
      final hash = subtitleHash(size, head, file.readSync(_chunk));
      return hash == null ? null : (hash: hash, size: size);
    } finally {
      file.closeSync();
    }
  } catch (_) {
    return null;
  }
}

/// Hash of the file behind a Range-capable URL (the torrent engine's loopback stream), from two 64 KiB reads.
/// [size] is the file's length when known; otherwise the first answer's Content-Range total gives it.
/// Null on any failure, including a server that ignores Range or does not answer within [timeout].
Future<FileHash?> hashUrl(Uri url, {int? size, Duration timeout = const Duration(seconds: 15)}) async {
  final client = http.Client();
  try {
    return await _hashUrl(client, url, size).timeout(timeout);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

Future<FileHash?> _hashUrl(http.Client client, Uri url, int? size) async {
  final head = await client.get(url, headers: {'Range': 'bytes=0-${_chunk - 1}'});
  if (head.statusCode != 206 || head.bodyBytes.length != _chunk) return null;
  size ??= int.tryParse(RegExp(r'/(\d+)$').firstMatch(head.headers['content-range'] ?? '')?.group(1) ?? '');
  if (size == null || size < _chunk) return null;
  final tail = await client.get(url, headers: {'Range': 'bytes=${size - _chunk}-${size - 1}'});
  if (tail.statusCode != 206) return null;
  final hash = subtitleHash(size, head.bodyBytes, tail.bodyBytes);
  return hash == null ? null : (hash: hash, size: size);
}
