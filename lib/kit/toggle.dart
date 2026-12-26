import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'hover_icon.dart';
import 'pressable.dart';

/// Controlled My List / like toggle.
///
/// The caller owns persistence and optimistic state. [onPressed] answers whether the state changed;
/// haptics play only then.
class ToggleAction extends StatefulWidget {
  const ToggleAction({
    required this.on,
    required this.icon,
    required this.onIcon,
    required this.label,
    required this.onLabel,
    required this.onPressed,
    this.caption,
    super.key,
  });

  /// Null for a plain action, which reads as a button and not a switch.
  final bool? on;
  final IconData icon, onIcon;

  /// Spoken action while off and while on.
  final String label, onLabel;
  final Future<bool> Function()? onPressed;

  /// Shown under the icon; the spoken label stays [label].
  final String? caption;

  @override
  State<ToggleAction> createState() => _ToggleActionState();
}

class _ToggleActionState extends State<ToggleAction> {
  Future<void> _activate() async {
    final turningOn = widget.on == false;
    if ((await widget.onPressed?.call() ?? false) && widget.on != null) {
      turningOn ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final enabled = widget.onPressed != null;
    final on = widget.on ?? false;
    final label = on ? widget.onLabel : widget.label;
    final color = !enabled
        ? FlickTokens.textSecondary
        : on
            // With a caption, the filled icon and the words say it, and red stays the page's main button's.
            ? widget.caption == null ? FlickTokens.accent : FlickTokens.textPrimary
            : FlickTokens.textPrimary;

    return FlickTooltip(message: label, child: Semantics(
      container: true,
      button: true,
      enabled: enabled,
      toggled: widget.on,
      label: label,
      onTap: enabled ? _activate : null,
      excludeSemantics: true,
      child: HoverIcon(enabled: enabled, child: Pressable(
          enabled: enabled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: enabled ? _activate : null,
            child: _captioned(SizedBox.square(
                dimension: FlickTokens.minTouchTarget,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: reduceMotion ? Duration.zero : FlickTokens.stateDuration,
                    switchInCurve: FlickTokens.curveIn,
                    switchOutCurve: FlickTokens.curveOut,
                    transitionBuilder: (child, animation) {
                      final fade = FadeTransition(
                        opacity: animation,
                        child: child,
                      );
                      if (reduceMotion) return fade;
                      return ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.9,
                          end: 1,
                        ).animate(animation),
                        child: fade,
                      );
                    },
                    child: Icon(
                      on ? widget.onIcon : widget.icon,
                      key: ValueKey(on),
                      color: color,
                    ),
                  ),
                ),
              )),
            ),
        )),
    ));
  }

  Widget _captioned(Widget icon) => widget.caption == null ? icon : Column(mainAxisSize: MainAxisSize.min, children: [
    icon,
    Text(widget.caption!, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
      style: FlickText.smallLabel.copyWith(color: FlickTokens.textSecondary)),
    const SizedBox(height: FlickTokens.grid * 2),
  ]);
}
