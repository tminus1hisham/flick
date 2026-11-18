import 'package:flutter/material.dart';

import '../theme.dart';

/// Transparent icon actions grow without changing their reserved layout space.
class HoverIcon extends StatefulWidget {
  const HoverIcon({required this.child, this.enabled = true, super.key});
  final Widget child;
  final bool enabled;
  @override
  State<HoverIcon> createState() => _HoverIconState();
}

class _HoverIconState extends State<HoverIcon> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: AnimatedScale(
      scale: _hover && widget.enabled && (widget.child is! IconButton || (widget.child as IconButton).onPressed != null) &&
          !MediaQuery.disableAnimationsOf(context) ? 1 + (FlickTv.lift - 1) * 4 : 1,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTv.liftDuration,
      curve: FlickTokens.curveIn,
      child: widget.child,
    ),
  );
}
