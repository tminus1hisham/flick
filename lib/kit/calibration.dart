import 'package:flutter/material.dart';

import '../theme.dart';

/// Fine instrument ticks; the containing control owns input and semantics.
class CalibrationRail extends StatelessWidget {
  const CalibrationRail({required this.value, this.centered = false, super.key});
  final double value;
  final bool centered;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: SizedBox(height: 20,
    width: double.infinity, child: CustomPaint(painter: _Ticks(value.clamp(0, 1), centered))));
}

class _Ticks extends CustomPainter {
  const _Ticks(this.value, this.centered);
  final double value;
  final bool centered;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeWidth = 1;
    for (var i = 0; i <= 32; i++) {
      final x = 2 + (size.width - 4) * i / 32;
      final position = i / 32;
      final active = centered
        ? position >= (value < .5 ? value : .5) && position <= (value > .5 ? value : .5)
        : position <= value;
      paint.color = active ? FlickTokens.textSecondary : FlickTokens.outline;
      canvas.drawLine(Offset(x, 5), Offset(x, i % 4 == 0 ? 16 : 11), paint);
    }
    paint..color = FlickTokens.accent..strokeWidth = 3;
    final x = 2 + (size.width - 4) * value;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
  }
  @override
  bool shouldRepaint(_Ticks old) => value != old.value || centered != old.centered;
}
