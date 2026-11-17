import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/focus.dart';
import '../skip.dart';
import '../state.dart' show device;
import '../theme.dart';

/// Null [kind] hides it, with the last label kept through the exit.
class SkipButton extends StatefulWidget {
  const SkipButton({this.kind, this.onPressed, super.key});

  final SkipKind? kind;
  final VoidCallback? onPressed;

  @override
  State<SkipButton> createState() => _SkipButtonState();
}

class _SkipButtonState extends State<SkipButton> with SingleTickerProviderStateMixin {
  late final AnimationController _motion;
  late final CurvedAnimation _fade;
  SkipKind? _last;
  bool _down = false;

  @override
  void initState() {
    super.initState();
    _last = widget.kind;
    _motion = AnimationController(
      vsync: this,
      duration: FlickTokens.artworkFadeDuration,
      reverseDuration: FlickTokens.stateDuration,
      animationBehavior: AnimationBehavior.preserve,
    );
    _fade = CurvedAnimation(
      parent: _motion,
      curve: FlickTokens.curveIn,
      reverseCurve: FlickTokens.curveOut,
    );
    if (_last != null) _motion.forward();
  }

  @override
  void didUpdateWidget(SkipButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.kind != null) _last = widget.kind;
    if (widget.kind == null) {
      _down = false;
      _motion.reverse();
    } else if (oldWidget.kind == null) {
      _motion.forward();
    }
    if (widget.onPressed == null) _down = false;
  }

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  void _activate() {
    final action = widget.onPressed;
    if (widget.kind == null || action == null) return;
    if (!context.tv) HapticFeedback.lightImpact();
    action();
  }

  @override
  void dispose() {
    _fade.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.kind != null;
    final tv = context.tv;
    final still = MediaQuery.disableAnimationsOf(context);
    final enabled = visible && widget.onPressed != null;
    final touch = enabled && (!tv || device.desktop);
    final label = _last == SkipKind.recap ? 'Skip recap' : 'Skip intro';
    // Segments can abut, so the label can change while the button stays up.
    final title = AnimatedSwitcher(
      duration: FlickTokens.stateDuration,
      // The outgoing label takes no space, so the width moves as the labels fade.
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [for (final label in previous) Positioned(left: 0, child: label), ?current]),
      child: Text(label, key: ValueKey(label), style: (context.tv && !device.desktop ? FlickTv.card : FlickText.button).copyWith(color: FlickTokens.textPrimary)),
    );

    // The opaque cell keeps the accent legible on any frame; video shows through the label area.
    final card = Container(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(minWidth: FlickTokens.minTouchTarget, minHeight: FlickTokens.minTouchTarget),
      decoration: BoxDecoration(
        color: FlickTokens.surface1.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
        border: Border.all(color: FlickTokens.textPrimary, width: FlickTokens.grid / 4),
      ),
      child: IntrinsicHeight(child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Sized by the marker, which grows with the text, so the slash stays centred in it.
        const ColoredBox(color: FlickTokens.surface1, child: Padding(
          padding: EdgeInsets.symmetric(horizontal: FlickTokens.grid * 2),
          child: Center(widthFactor: 1, child: SlashMarker()),
        )),
        Flexible(child: Padding(
          padding: EdgeInsets.all(device.desktop ? 8 : FlickTokens.railGap),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              still ? title : AnimatedSize(duration: FlickTokens.stateDuration, curve: FlickTokens.curveIn, alignment: Alignment.centerLeft, child: title),
              if (tv && !device.desktop) ...[
                const SizedBox(height: FlickTokens.grid),
                Text('Press Up', style: FlickTv.meta.copyWith(color: FlickTokens.textPrimary)),
              ],
            ],
          ),
        )),
      ])),
    );

    // These gates change immediately; only the paint keeps the departing label.
    return ExcludeFocus(
      child: ExcludeSemantics(
        excluding: !visible,
        child: Semantics(
          container: true,
          liveRegion: true,
          button: true,
          enabled: enabled,
          label: tv && !device.desktop ? '$label. Press Up' : label,
          onTap: enabled ? _activate : null,
          child: ExcludeSemantics(
            child: IgnorePointer(
              ignoring: !touch,
              child: AnimatedBuilder(
                animation: _fade,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: touch ? _activate : null,
                  onTapDown: touch ? (_) => _press(true) : null,
                  onTapUp: touch ? (_) => _press(false) : null,
                  onTapCancel: touch ? () => _press(false) : null,
                  child: AnimatedScale(
                    scale: !still && touch && _down ? 0.97 : 1,
                    duration: still ? Duration.zero : FlickTokens.stateDuration,
                    curve: FlickTokens.curveIn,
                    child: card,
                  ),
                ),
                builder: (context, child) {
                  if (!visible && _motion.isDismissed) return const SizedBox.shrink();
                  return Opacity(
                    opacity: _fade.value,
                    alwaysIncludeSemantics: true,
                    child: Transform.translate(
                      offset: Offset(0, still ? 0 : FlickTokens.grid * 2 * (1 - _fade.value)),
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
