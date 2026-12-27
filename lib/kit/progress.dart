import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets.dart' show Skeleton;

/// Shared progress track; unknown sizes use a static skeleton. [slash] stands Flick's slash on the track where a
/// title was left; it rises above the track and takes no room.
class FlickProgress extends StatelessWidget {
  const FlickProgress({super.key, required this.value, required this.color, this.slash = false});

  final double? value;
  final Color color;
  final bool slash;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(foregroundPainter: slash && (value ?? 0) > 0 ? _ReachedSlash(value!) : null, child: ClipRRect(
          borderRadius: BorderRadius.circular(FlickTokens.grid),
          child: SizedBox(
            height: FlickTokens.grid,
            child: ColoredBox(
              color: FlickTokens.surface2,
              child: value == null ? const Skeleton(height: FlickTokens.grid) : TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: value!, end: value!),
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration,
                curve: FlickTokens.curveIn,
                builder: (context, current, _) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: current,
                    heightFactor: 1,
                    child: ColoredBox(color: color),
                  ),
                ),
              ),
            ),
          ),
        )),
      );
}

class _ReachedSlash extends CustomPainter {
  const _ReachedSlash(this.value);
  final double value;
  static const _height = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    const w = FlickTv.slashWidth * _height / FlickTv.slashHeight;
    final lean = _height * math.tan(FlickTv.slashLean * math.pi / 180);
    final x = (size.width * value).clamp(w, size.width - lean), top = size.height - _height;
    canvas.drawPath(Path()..addPolygon([Offset(x - w, size.height), Offset(x, size.height),
      Offset(x + lean, top), Offset(x + lean - w, top)], true), Paint()..color = FlickTokens.activeMarker);
  }

  @override
  bool shouldRepaint(_ReachedSlash old) => old.value != value;
}

