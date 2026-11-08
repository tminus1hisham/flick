// The sleep timer: pure logic with an injected clock. Spec: design/player-tools.md.

enum SleepChoice {
  off('Off'),
  min15('15 min', Duration(minutes: 15)),
  min30('30 min', Duration(minutes: 30)),
  min60('60 min', Duration(minutes: 60)),
  min90('90 min', Duration(minutes: 90)),
  endOfVideo('End of this video');

  const SleepChoice(this.label, [this.length]);
  final String label;
  final Duration? length;
}

/// A live broadcast has no end to stop at.
List<SleepChoice> sleepChoices({required bool live}) =>
    [for (final c in SleepChoice.values) if (!live || c != SleepChoice.endOfVideo) c];

/// The volume fades to nothing over this much of the end.
const sleepFadeLength = Duration(seconds: 30);

/// "4:59" or "1:30:00", rounded up so a fresh 15 min reads 15:00 and 0:00 only shows at the end.
String sleepLeftLabel(Duration left) {
  final total = (left.inMicroseconds / Duration.microsecondsPerSecond).ceil();
  final minutes = (total ~/ 60 % 60).toString().padLeft(total >= 3600 ? 2 : 1, '0');
  final seconds = (total % 60).toString().padLeft(2, '0');
  return total >= 3600 ? '${total ~/ 3600}:$minutes:$seconds' : '$minutes:$seconds';
}

/// Session-only, not tied to one player, so it survives moving to the next episode.
final sleepTimer = SleepTimer();

class SleepTimer {
  SleepTimer({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  SleepChoice _choice = SleepChoice.off;
  DateTime? _deadline;
  bool _ended = false, _handingOff = false;

  SleepChoice get choice => _choice;

  void choose(SleepChoice choice) {
    final length = choice.length;
    _choice = choice;
    _ended = false;
    _deadline = length == null ? null : _clock().add(length);
  }

  /// Time left on a countdown; null when there is no deadline.
  Duration? get left {
    final deadline = _deadline;
    if (deadline == null) return null;
    final left = deadline.difference(_clock());
    return left.isNegative ? Duration.zero : left;
  }

  bool get expired => left == Duration.zero;

  /// What to multiply the volume by: 1 until the last [sleepFadeLength], then down to 0 in a straight line.
  double get level {
    final left = this.left;
    if (left == null || left >= sleepFadeLength) return 1;
    return left.inMicroseconds / sleepFadeLength.inMicroseconds;
  }

  /// "End of this video" stops Up Next's countdown and autoplay, and the movie queue's.
  bool allowsAutoplay(bool setting) => setting && _choice != SleepChoice.endOfVideo;

  /// The video reached its genuine end. True once, for the one message. The choice stays, so nothing can autoplay
  /// past this end, until the next player opens.
  bool videoEnded() {
    if (_choice != SleepChoice.endOfVideo || _ended) return false;
    return _ended = true;
  }

  /// This player is leaving for the next video. A deadline that passes between the two must still stop the next one,
  /// or a viewer already asleep gets the rest of the season.
  void handOff() => _handingOff = true;

  /// Between [handOff] and the next player. The outgoing player stays alive for a moment and must not act on the
  /// timer: firing there would turn it off and leave the next video playing.
  bool get handingOff => _handingOff;

  /// A player opened. A deadline that ran out while nothing was playing no longer means anything.
  void opened({required bool live}) {
    final handedOff = _handingOff;
    _handingOff = false;
    final staleEnd = _ended || (live && _choice == SleepChoice.endOfVideo);
    if (staleEnd || (!handedOff && expired)) choose(SleepChoice.off);
  }
}

/// One player's side of the fade: remembers the volume to come back to.
class SleepFade {
  double? _base;

  /// The viewer's volume while fading; null when not fading.
  double? get base => _base;

  /// The volume to write for this [level], or null for nothing to write. Back at level 1 (turned off, or a longer
  /// time chosen) it answers the volume to restore.
  double? step(double level, double current) {
    if (level >= 1) return end();
    final base = _base ??= current;
    return base * level;
  }

  /// The viewer set [volume]: it becomes the new base, and the answer is what to write right now.
  double adjust(double volume, double level) {
    if (_base == null) return volume;
    _base = volume;
    return volume * level;
  }

  /// Stops fading. Answers the volume to restore, if there was a fade.
  double? end() {
    final base = _base;
    _base = null;
    return base;
  }
}
