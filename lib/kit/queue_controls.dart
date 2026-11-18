import 'package:flutter/material.dart';

import 'tv_surface.dart';
import 'hover_icon.dart';

/// Retain each Material control's focus owner and the shared quiet feedback.
class QueueFocus extends StatelessWidget {
  const QueueFocus({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => TvControl(child: child);
}

class QueueTextButton extends StatelessWidget {
  const QueueTextButton({required this.onPressed, required this.child, this.style, super.key});
  final VoidCallback? onPressed;
  final Widget child;
  final ButtonStyle? style;
  @override
  Widget build(BuildContext context) => QueueFocus(child: TextButton(onPressed: onPressed, style: style, child: child));
}

class QueueIconButton extends StatelessWidget {
  const QueueIconButton({required this.onPressed, required this.icon, required this.tooltip,
    this.focusNode, this.autofocus = false, super.key});
  final VoidCallback? onPressed;
  final Widget icon;
  final String tooltip;
  final FocusNode? focusNode;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => QueueFocus(child: HoverIcon(child: IconButton(onPressed: onPressed,
    icon: icon, tooltip: tooltip, focusNode: focusNode, autofocus: autofocus)));
}
