import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'screens/player_tools.dart';

/// System back and the notification shade own this much of each screen edge.
const swipeEdge = 24.0;

/// How far a finger travels before a swipe commits to a direction.
const swipeHysteresis = 12.0;

/// The share of the screen's height that covers the whole level range.
const swipeRange = 0.6;

/// How long the level stays up after the finger lifts.
const swipeHudLinger = Duration(milliseconds: 600);

/// Levels are written in steps of this, so a drag doesn't call out on every touch event.
const _writeSteps = 200;

/// What a touch at [p] would control, or null if it can't start a swipe there.
/// [top] and [bottom] are the heights of the bars.
GestureKind? swipeZone(Offset p, Size size, {required double top, required double bottom}) {
  if (p.dx < swipeEdge || p.dx > size.width - swipeEdge) return null;
  if (p.dy < math.max(top, swipeEdge) || p.dy > size.height - math.max(bottom, swipeEdge)) return null;
  return p.dx < size.width / 2 ? GestureKind.brightness : GestureKind.volume;
}

enum SwipeIntent { undecided, vertical, sideways }

/// Reads a finger's travel from where it landed.
SwipeIntent swipeIntent(Offset travel) {
  final x = travel.dx.abs(), y = travel.dy.abs();
  if (x <= swipeHysteresis && y <= swipeHysteresis) return SwipeIntent.undecided;
  return y > x ? SwipeIntent.vertical : SwipeIntent.sideways;
}

/// [level] after moving [dy] logical pixels on a screen [height] tall. Up raises it.
double swipeLevel(double level, double dy, double height) => (level - dy / (height * swipeRange)).clamp(0.0, 1.0);

String swipeAnnouncement(GestureKind kind, double level) =>
    '${kind == GestureKind.brightness ? 'Brightness' : 'Volume'} ${(level * 100).round()}%';

typedef SwipeHudView = ({GestureKind kind, double level, bool visible});

/// Follows one finger from raw pointer events and turns it into a level.
///
/// This stays out of the gesture arena on purpose. media_kit's controls always
/// register their own vertical drag, with the device's touch slop, which is
/// smaller than [swipeHysteresis] on Android: a recognizer of ours would lose
/// every time. Raw events also leave taps and double taps alone.
class SwipeControl {
  SwipeControl({required this.enabled, required this.read, required this.write, required this.announce, required this.onCommit});

  /// Asked when a finger lands.
  final bool Function() enabled;

  /// The level when a swipe starts; null means this one can't be changed.
  final Future<double?> Function(GestureKind) read;
  final void Function(GestureKind, double) write;
  final void Function(String) announce;

  /// The finger is a swipe, so it is no longer a tap.
  final void Function(int pointer) onCommit;

  /// Null until the first swipe.
  final hud = ValueNotifier<SwipeHudView?>(null);

  int? _pointer;
  GestureKind _kind = GestureKind.volume;
  Offset _origin = Offset.zero, _last = Offset.zero;
  double _height = 1;
  bool _swiping = false;

  double? _level;
  int _written = 0;

  /// Travel while the starting level is on its way back from the native side.
  double _pending = 0;

  /// Tells a late read that its swipe has ended.
  int _session = 0;
  Timer? _hide;

  void down(PointerDownEvent event, Size size, {required double top, required double bottom}) {
    if (_pointer != null) {
      // A second finger: an undecided touch isn't a swipe, and one under way carries on.
      if (!_swiping) _pointer = null;
      return;
    }
    if (event.kind != PointerDeviceKind.touch || !enabled()) return;
    final kind = swipeZone(event.localPosition, size, top: top, bottom: bottom);
    if (kind == null) return;
    _pointer = event.pointer;
    _kind = kind;
    _origin = _last = event.localPosition;
    _height = size.height;
  }

  void move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final at = event.localPosition;
    if (_swiping) {
      final dy = at.dy - _last.dy;
      _last = at;
      if (_level == null) {
        _pending += dy;
      } else {
        _apply(dy);
      }
      return;
    }
    switch (swipeIntent(at - _origin)) {
      case SwipeIntent.undecided:
        return;
      case SwipeIntent.sideways:
        _pointer = null;
      case SwipeIntent.vertical:
        // Tracks from here, so the level doesn't jump by the hysteresis.
        _last = at;
        _begin(event.pointer);
    }
  }

  void up(PointerUpEvent event) => _release(event.pointer);
  void cancel(PointerCancelEvent event) => _release(event.pointer);

  void _begin(int pointer) {
    _swiping = true;
    _level = null;
    _pending = 0;
    _hide?.cancel();
    onCommit(pointer);
    final session = ++_session;
    read(_kind).then((level) {
      if (session != _session || level == null) return;
      _level = level.clamp(0.0, 1.0);
      _written = _step(_level!);
      _apply(_pending);
    });
  }

  int _step(double level) => (level * _writeSteps).round();

  void _apply(double dy) {
    final level = _level = swipeLevel(_level!, dy, _height);
    final step = _step(level);
    if (step != _written) {
      _written = step;
      write(_kind, level);
    }
    hud.value = (kind: _kind, level: level, visible: true);
  }

  void _release(int pointer) {
    if (pointer != _pointer) return;
    _pointer = null;
    if (!_swiping) return;
    _swiping = false;
    _session++;
    final level = _level;
    if (level == null) return;
    announce(swipeAnnouncement(_kind, level));
    _hide = Timer(swipeHudLinger, () => hud.value = (kind: _kind, level: level, visible: false));
  }

  void dispose() {
    _session++;
    _hide?.cancel();
    hud.dispose();
  }
}

/// The level while dragging, over the player.
class SwipeHud extends StatelessWidget {
  const SwipeHud(this.control, {super.key});

  final SwipeControl control;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: control.hud,
    builder: (_, view, _) => view == null
        ? const SizedBox.shrink()
        : GestureHud(kind: view.kind, level: view.level, visible: view.visible),
  );
}

/// The activity window's brightness, which only lasts while the player is open.
class ScreenBrightness {
  /// Moving to the next episode closes one player just as another opens, and
  /// the viewer in a dark room shouldn't get the system brightness back in between.
  static const handoff = Duration(seconds: 2);

  static const _channel = MethodChannel('flick/brightness');

  int _players = 0;
  bool _changed = false;
  Timer? _restore;

  void open() {
    _players++;
    _restore?.cancel();
  }

  void close() {
    _players--;
    if (_players > 0 || !_changed) return;
    _restore = Timer(handoff, () {
      _changed = false;
      _send(-1);
    });
  }

  /// The current level, or null if the device won't say. A swipe then does nothing.
  Future<double?> read() async {
    try {
      return (await _channel.invokeMethod<num>('get'))?.toDouble();
    } on PlatformException catch (e) {
      debugPrint('brightness: $e');
    } on MissingPluginException catch (e) {
      debugPrint('brightness: $e');
    }
    return null;
  }

  void write(double level) {
    _changed = true;
    _send(level);
  }

  Future<void> _send(double level) async {
    try {
      await _channel.invokeMethod<void>('set', level);
    } on PlatformException catch (e) {
      debugPrint('brightness: $e');
    } on MissingPluginException catch (e) {
      debugPrint('brightness: $e');
    }
  }
}

final screenBrightness = ScreenBrightness();
