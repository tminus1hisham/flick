import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'focus.dart';

/// True after a key press, false after a pointer press: the bar's focus marker shows only for keyboard and remote
/// users, so a mouse click never leaves a mark behind. Starts true, as a TV remote never sends a pointer.
ValueListenable<bool> get keyboardModality => _modality;
final _modality = ValueNotifier(true);

bool _key(KeyEvent event) {
  if (event is KeyDownEvent) _modality.value = true;
  return false;
}

void _pointer(PointerEvent event) {
  if (event is PointerDownEvent) _modality.value = false;
}

/// A player bar icon. No fill or ripple: the icon brightens on hover and dips when pressed; keyboard and remote focus
/// show two accent slashes either side. [open] marks the panel this button opened. Spec:
/// docs/superpowers/specs/2026-12-04-player-episodes-resume-design.md.
class PlayerBarButton extends StatefulWidget {
  const PlayerBarButton({required this.icon, required this.label, required this.onPressed, this.focusNode,
    this.disc = false, this.selected = false, this.open = false, super.key});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  /// Play/pause: a round 1 dp outline around the icon.
  final bool disc;

  /// A switch that is on (captions): the icon is accent.
  final bool selected;
  final bool open;

  @override
  State<PlayerBarButton> createState() => _PlayerBarButtonState();
}

class _PlayerBarButtonState extends State<PlayerBarButton> {
  FocusNode? _own;
  bool _hover = false, _pressed = false;

  // Own closures: the pointer router keys routes by identity, so a shared function would be removed for every
  // button when the first one is disposed.
  late final _onKey = (KeyEvent event) => _key(event);
  late final _onPointer = (PointerEvent event) => _pointer(event);

  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode(debugLabel: widget.label));

  void _changed() { if (mounted) setState(() {}); }

  @override
  void initState() {
    super.initState();
    // Each button listens while mounted, so nothing outlives the player.
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _node.addListener(_changed);
    _modality.addListener(_changed);
  }

  @override
  void didUpdateWidget(PlayerBarButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.focusNode ?? _own;
    if (old != _node) { old?.removeListener(_changed); _node.addListener(_changed); }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _node.removeListener(_changed);
    _modality.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  void _press(bool down) { if (_pressed != down) setState(() => _pressed = down); }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final still = MediaQuery.disableAnimationsOf(context);
    final marked = enabled && _node.hasFocus && _modality.value;
    final pressed = enabled && _pressed;
    final color = !enabled ? FlickTokens.textSecondary.withValues(alpha: 0.38)
        : widget.selected ? FlickTokens.accent
        : pressed && still ? FlickTokens.textPrimary.withValues(alpha: 0.8)
        : _hover || marked || pressed ? FlickTokens.textPrimary
        : FlickTokens.textSecondary;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() { _hover = false; _pressed = false; }),
      child: Listener(
        onPointerDown: (_) => _press(true),
        onPointerUp: (_) => _press(false),
        onPointerCancel: (_) => _press(false),
        child: FocusFrame.button(focusNode: _node, semanticLabel: widget.label, onActivate: widget.onPressed,
          iconOnly: true, painted: false, radius: widget.disc ? FlickTokens.minTouchTarget : FlickTokens.controlRadius,
          child: SizedBox.square(dimension: FlickTokens.minTouchTarget, child: Stack(alignment: Alignment.center, children: [
            if (widget.disc) Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle,
              border: Border.all(color: FlickTokens.outline)))),
            AnimatedScale(
              scale: pressed && !still ? 0.92 : 1,
              duration: still ? Duration.zero : Duration(milliseconds: pressed ? 60 : 120),
              curve: FlickTokens.curveIn,
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: color),
                duration: still ? Duration.zero : FlickTokens.stateDuration,
                curve: FlickTokens.curveIn,
                builder: (_, color, _) => Icon(widget.icon, size: 20, color: color),
              ),
            ),
            if (marked) ...const [
              Positioned(left: 2, child: SlashMarker()),
              Positioned(right: 2, child: SlashMarker()),
            ],
            if (widget.open) const Positioned(bottom: 2, child: SizedBox(height: 8, child: FittedBox(child: SlashMarker()))),
          ])),
        ),
      ),
    );
  }
}
