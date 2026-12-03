import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/hover_icon.dart';
import '../theme.dart';

/// Win32 hit-test codes the native side resizes from.
abstract final class PipEdge {
  static const left = 10, right = 11, top = 12, topLeft = 13, topRight = 14,
      bottom = 15, bottomLeft = 16, bottomRight = 17;
}

/// The desktop mini player's controls over the video. The picture stays clean
/// until the pointer is over it; then Back to full window, Close and
/// Play/Pause fade in. Drag anywhere moves the window, the edges resize it,
/// a double-click or Esc returns to the full window and Space plays/pauses.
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
    this.failed = false,
    super.key,
  });

  final bool playing, failed;
  final Duration position, duration;
  final VoidCallback onToggle, onExpand, onClose, onDrag;
  final ValueChanged<int> onResize;

  @override
  State<DesktopPipControls> createState() => _DesktopPipControlsState();
}

class _DesktopPipControlsState extends State<DesktopPipControls> {
  static const _edge = 6.0, _corner = 14.0;
  bool _shown = false;
  Timer? _hide;

  void _reveal() {
    _hide?.cancel();
    if (!_shown) setState(() => _shown = true);
    _hide = Timer(const Duration(seconds: 2), _conceal);
  }

  void _conceal() {
    _hide?.cancel();
    if (mounted && _shown) setState(() => _shown = false);
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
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

  Widget _button(IconData icon, String label, VoidCallback onPressed) => HoverIcon(
    child: IconButton(
      tooltip: label,
      onPressed: () {
        onPressed();
        _reveal();
      },
      icon: Icon(icon, size: 20, color: FlickTokens.textPrimary),
    ),
  );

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
    final shown = _shown || widget.failed || !widget.playing;
    final progress = widget.duration > Duration.zero
        ? (widget.position.inMilliseconds / widget.duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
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
        : DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: FlickTokens.surface1.withValues(alpha: 0.6)),
            child: _button(widget.playing ? Icons.pause : Icons.play_arrow_rounded,
              widget.playing ? 'Pause' : 'Play', widget.onToggle))),
      if (!widget.failed && widget.duration > Duration.zero)
        Positioned(left: 0, right: 0, bottom: 0, child: ExcludeSemantics(
          child: Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(
            widthFactor: progress,
            child: const SizedBox(height: 3, child: ColoredBox(color: FlickTokens.progress)))))),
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
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration,
            child: IgnorePointer(ignoring: !shown,
              child: ExcludeSemantics(excluding: !shown, child: chrome)),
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
