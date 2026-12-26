import 'package:flutter/gestures.dart' show kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state.dart';
import '../theme.dart';
import 'focus.dart';

/// TV targets exclude the Windows desktop shell.
bool tvTarget(BuildContext c) => c.tv && !device.desktop;

/// The tooltip to use everywhere: the control inside reads itself out, so [message] is only drawn. [child] needs its own
/// node: Flutter ties the tooltip to the nearest one, and where siblings share it, or it is merged or excluded away,
/// Windows rejects the page's accessibility updates until Flick restarts (test/semantics_tree_test.dart). So never put
/// this inside MergeSemantics or excluded semantics.
class FlickTooltip extends StatelessWidget {
  const FlickTooltip({required this.message, required this.child, super.key});

  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(container: true, child: Tooltip(message: message, excludeFromSemantics: true, child: child));
}

/// Pointer-only press feedback for a child that owns activation.
class Pressable extends StatefulWidget {
  const Pressable({required this.child, required this.enabled, super.key});

  final Widget child;
  final bool enabled;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  final _pointers = <int>{};

  bool get _held => widget.enabled && _pointers.isNotEmpty;

  @override
  void didUpdateWidget(Pressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _pointers.clear();
  }

  void _down(PointerDownEvent event) {
    if (!widget.enabled || event.buttons & kPrimaryMouseButton == 0) return;
    setState(() => _pointers.add(event.pointer));
  }

  void _release(PointerEvent event) {
    if (!_pointers.contains(event.pointer)) return;
    setState(() => _pointers.remove(event.pointer));
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedScale(
        scale: _held && !reduced ? FlickTokens.pressScale : 1,
        duration: reduced ? Duration.zero : _held ? FlickTokens.pressDuration : FlickTokens.releaseDuration,
        curve: FlickTokens.curveEmphasis,
        child: Opacity(
          opacity: reduced && _held ? 0.9 : 1,
          child: widget.child,
        ),
      ),
    );
  }
}

/// The button's visual role.
enum FlickButtonKind { primary, secondary, quiet, dangerQuiet, danger, play }

/// A shared button with quiet focus feedback and stable busy geometry.
class FlickButton extends StatefulWidget {
  const FlickButton(
    this.label, {
    required this.onPressed,
    this.kind = FlickButtonKind.secondary,
    this.icon,
    this.busy = false,
    this.busyLabel,
    this.semanticsLabel,
    this.tooltip,
    this.toggled,
    this.onAccessibilityFocus,
    this.autofocus = false,
    this.focusNode,
    this.notice = false,
    super.key,
  }) : _iconOnly = false,
       assert(kind != FlickButtonKind.play, 'Use FlickButton.icon for play controls.');

  const FlickButton.icon(
    IconData this.icon, {
    required this.onPressed,
    required this.label,
    this.kind = FlickButtonKind.quiet,
    this.busy = false,
    this.busyLabel,
    this.semanticsLabel,
    this.tooltip,
    this.toggled,
    this.onAccessibilityFocus,
    this.autofocus = false,
    this.focusNode,
    this.notice = false,
    super.key,
  }) : _iconOnly = true;

  final String label;
  final VoidCallback? onPressed;
  final FlickButtonKind kind;
  final IconData? icon;
  final bool busy;
  final String? busyLabel;
  final String? semanticsLabel;
  final String? tooltip;

  /// Reads as a switch when set.
  final bool? toggled;
  final VoidCallback? onAccessibilityFocus;
  final bool autofocus;
  final FocusNode? focusNode;
  final bool notice;
  final bool _iconOnly;

  @override
  State<FlickButton> createState() => _FlickButtonState();
}

class _FlickButtonState extends State<FlickButton> {
  bool get _enabled => widget.busy || widget.onPressed != null;

  void _activate({bool pointer = false}) {
    if (widget.busy || widget.onPressed == null) return;
    if (pointer && widget.kind == FlickButtonKind.primary && !device.tv && !device.desktop) {
      HapticFeedback.selectionClick();
    }
    widget.onPressed!();
  }

  bool get _isQuiet => widget.kind == FlickButtonKind.quiet || widget.kind == FlickButtonKind.dangerQuiet;

  Color get _fill => switch (widget.kind) {
    FlickButtonKind.primary => FlickTokens.accent,
    FlickButtonKind.secondary => FlickTokens.surface2,
    FlickButtonKind.quiet || FlickButtonKind.dangerQuiet => Colors.transparent,
    FlickButtonKind.danger => FlickTokens.danger,
    FlickButtonKind.play => FlickTokens.playBg,
  };

  Color get _foreground => switch (widget.kind) {
    FlickButtonKind.primary => FlickTokens.onAccent,
    FlickButtonKind.secondary || FlickButtonKind.quiet => FlickTokens.textPrimary,
    FlickButtonKind.dangerQuiet => FlickTokens.danger,
    FlickButtonKind.danger => FlickTokens.background,
    FlickButtonKind.play => FlickTokens.playFg,
  };

  Widget _idleContent(bool tv) {
    final iconSize = device.desktop ? 20.0 : 24.0;
    if (widget._iconOnly) {
      return Icon(widget.icon!, size: iconSize, color: _foreground);
    }
    final text = Text(
      widget.label,
      textAlign: _isQuiet ? TextAlign.start : TextAlign.center,
      style: (tv ? FlickTv.body.copyWith(fontWeight: FontWeight.w700) : FlickText.button).copyWith(color: _foreground),
    );
    if (widget.icon == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(widget.icon, size: iconSize, color: _foreground),
        const SizedBox(width: FlickTokens.grid * 2),
        Flexible(child: text),
      ],
    );
  }

  // The idle content always stays in layout (faded out while busy), so busy holds its size with one copy of the
  // label: a hidden duplicate would make every `find.text` ambiguous.
  Widget _content(bool tv) {
    return Stack(
      alignment: Alignment.center,
      children: [
        AnimatedOpacity(
          opacity: widget.busy ? 0 : 1,
          duration: FlickTokens.artworkFadeDuration,
          curve: FlickTokens.curveEmphasis,
          child: _idleContent(tv),
        ),
        // Mounted only while busy (and its fade-out), so idle buttons hold no animation.
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: FlickTokens.artworkFadeDuration,
            switchInCurve: FlickTokens.curveEmphasis,
            switchOutCurve: FlickTokens.curveEmphasis.flipped,
            child: widget.busy
                ? Center(key: const ValueKey('busy'), child: SprocketMark(color: _foreground))
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tv = tvTarget(context);
    final target = tv ? FlickTokens.minTouchTarget + FlickTokens.grid * 4 : FlickTokens.minTouchTarget;
    final play = widget.kind == FlickButtonKind.play;
    final radius = play ? target / 2 : FlickTokens.buttonRadius;
    final minWidth = widget.notice ? (tv ? 120.0 : 88.0) : target;

    Widget surface;
    if (widget._iconOnly) {
      final visual = device.desktop && !play ? FlickTokens.grid * 8 : target;
      surface = ConstrainedBox(
        constraints: BoxConstraints(minWidth: minWidth, minHeight: target),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            width: visual,
            height: visual,
            decoration: BoxDecoration(color: _fill, borderRadius: BorderRadius.circular(radius)),
            alignment: Alignment.center,
            child: _content(tv),
          ),
        ),
      );
    } else {
      surface = Container(
        constraints: BoxConstraints(minWidth: minWidth, minHeight: target),
        padding: EdgeInsets.symmetric(
          horizontal: _isQuiet ? FlickTokens.grid * 3 : FlickTokens.grid * 4,
          vertical: FlickTokens.grid * 2,
        ),
        decoration: BoxDecoration(color: _fill, borderRadius: BorderRadius.circular(radius)),
        child: Center(widthFactor: 1, heightFactor: 1, child: _content(tv)),
      );
    }
    surface = ExcludeSemantics(child: surface);

    Widget button = ExcludeFocus(
      excluding: !_enabled,
      child: IgnorePointer(
        ignoring: !_enabled,
        child: Pressable(
          enabled: _enabled && !widget.busy,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => _activate(pointer: true),
            child: FocusFrame(
              outline: false,
              lift: tv,
              radius: radius,
              tint: play ? FlickTokens.focusFillOnLight : FlickTokens.focusFill,
              plate: !_isQuiet,
              focusNode: widget.focusNode,
              autofocus: widget.autofocus && _enabled,
              onActivate: _enabled ? _activate : null,
              child: surface,
            ),
          ),
        ),
      ),
    );

    button = Opacity(opacity: _enabled ? 1 : 0.38, child: button);
    // One node: the label and state from here, focusable/focused from the frame's Focus (otherwise a second node).
    button = MergeSemantics(child: Semantics(
      container: true,
      button: true,
      enabled: _enabled,
      toggled: widget.toggled,
      onDidGainAccessibilityFocus: widget.onAccessibilityFocus,
      label: widget.busy ? widget.busyLabel ?? '${widget.label}, busy' : widget.semanticsLabel ?? widget.label,
      onTap: _enabled ? _activate : null,
      tooltip: device.desktop ? widget.tooltip : null,
      // Not excluded: FocusFrame's Focus reports focusable/focused so Narrator and TalkBack follow Tab and the remote.
      // Only the visual content is excluded, so the label is read once.
      child: button,
    ));
    // Every platform, like Material's IconButton (long-press on touch); semantics carry it on desktop only.
    return widget.tooltip == null ? button : FlickTooltip(message: widget.tooltip!, child: button);
  }
}

/// Three advancing film perforations; still when motion is reduced.
class SprocketMark extends StatefulWidget {
  const SprocketMark({required this.color, super.key});

  final Color color;

  @override
  State<SprocketMark> createState() => _SprocketMarkState();
}

class _SprocketMarkState extends State<SprocketMark> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: FlickTokens.busyStep * 3);
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => CustomPaint(
          size: const Size(25.5, 5.5),
          painter: _SprocketPainter(widget.color, _reduced ? 0 : (_controller.value * 3).floor() % 3),
        ),
      ),
    );
  }
}

class _SprocketPainter extends CustomPainter {
  const _SprocketPainter(this.color, this.step);

  final Color color;
  final int step;

  @override
  void paint(Canvas canvas, Size size) {
    const opacities = [1.0, 0.675, 0.35];
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var i = 0; i < 3; i++) {
      paint.color = color.withValues(alpha: color.a * opacities[(i - step + 3) % 3]);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0.75 + i * 9, 0.75, 6, 4), const Radius.circular(1)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SprocketPainter oldDelegate) => oldDelegate.color != color || oldDelegate.step != step;
}
