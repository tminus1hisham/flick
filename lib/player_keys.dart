import 'dart:convert';

import 'package:flutter/services.dart';

typedef LiveSeekRange = ({Duration start, Duration end});

/// Only the cached region containing the playhead is safe to seek within.
LiveSeekRange? liveSeekRange(String cache, Duration position) {
  try {
    final state = jsonDecode(cache);
    final ranges = state is Map ? state['seekable-ranges'] : null;
    if (ranges is! List) return null;
    for (final range in ranges) {
      if (range is! Map) continue;
      final start = range['start'], end = range['end'];
      if (start is! num || end is! num || !start.isFinite || !end.isFinite ||
          start < 0 || end <= start) {
        continue;
      }
      final bounds = (
        start: Duration(microseconds: (start * 1000000).round()),
        end: Duration(microseconds: (end * 1000000).round()),
      );
      if (position >= bounds.start && position <= bounds.end) return bounds;
    }
  } on FormatException {
    return null;
  }
  return null;
}

/// A TV remote changes meaning with the controls visible; panel arrows stay with its focus scope.
enum TvPlayerCommand { none, toggle, play, pause, backward, forward, show, hide, closeTracks, exit }

TvPlayerCommand tvPlayerKey(LogicalKeyboardKey key, {required bool bar, required bool panel, bool repeat = false}) {
  final back = key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack;
  if (key == LogicalKeyboardKey.mediaPlayPause) return repeat ? TvPlayerCommand.none : TvPlayerCommand.toggle;
  if (key == LogicalKeyboardKey.mediaPlay) return repeat ? TvPlayerCommand.none : TvPlayerCommand.play;
  if (key == LogicalKeyboardKey.mediaPause) return repeat ? TvPlayerCommand.none : TvPlayerCommand.pause;
  if (panel) return back ? TvPlayerCommand.closeTracks : TvPlayerCommand.none;
  if (back) return bar ? TvPlayerCommand.hide : TvPlayerCommand.exit;
  if (bar) return key == LogicalKeyboardKey.arrowDown ? TvPlayerCommand.hide : TvPlayerCommand.none;
  if (key == LogicalKeyboardKey.arrowLeft) return TvPlayerCommand.backward;
  if (key == LogicalKeyboardKey.arrowRight) return TvPlayerCommand.forward;
  if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) return repeat ? TvPlayerCommand.none : TvPlayerCommand.show;
  if (key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.gameButtonA || key == LogicalKeyboardKey.space) {
    return repeat ? TvPlayerCommand.none : TvPlayerCommand.toggle;
  }
  return TvPlayerCommand.none;
}

/// Unknown duration cannot be sought; never seek to EOF, including on very short videos.
Duration? tvSeek(Duration position, Duration duration, {required bool forward, Duration held = Duration.zero}) {
  if (duration <= Duration.zero) return null;
  final step = held >= const Duration(seconds: 1) ? 30 : 10;
  final end = (duration - const Duration(seconds: 1)).inMilliseconds.clamp(0, duration.inMilliseconds);
  return Duration(milliseconds: (position.inMilliseconds + (forward ? step : -step) * 1000).clamp(0, end));
}

String playerTime(Duration value) {
  final seconds = value.inSeconds.clamp(0, 1 << 31);
  final minutes = (seconds ~/ 60 % 60).toString().padLeft(2, '0');
  final tail = (seconds % 60).toString().padLeft(2, '0');
  return seconds >= 3600 ? '${seconds ~/ 3600}:$minutes:$tail' : '${seconds ~/ 60}:$tail';
}
