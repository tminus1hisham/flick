import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../live.dart';
import '../theme.dart';
import 'focus.dart';

/// A local, sport-specific scene shared by Live lists, refresh and playback.
class LiveLoading extends StatefulWidget {
  const LiveLoading({required this.sport, required this.label, this.compact = false, super.key});
  final int sport;
  final String label;
  final bool compact;

  @override
  State<LiveLoading> createState() => _LiveLoadingState();
}

class _LiveLoadingState extends State<LiveLoading> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _motion = AnimationController(vsync: this, duration: FlickTokens.liveLoadingDuration);
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() { super.didChangeDependencies(); _sync(); }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    if (_foreground && TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context)) {
      if (!_motion.isAnimating) _motion.repeat();
    } else {
      _motion.stop();
      _motion.value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = liveSports[widget.sport] ?? liveSports[90]!;
    final scene = ExcludeSemantics(child: RepaintBoundary(child: SizedBox(
      width: widget.compact ? 80 : 144, height: widget.compact ? 48 : 88,
      child: FittedBox(child: SizedBox(width: 144, height: 88, child: AnimatedBuilder(
        animation: _motion,
        builder: (_, _) => _SportScene(sport: widget.sport, phase: _motion.value),
      ))),
    )));
    final text = Text(widget.label, textAlign: widget.compact ? TextAlign.start : TextAlign.center,
      style: context.tv ? FlickTv.body : FlickText.body);
    return IgnorePointer(child: Semantics(container: true, liveRegion: true, excludeSemantics: true,
      label: widget.label.isEmpty ? name : '$name, ${widget.label}',
      child: Padding(padding: EdgeInsets.all(widget.compact ? 4 : FlickTokens.railGap),
        child: widget.compact ? Row(mainAxisSize: MainAxisSize.min, children: [
          scene, if (widget.label.isNotEmpty) ...[const SizedBox(width: 8), Flexible(child: text)],
        ]) : Column(mainAxisSize: MainAxisSize.min, children: [
          scene, if (widget.label.isNotEmpty) ...[const SizedBox(height: 8), text],
        ])),
    ));
  }
}

class _SportScene extends StatelessWidget {
  const _SportScene({required this.sport, required this.phase});
  final int sport;
  final double phase;

  @override
  Widget build(BuildContext context) {
    final wave = math.sin(phase * math.pi * 2);
    final bounce = -18 * math.sin(phase * math.pi).abs();
    final icon = switch (sport) {
      1 => Icons.sports_soccer, 2 => Icons.sports_basketball, 3 => Icons.sports_tennis,
      4 => Icons.sports_baseball, 6 => Icons.sports_cricket, 11 => Icons.sports_hockey,
      12 => Icons.sports_tennis, 13 => Icons.sports_volleyball, 14 => Icons.sports_mma,
      16 => Icons.sports_handball, 17 => Icons.sports_golf, 19 => Icons.directions_run,
      _ => Icons.emoji_events_outlined,
    };
    final travel = switch (sport) {
      1 || 7 => wave * 25,
      12 => wave * 16,
      19 => wave * 5,
      _ => 0.0,
    };
    final rise = switch (sport) {
      2 || 13 || 16 => bounce,
      12 => bounce * 0.7,
      15 || 19 => wave * 2,
      _ => 0.0,
    };
    final turn = switch (sport) {
      1 || 4 || 8 || 10 => phase * math.pi * 2,
      9 => wave * 0.35,
      19 => wave * 0.12,
      _ => 0.0,
    };
    final custom = {3, 6, 7, 8, 9, 10, 11, 12, 15, 17, 18}.contains(sport);
    final glyph = sport == 14 ? Row(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.sports_mma, size: 32, color: FlickTokens.accent),
      Transform.translate(offset: Offset(-math.max(0.0, wave) * 10, -4),
        child: const Icon(Icons.sports_mma, size: 32, color: FlickTokens.accent)),
    ]) : custom ? CustomPaint(size: const Size(64, 56), painter: _SportPainter(sport, phase))
      : Icon(icon, size: 52, color: FlickTokens.accent);
    return Stack(alignment: Alignment.center, children: [
      Positioned(bottom: 10, child: Container(width: 104, height: 2,
        decoration: BoxDecoration(color: FlickTokens.outline, borderRadius: BorderRadius.circular(2)))),
      Transform.translate(offset: Offset(travel, rise), child: Transform.rotate(angle: turn,
        child: Transform.scale(scale: liveSports.containsKey(sport) && sport != 90 ? 1 : 1 + wave * 0.08,
          child: glyph))),
    ]);
  }
}

/// Small vector details that the bundled sports icons do not provide.
class _SportPainter extends CustomPainter {
  _SportPainter(this.sport, this.phase);
  final int sport;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = FlickTokens.accent..strokeWidth = 2.5..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round..style = PaintingStyle.stroke;
    final detail = Paint()..color = FlickTokens.textPrimary..strokeWidth = 1.8..style = PaintingStyle.stroke;
    void line(double x, double y, double x2, double y2) => canvas.drawLine(Offset(x, y), Offset(x2, y2), ink);
    final wave = math.sin(phase * math.pi * 2);
    if (sport == 3) {
      canvas.drawOval(const Rect.fromLTWH(34, 7, 22, 28), ink);
      canvas.drawOval(const Rect.fromLTWH(39, 12, 12, 18), detail);
      line(39, 33, 28, 48);
      canvas.drawCircle(Offset(14, 40 - 20 * math.sin(phase * math.pi).abs()), 6, ink);
    } else if (sport == 6) {
      canvas.drawPath(Path()..moveTo(44, 10)..lineTo(51, 31)..lineTo(42, 35)..lineTo(35, 14)..close(), ink);
      line(47, 33, 51, 46);
      canvas.drawCircle(Offset(16 + wave * 10, 39), 6, ink);
      canvas.drawLine(Offset(12 + wave * 10, 36), Offset(20 + wave * 10, 42), detail);
    } else if (sport == 11) {
      canvas.drawPath(Path()..moveTo(52, 8)..lineTo(42, 40)..lineTo(30, 40)..lineTo(30, 45)..lineTo(46, 45), ink);
      canvas.drawOval(Rect.fromLTWH(10 + wave * 8, 39, 13, 6), ink);
    } else if (sport == 17) {
      line(48, 8, 48, 45);
      canvas.drawPath(Path()..moveTo(48, 8)..lineTo(62, 15)..lineTo(48, 21), ink);
      canvas.drawOval(const Rect.fromLTWH(40, 44, 16, 4), detail);
      canvas.drawCircle(Offset(18 + wave * 12, 43), 4, ink);
    } else if (sport == 7) {
      // Open wheels, low nose and front/rear wings distinguish this from a road car.
      for (final x in [10.0, 44.0]) {
        for (final y in [10.0, 35.0]) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, 10, 11), const Radius.circular(3)), ink);
        }
      }
      canvas.drawPath(Path()..moveTo(9, 24)..lineTo(26, 18)..lineTo(39, 21)..lineTo(57, 25)
        ..lineTo(57, 31)..lineTo(39, 34)..lineTo(26, 37)..lineTo(9, 32)..close(), ink);
      line(8, 17, 8, 39); line(57, 18, 57, 38);
      canvas.drawOval(const Rect.fromLTWH(27, 24, 12, 8), detail);
    } else if (sport == 15) {
      for (final x in [14.0, 50.0]) {
        final center = Offset(x, 39);
        canvas.drawCircle(center, 12, ink);
        final spoke = Offset(math.cos(phase * math.pi * 2) * 10, math.sin(phase * math.pi * 2) * 10);
        canvas.drawLine(center - spoke, center + spoke, detail);
      }
      canvas.drawPath(Path()..moveTo(14, 39)..lineTo(25, 20)..lineTo(36, 39)..close()
        ..moveTo(25, 20)..lineTo(43, 20)..lineTo(36, 39)..moveTo(50, 39)..lineTo(41, 13)
        ..lineTo(48, 13)..moveTo(21, 16)..lineTo(29, 16), ink);
    } else if (sport == 18) {
      canvas.drawCircle(const Offset(48, 28), 14, ink);
      canvas.drawCircle(const Offset(48, 28), 5, detail);
      final tip = 26 + phase * 20;
      line(tip - 24, 28, tip, 28); line(tip, 28, tip - 8, 20); line(tip, 28, tip - 8, 36);
    } else if (sport == 12) {
      canvas.drawPath(Path()..moveTo(20, 35)..lineTo(13, 9)..lineTo(47, 9)..lineTo(40, 35)..close(), ink);
      line(24, 33, 22, 10); line(30, 33, 30, 10); line(36, 33, 39, 10);
      canvas.drawArc(const Rect.fromLTWH(20, 28, 20, 20), 0, math.pi, false, ink);
    } else {
      canvas.drawOval(const Rect.fromLTWH(5, 13, 54, 30), ink);
      if (sport == 9) {
        canvas.drawLine(const Offset(21, 28), const Offset(43, 28), detail);
        for (final x in [25.0, 32.0, 39.0]) {
          canvas.drawLine(Offset(x, 24), Offset(x, 32), detail);
        }
      } else if (sport == 8) {
        canvas.drawArc(const Rect.fromLTWH(12, 15, 40, 26), 0.2, 2.7, false, detail);
        canvas.drawArc(const Rect.fromLTWH(12, 15, 40, 26), math.pi + 0.2, 2.7, false, detail);
      } else {
        canvas.drawLine(const Offset(14, 20), const Offset(50, 36), detail);
        canvas.drawLine(const Offset(14, 36), const Offset(50, 20), detail);
      }
    }
  }

  @override
  bool shouldRepaint(_SportPainter oldDelegate) => oldDelegate.sport != sport || oldDelegate.phase != phase;
}
