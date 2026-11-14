import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

/// Network artwork kept on disk: posters survive a restart and show offline. Flutter's own image cache is memory only.
@immutable
class CachedImage extends ImageProvider<CachedImage> {
  const CachedImage(this.url);
  final String url;

  /// Where artwork is kept. Null keeps nothing on disk; main() sets it, so tests never touch the real folder.
  static Future<Directory> Function()? directory;

  /// Seams for tests.
  static http.Client client = http.Client();
  static int maxBytes = 200 << 20;
  static Duration timeout = const Duration(seconds: 15);

  static Future<void>? _pruned;

  @override
  Future<CachedImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CachedImage key, ImageDecoderCallback decode) => MultiFrameImageStreamCompleter(
      codec: bytes(url).then(ui.ImmutableBuffer.fromUint8List).then(decode), scale: 1, debugLabel: url);

  static Future<Uint8List> bytes(String url) async {
    File? file;
    try {
      final dir = Directory('${(await directory!()).path}/images');
      file = File('${dir.path}/${sha1.convert(utf8.encode(url))}');
      if (await file.exists()) return await file.readAsBytes();
      unawaited(_pruned ??= prune(dir));
    } catch (_) { /* No cache directory: the network answers. */ }
    // A stalled connection fails like any other, so the tile shows its fallback instead of staying empty.
    final r = await client.get(Uri.parse(url)).timeout(timeout);
    if (r.statusCode != 200) throw http.ClientException('HTTP ${r.statusCode}', Uri.parse(url));
    try {
      // Renamed into place, so a write cut short never leaves half a picture behind.
      final part = File('${file!.path}.part');
      await part.create(recursive: true);
      await part.writeAsBytes(r.bodyBytes);
      await part.rename(file.path);
    } catch (_) { /* The copy is a convenience. */ }
    return r.bodyBytes;
  }

  /// Deletes the oldest downloads once the folder passes [maxBytes]. Runs once a launch, before the first download.
  // ponytail: oldest downloaded, not least recently shown; track reads if popular artwork keeps being refetched.
  static Future<void> prune(Directory dir) async {
    try {
      final files = [
        await for (final f in dir.list())
          if (f is File) (f, await f.stat()),
      ]..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      var total = files.fold<int>(0, (sum, f) => sum + f.$2.size);
      for (final (file, stat) in files) {
        if (total <= maxBytes) break;
        await file.delete();
        total -= stat.size;
      }
    } catch (_) { /* Nothing kept yet. */ }
  }

  @override
  bool operator ==(Object other) => other is CachedImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
