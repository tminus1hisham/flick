import 'package:flutter/foundation.dart';

const audioSyncStep = 100;
const audioSyncLimit = 5000;

String audioSyncLabel(int milliseconds) {
  if (milliseconds == 0) return 'In sync';
  final seconds = (milliseconds.abs() / 1000).toStringAsFixed(2);
  return milliseconds > 0 ? '+$seconds s · later' : '−$seconds s · earlier';
}

/// One player's audio delay. Spec: design/player-tools.md.
///
/// mpv keeps `audio-delay` across a reopen, so Retry needs nothing from here;
/// only a different video calls [newVideo]. Nothing is persisted.
class AudioSync extends ChangeNotifier {
  AudioSync(this._apply);

  final Future<void> Function(double seconds) _apply;
  int _applied = 0, _wanted = 0, _revision = 0;
  int? _failed;
  bool _disposed = false;
  Future<void> _queue = Future.value();

  /// The value to show: the latest request, or after a failure what mpv still has.
  int get milliseconds => _failed == null ? _wanted : _applied;
  bool get failed => _failed != null;
  bool get canStepEarlier => milliseconds > -audioSyncLimit;
  bool get canStepLater => milliseconds < audioSyncLimit;
  String get label => audioSyncLabel(milliseconds);

  Future<void> earlier() => _set(milliseconds - audioSyncStep);
  Future<void> later() => _set(milliseconds + audioSyncStep);
  Future<void> reset() => _set(0);
  Future<void> newVideo() => _set(0);
  Future<void> retry() => _failed == null ? Future.value() : _set(_failed!);

  /// Never completes with an error: a failure is held here for the row to show.
  Future<void> _set(int requested) {
    // The sheet can outlive the player by a frame.
    if (_disposed) return _queue;
    final value = requested.clamp(-audioSyncLimit, audioSyncLimit);
    if (value == _wanted && _failed == null) return _queue;
    _wanted = value;
    _failed = null;
    final revision = ++_revision;
    notifyListeners();
    return _queue = _queue.then((_) async {
      if (_disposed || revision != _revision) return;
      try {
        await _apply(value / 1000);
        _applied = value;
      } catch (_) {
        // A write already replaced by a newer request has nothing left to report.
        if (_disposed || revision != _revision) return;
        _failed = value;
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
