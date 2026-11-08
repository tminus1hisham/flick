import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../touch_lock.dart';
import 'player_tools.dart';

/// [TouchLock] on screen: takes every touch and refuses Back for the route it is in.
/// The player has one over its page and one inside media_kit's fullscreen route,
/// because that route sits above the page and Up Next sits outside its controls.
class TouchLockLayer extends StatefulWidget {
  const TouchLockLayer({required this.lock, this.pip = false, super.key});

  final TouchLock lock;
  final bool pip;

  @override
  State<TouchLockLayer> createState() => _TouchLockLayerState();
}

class _TouchLockLayerState extends State<TouchLockLayer> {
  late final _guard = _BackGuard(widget.lock);
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    _route?.unregisterPopEntry(_guard);
    _route = route;
    route?.registerPopEntry(_guard);
  }

  @override
  void dispose() {
    _route?.unregisterPopEntry(_guard);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.lock,
    builder: (_, _) => lockShown(locked: widget.lock.locked, pip: widget.pip)
        ? LockOverlay(chipVisible: widget.lock.chipVisible, onTouch: widget.lock.touch, onUnlock: widget.lock.unlock)
        : const SizedBox.shrink(),
  );
}

/// Not a PopScope: that reads canPop when it rebuilds, and the player exits
/// fullscreen in the same tick it unlocks or decides to leave.
class _BackGuard extends PopEntry<Object?> {
  _BackGuard(this.lock);

  final TouchLock lock;

  @override
  ValueListenable<bool> get canPopNotifier => lock.canPop;

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop) lock.touch();
  }
}
