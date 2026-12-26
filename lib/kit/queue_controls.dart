import 'package:flutter/material.dart';

import 'pressable.dart';

/// Quiet text action for the queue and Live screens; the label comes from [label] or a plain `Text` [child].
class QueueTextButton extends StatelessWidget {
  const QueueTextButton({required this.onPressed, this.label, this.child, this.kind = FlickButtonKind.quiet, this.icon, super.key})
    : assert(label != null || child is Text);
  final VoidCallback? onPressed;
  final String? label;
  final Widget? child;
  final FlickButtonKind kind;
  final IconData? icon;
  @override
  Widget build(BuildContext context) =>
    FlickButton(label ?? (child! as Text).data!, onPressed: onPressed, kind: kind, icon: icon);
}

/// Quiet icon action; [tooltip] is its label and [icon] is an `Icon`.
class QueueIconButton extends StatelessWidget {
  const QueueIconButton({required this.onPressed, required this.icon, required this.tooltip,
    this.focusNode, this.autofocus = false, this.onAccessibilityFocus, super.key}) : assert(icon is Icon);
  final VoidCallback? onPressed;
  final Widget icon;
  final String tooltip;
  final FocusNode? focusNode;
  final bool autofocus;
  final VoidCallback? onAccessibilityFocus;
  @override
  Widget build(BuildContext context) => FlickButton.icon((icon as Icon).icon!, label: tooltip, tooltip: tooltip,
    onPressed: onPressed, focusNode: focusNode, autofocus: autofocus, onAccessibilityFocus: onAccessibilityFocus);
}
