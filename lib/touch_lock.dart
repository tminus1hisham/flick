import 'dart:async';

import 'package:flutter/foundation.dart';

/// Whether the lock's layer takes touches right now. Hidden in picture-in-picture,
/// where the window has no controls to protect; the lock returns with the full screen.
bool lockShown({required bool locked, required bool pip}) => locked && !pip;

/// The player's touch lock. Spec: design/player-tools.md.
///
/// `play` shares one across the videos it moves through, so the lock survives an
/// automatic next-episode handoff and ends with that call, when the viewer leaves
/// playback. It notifies rather than relying on the screen's setState, which never
/// reaches media_kit's fullscreen route. Never disposed: a route's exit animation
/// outlives its owner, and nothing holds it afterwards but a chip timer of at most 3 s.
class TouchLock extends ChangeNotifier {
  /// How long a touch shows the chip.
  static const chipTime = Duration(seconds: 3);

  bool _locked = false, _chip = false, _leaving = false;
  Timer? _chipTimer;
  final _canPop = ValueNotifier(true);

  bool get locked => _locked;

  /// The chip is showing, so it can be held.
  bool get chipVisible => _chip;

  /// False while Back must be refused. The route reads it synchronously, so it is
  /// right in the same tick as [unlock] or [leave], with no rebuild in between.
  ValueListenable<bool> get canPop => _canPop;

  /// A refused Back still fires media_kit's onExitFullscreen, so the player has
  /// to know that nothing is really leaving.
  bool get holdsBack => _locked && !_leaving;

  void lock() {
    if (_locked) return;
    _locked = true;
    _sync();
    // Shown at once: otherwise locking looks as if nothing happened.
    touch();
  }

  void unlock() {
    _chipTimer?.cancel();
    if (!_locked) return;
    _locked = _chip = false;
    _sync();
    notifyListeners();
  }

  /// Any touch, or a refused Back: shows the chip and restarts its time.
  void touch() {
    if (!_locked) return;
    _chipTimer?.cancel();
    _chipTimer = Timer(chipTime, () {
      _chip = false;
      notifyListeners();
    });
    if (_chip) return;
    _chip = true;
    notifyListeners();
  }

  /// Runs an exit the app itself decided on, such as Up Next leaving fullscreen.
  /// media_kit leaves through maybePop, which the Back guard would refuse.
  Future<void> leave(Future<void>? Function() exit) async {
    _leaving = true;
    _sync();
    try {
      await exit();
    } finally {
      _leaving = false;
      _sync();
    }
  }

  void _sync() => _canPop.value = !holdsBack;
}
