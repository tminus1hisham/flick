import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/pressable.dart';
import '../player_keys.dart';
import '../theme.dart';

/// Win32 hit-test codes the native side resizes from.
abstract final class PipEdge {
  static const left = 10, right = 11, top = 12, topLeft = 13, topRight = 14,
      bottom = 15, bottomLeft = 16, bottomRight = 17;
}

/// The desktop mini player's controls over the video. The picture stays clean
/// until the pointer is over it; then Back to full window, Close, Play/Pause,
/// the 10 second buttons and the seek bar fade in. Drag anywhere else moves the
/// window, the edges resize it, a double-click or Esc returns to the full
/// window, Space plays/pauses and Left/Right seek 10 seconds.
class DesktopPipControls extends StatefulWidget {
  const DesktopPipControls({
    required this.playing,
    required this.position,
    required this.duration,
    required this.onToggle,
    required this.onExpand,
    required this.onClose,
    required this.onDrag,
    required this.onResize,
    this.onNudge,
    this.onSeek,
    this.pending = 0,
    this.failed = false,
    super.key,
  });

  final bool playing, failed;
  final Duration position, duration;
  final VoidCallback onToggle, onExpand, onClose, onDrag;
  final ValueChanged<int> onResize;

  /// Seeks by seconds; null when the stream cannot seek.
  final ValueChanged<int>? onNudge;

  /// Seeks to a point on the bar; null hides it (Live).
  final ValueChanged<Duration>? onSeek;

  /// Seconds the current run of nudges will move, 0 when none is pending.
  final int pending;

  @override
  State<DesktopPipControls> createState() => _DesktopPipControlsState();
}

class _DesktopPipControlsState extends State<DesktopPipControls> {
  static const _edge = 6.0, _corner = 14.0;
  bool _shown = false;
  Timer? _hide;
  Duration? _scrub;

  void _reveal() {
    _hide?.cancel();
    if (!_shown) setState(() => _shown = true);
    _hide = Timer(const Duration(seconds: 2), _conceal);
  }

  void _conceal() {
    _hide?.cancel();
    if (!mounted || !_shown) return;
    // Before its button goes, as in TvPlayerControls: the fade keeps the buttons' semantics until then.
    Tooltip.dismissAllToolTips();
    setState(() => _shown = false);
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final step = event.logicalKey == LogicalKeyboardKey.arrowLeft
        ? -10
        : event.logicalKey == LogicalKeyboardKey.arrowRight ? 10 : 0;
    if (step != 0 && event is! KeyUpEvent && widget.onNudge != null) {
      widget.onNudge!(step);
      _reveal();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.space) {
      widget.onToggle();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onExpand();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _button(IconData icon, String label, VoidCallback onPressed, {FlickButtonKind kind = FlickButtonKind.quiet}) => FlickButton.icon(
    icon,
    label: label,
    tooltip: label,
    kind: kind,
    onPressed: () {
      onPressed();
      _reveal();
    },
  );

  Widget _disc(IconData icon, String label, VoidCallback onPressed) => DecoratedBox(
    decoration: BoxDecoration(shape: BoxShape.circle,
      color: FlickTokens.surface1.withValues(alpha: 0.6)),
    child: _button(icon, label, onPressed),
  );

  Duration _at(double x, double width) {
    final end = widget.duration - const Duration(seconds: 1);
    if (end <= Duration.zero) return Duration.zero;
    return end * (x / width).clamp(0.0, 1.0);
  }

  void _commitScrub() {
    final target = _scrub;
    setState(() => _scrub = null);
    if (target != null) widget.onSeek?.call(target);
    _reveal();
  }

  Widget _timeline() {
    final position = _scrub ?? widget.position;
    final progress = (position.inMilliseconds / widget.duration.inMilliseconds).clamp(0.0, 1.0);
    final nudge = widget.onNudge;
    return Row(children: [
      ExcludeSemantics(child: Text('${playerTime(position)} / ${playerTime(widget.duration)}',
        style: monoStyle.copyWith(fontSize: 11, color: FlickTokens.textPrimary))),
      const SizedBox(width: 8),
      Expanded(child: Semantics(
        slider: true,
        label: 'Seek',
        value: '${playerTime(position)} of ${playerTime(widget.duration)}',
        increasedValue: playerTime(position + const Duration(seconds: 10)),
        decreasedValue: playerTime(position - const Duration(seconds: 10)),
        onIncrease: nudge == null ? null : () => nudge(10),
        onDecrease: nudge == null ? null : () => nudge(-10),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: LayoutBuilder(builder: (context, box) => GestureDetector(
            key: const ValueKey('pip-timeline'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (d) {
              widget.onSeek?.call(_at(d.localPosition.dx, box.maxWidth));
              _reveal();
            },
            onHorizontalDragStart: (d) => setState(() => _scrub = _at(d.localPosition.dx, box.maxWidth)),
            onHorizontalDragUpdate: (d) => setState(() => _scrub = _at(d.localPosition.dx, box.maxWidth)),
            onHorizontalDragEnd: (_) => _commitScrub(),
            onHorizontalDragCancel: () => setState(() => _scrub = null),
            child: SizedBox(height: 32, child: Center(child: SizedBox(height: 4, child: Stack(children: [
              const Positioned.fill(child: ColoredBox(color: FlickTokens.outline)),
              Align(alignment: Alignment.centerLeft, child: SizedBox(width: box.maxWidth * progress, height: 4,
                child: const ColoredBox(color: FlickTokens.progress))),
            ])))),
          )),
        ),
      )),
    ]);
  }

  Widget _resizer(int edge, MouseCursor cursor) => MouseRegion(
    cursor: cursor,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onPanStart: (_) => widget.onResize(edge),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final shown = _shown || widget.failed || !widget.playing || _scrub != null || widget.pending != 0;
    final nudge = widget.onNudge;
    final chrome = Stack(children: [
      Positioned.fill(child: IgnorePointer(child: DecoratedBox(
        decoration: BoxDecoration(gradient: context.flick.scrimTop)))),
      Positioned.fill(child: IgnorePointer(child: DecoratedBox(
        decoration: BoxDecoration(gradient: context.flick.scrimBottom)))),
      Positioned(left: 4, top: 4,
        child: _button(Icons.open_in_full, 'Back to full window', widget.onExpand)),
      Positioned(right: 4, top: 4, child: _button(Icons.close, 'Close player', widget.onClose)),
      Center(child: widget.failed
        ? Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text("Playback stopped. Open the full window to retry.",
              textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: FlickText.body.copyWith(color: FlickTokens.textPrimary)))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (nudge != null) ...[
              _disc(Icons.replay_10, 'Back 10 seconds', () => nudge(-10)),
              const SizedBox(width: 12),
            ],
            KeyedSubtree(key: const ValueKey('pip-play'),
              child: _button(widget.playing ? Icons.pause : Icons.play_arrow_rounded,
                widget.playing ? 'Pause' : 'Play', widget.onToggle, kind: FlickButtonKind.play)),
            if (nudge != null) ...[
              const SizedBox(width: 12),
              _disc(Icons.forward_10, 'Forward 10 seconds', () => nudge(10)),
            ],
          ])),
      if (!widget.failed && widget.pending != 0)
        Positioned(left: 0, right: 0, top: 16, child: IgnorePointer(child: Center(
          child: Text('${widget.pending > 0 ? '+' : ''}${widget.pending} s',
            style: monoStyle.copyWith(fontSize: 13, color: FlickTokens.textPrimary))))),
      if (!widget.failed && widget.onSeek != null && widget.duration > Duration.zero)
        Positioned(left: _corner, right: _corner, bottom: _edge, child: _timeline()),
    ]);
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: MouseRegion(
        onHover: (_) => _reveal(),
        onExit: (_) => _conceal(),
        child: Stack(children: [
          Positioned.fill(child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onPanStart: (_) => widget.onDrag(),
            onDoubleTap: widget.onExpand,
          )),
          Positioned.fill(child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: FlickTokens.stateDuration,
            child: IgnorePointer(ignoring: !shown, child: chrome),
          )),
          Positioned(left: 0, top: 0, bottom: 0, width: _edge,
            child: _resizer(PipEdge.left, SystemMouseCursors.resizeLeftRight)),
          Positioned(right: 0, top: 0, bottom: 0, width: _edge,
            child: _resizer(PipEdge.right, SystemMouseCursors.resizeLeftRight)),
          Positioned(left: 0, right: 0, top: 0, height: _edge,
            child: _resizer(PipEdge.top, SystemMouseCursors.resizeUpDown)),
          Positioned(left: 0, right: 0, bottom: 0, height: _edge,
            child: _resizer(PipEdge.bottom, SystemMouseCursors.resizeUpDown)),
          Positioned(left: 0, top: 0, width: _corner, height: _corner,
            child: _resizer(PipEdge.topLeft, SystemMouseCursors.resizeUpLeftDownRight)),
          Positioned(right: 0, top: 0, width: _corner, height: _corner,
            child: _resizer(PipEdge.topRight, SystemMouseCursors.resizeUpRightDownLeft)),
          Positioned(left: 0, bottom: 0, width: _corner, height: _corner,
            child: _resizer(PipEdge.bottomLeft, SystemMouseCursors.resizeUpRightDownLeft)),
          Positioned(right: 0, bottom: 0, width: _corner, height: _corner,
            child: _resizer(PipEdge.bottomRight, SystemMouseCursors.resizeUpLeftDownRight)),
        ]),
      ),
    );
  }
}
