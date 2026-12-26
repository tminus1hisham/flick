import 'dart:async';

/// Counts playback stalls in a sliding window.
/// ponytail: stall-count heuristic; add bandwidth measurement if it misfires.
class StallDetector {
  StallDetector({this.threshold = 3, this.window = const Duration(minutes: 2)});

  final int threshold;
  final Duration window;
  final _stalls = <DateTime>[];

  /// Records a stall at [t]; returns true when the window holds [threshold] stalls.
  bool record(DateTime t) {
    _stalls
      ..add(t)
      ..removeWhere((s) => t.difference(s) > window);
    return _stalls.length >= threshold;
  }

  void reset() => _stalls.clear();
}

/// Addon playback's mpv `cache-pause-wait`: brief initially, longer during
/// seek buffering or after repeated genuine stalls.
class PauseWait {
  PauseWait({this.initial = 3, this.escalated = 8});

  /// Seconds of cache mpv waits for after a stall.
  final int initial, escalated;
  final _stalls = StallDetector(threshold: 2, window: const Duration(seconds: 60));
  final _genuine = StallDetector();
  bool _escalated = false, _repeated = false;
  Duration? _position; // null until playback has started
  DateTime? _jump, _since;
  bool _seek = false;

  int get seconds => _escalated || (_seek && _since != null) ? escalated : initial;

  void reset() {
    _stalls.reset();
    _genuine.reset();
    _escalated = _repeated = _seek = false;
    _position = null;
    _jump = _since = null;
  }

  void seek(DateTime t) {
    _jump = t;
    if (_since != null) _seek = true;
  }

  /// True once 3 genuine stalls have fallen inside 2 minutes; stays true.
  bool get repeated => _repeated;

  /// 2 genuine stalls have fallen inside 60 s since the last open.
  bool get stallsEscalated => _escalated;

  /// The current buffering comes from a seek.
  bool get seeking => _seek && _since != null;

  /// Records a position report; a jump of more than 5 s is a seek.
  void position(Duration p, DateTime t) {
    final last = _position;
    _position = p;
    if (last == null || (p - last).abs() <= const Duration(seconds: 5)) return;
    seek(t); // the jump may arrive after its buffering began
  }

  /// Records buffering; returns true once when genuine stalls cause permanent escalation.
  bool buffering(bool on, DateTime t) {
    if (on) {
      if (_position == null || _since != null) return false;
      final jump = _jump;
      _since = t;
      _seek = jump != null && !t.difference(jump).isNegative && t.difference(jump) <= const Duration(seconds: 1);
      return false;
    }
    final since = _since;
    _since = null;
    if (since == null || _seek) return false;
    if (t.difference(since) <= const Duration(seconds: 2)) return false;
    if (_genuine.record(since)) _repeated = true;
    if (_escalated) return false;
    return _escalated = _stalls.record(since);
  }
}

/// A demuxer may briefly signal EOF during a seek; confirm idle before failing playback.
class EarlyEndCheck {
  Timer? _timer;
  int _generation = 0;
  Duration? _position;
  bool get pending => _position != null;

  void position(Duration value) {
    // The last frame can report just after end of file (63 ms, measured); only real movement means playback recovered.
    final at = _position;
    if (value > Duration.zero && at != null && (value - at).abs() > const Duration(milliseconds: 500)) cancel();
  }

  void cancel() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _position = null;
  }

  void schedule(Duration position, {required Future<bool> Function() idle,
      required void Function() ended, required void Function() recovered}) {
    cancel();
    _position = position;
    final generation = _generation;
    _timer = Timer(const Duration(seconds: 1), () async {
      bool stopped;
      try { stopped = await idle(); } catch (_) { stopped = false; }
      if (generation != _generation) return;
      cancel();
      if (stopped) { ended(); } else { recovered(); }
    });
  }
}

/// mpv can sit on a seek or a dead stream without ever reporting buffering (seen on an emulator: a seek on a throttled
/// torrent showed Pause at a frozen position, with no panel). Playing with a position that doesn't move is a stall.
class StuckWatch {
  StuckWatch({this.limit = const Duration(seconds: 5)});
  final Duration limit;
  Duration? _position;
  DateTime? _since;
  bool stuck = false;

  void reset() {
    _position = _since = null;
    stuck = false;
  }

  /// A periodic check. True when playback has just been found stuck.
  bool tick(Duration position, {required bool playing, required DateTime now}) {
    if (!playing) {
      reset();
      return false;
    }
    if (position != _position || _since == null) {
      _position = position;
      _since = now;
      stuck = false;
      return false;
    }
    if (stuck || now.difference(_since!) < limit) return false;
    return stuck = true;
  }

  /// A position report. True when it ended a stuck spell.
  bool position(Duration position) {
    if (!stuck || position == _position) return false;
    stuck = false;
    _position = position;
    _since = null;
    return true;
  }
}

/// How far playback must move past its first position before Starting gives way. On a phone mpv paused to buffer 411 ms
/// after reporting that position, which dropped the card, left the screen black, then brought up Buffering.
const settleAdvance = Duration(seconds: 1);

/// mpv reports a first position before it has any cushion, so a first position doesn't mean playback is under way.
class StartSettle {
  Duration? _from;

  bool get holding => _from != null;
  void start(Duration position) => _from = position;
  void cancel() => _from = null;

  /// A position report. True when it ended the hold.
  bool position(Duration position, {required bool buffering}) {
    final from = _from;
    if (from == null || buffering || (position - from).abs() < settleAdvance) return false;
    _from = null;
    return true;
  }
}

enum BufferPhase { hidden, starting, stalled, offline }

typedef BufferView = ({
  BufferPhase phase,
  double? progress, // 0..1 toward resuming in this episode; null = unknown
});

/// What the addon player's buffering panel shows (design/buffering.md, Contract).
BufferView bufferView({
  required bool started,
  bool settling = false,
  required bool buffering,
  required Duration waited,
  required double percent,
  required double? lastProgress,
  required bool online,
}) {
  final starting = !started || settling;
  final visible = starting || (buffering && waited >= const Duration(milliseconds: 600));
  final phase = !visible
      ? BufferPhase.hidden
      : !online
          ? BufferPhase.offline
          : starting
              ? BufferPhase.starting
              : BufferPhase.stalled;
  final offline = phase == BufferPhase.offline;
  return (
    phase: phase,
    progress: offline ? lastProgress : percent > 0 ? (percent / 100).clamp(0.0, 1.0) : null,
  );
}

/// Tuning values; adjust after device measurements. Recorded cold starts take 21 to 83 s and uncached seeks up to 20 s,
/// so those wait longer than a plain stall; each switch while opening restarts the wait for a first frame.
const maxSwitches = 3,
    stallLimit = Duration(seconds: 15),
    seekLimit = Duration(seconds: 30),
    openLimit = Duration(seconds: 60),
    giveUpLimit = Duration(seconds: 90);

/// Nothing left to switch to and the stream still isn't moving: time to say so rather than show Buffering forever.
bool stallGaveUp({required bool online, required bool busy, required bool paused, required bool exhausted,
        required Duration? waited}) =>
    online && !busy && !paused && exhausted && waited != null && waited >= giveUpLimit;

/// Live resolves the same channel again instead of switching: when a stall has gone on too long, and how many times in a
/// row before the viewer is asked. [steadyLimit] of smooth playback earns the attempts back; a first frame doesn't, or a
/// stream that dies every few seconds would retry forever.
const liveRetries = 3, steadyLimit = Duration(seconds: 30);

/// [waited] counts only time online and playing.
bool liveStalled({required bool opening, required Duration waited}) => waited >= (opening ? seekLimit : stallLimit);

/// The wait before the next attempt, or null when they are used up.
Duration? liveRetryDelay(int attempts) => attempts < liveRetries ? Duration(seconds: 2 * (attempts + 1)) : null;

enum FailureStep { note, ignore, show, trySwitch }

/// What a stream failing means for the player. Without a starter (Live, offline, a pasted magnet) it always shows:
/// nothing else would tell the viewer. During a switch it is noted; during a start or Retry that attempt reports its
/// own outcome, and this is the old stream's late error.
FailureStep onStreamFailure({required bool hasStarter, required bool switching, required bool starting,
    required bool retrying, required bool noMoreStreams, required int switches}) {
  if (!hasStarter) return FailureStep.show;
  if (switching) return FailureStep.note;
  if (starting || retrying) return FailureStep.ignore;
  return noMoreStreams || switches >= maxSwitches ? FailureStep.show : FailureStep.trySwitch;
}

/// Whether a slow stream should give way to the next one (design/autostream.md). Never offline, when no stream would
/// do better, and never while the viewer has paused.
bool switchDue({
  required bool online,
  required bool busy,
  required bool paused,
  required int switches,
  required bool repeatedStalls,
  required bool opening,
  required bool seeking,
  required Duration? waited,
}) {
  if (!online || busy || paused || switches >= maxSwitches) return false;
  if (repeatedStalls) return true;
  return waited != null && waited >= (opening ? openLimit : seeking ? seekLimit : stallLimit);
}
