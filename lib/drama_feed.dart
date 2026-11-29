import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'addons.dart';
import 'playback.dart';
import 'player_engine.dart';
import 'stream_start.dart';

/// One feed page owns one starter and decoder, including while it is only being prepared.
class DramaFeedSession {
  DramaFeedSession(this.starter) : engine = newPlayerEngine();
  final StreamStarter starter;
  final PlayerEngine engine;
  Playback get playback => starter.playback;
  bool opened = false, closed = false;
  Object? error;
  Future<void>? _loading, _closing;
  StreamSubscription<String>? _errors;

  Future<void> prepare() => _loading ??= _prepare();

  Future<void> _prepare() async {
    _errors = engine.stream.error.listen((message) { error = StateError(message); });
    final source = await starter.start();
    if (closed) return;
    if (source == null) throw StateError('Episode unavailable');
    await engine.setVolume(0);
    for (final (name, value) in [
      ('demuxer-max-bytes', '${16 * 1024 * 1024}'),
      ('demuxer-max-back-bytes', '0'),
      ('cache', 'yes'),
      ('demuxer-readahead-secs', '5'),
      ('cache-secs', '5'),
      ('network-timeout', '30'),
      ('demuxer-lavf-o', 'http_persistent=0'),
    ]) {
      if (closed) return;
      await engine.setProperty(name, value);
    }
    if (closed) return;
    await engine.prepareVideo();
    if (closed) return;
    await engine.open(Media(source.url, start: Duration.zero, httpHeaders: source.headers), play: false);
    if (error != null) throw error!;
    opened = !closed;
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    closed = true;
    await starter.close();
    // Let the outstanding native open settle before freeing its handle.
    try { await _loading; } catch (_) {}
    await _errors?.cancel();
    await engine.dispose();
  }
}

/// Provider order and native IDs are authoritative; never jump over a restricted episode.
Video? adjacentDramaVideo(Playback playback, int direction) {
  final videos = playback.meta?.videos;
  if (videos == null) return null;
  final index = videos.indexWhere((video) => video.id == playback.videoId);
  final target = index + direction;
  return index < 0 || target < 0 || target >= videos.length ? null : videos[target];
}

bool prepareDramaNext(Duration position, Duration duration) => duration > Duration.zero &&
  position > Duration.zero && position < duration && duration - position <= const Duration(seconds: 8);
