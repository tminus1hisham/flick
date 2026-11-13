import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../theme.dart';

/// Through the Cut. Spec: design/splash.md.
/// During push-off, opaque background carves the red slab down to a narrow lip around the slit.
/// The lip stays 3 logical pixels thick as the vector enlarges, preventing a screen-sized red flash.
/// Red remains fully opaque; geometric coverage changes instead of fading or mixing colours.
class IntroPainter extends CustomPainter {
  IntroPainter(this.animation) : super(repaint: animation);

  /// 0..1 over [FlickTokens.introDuration]. Linear; phases apply their own curves.
  final Animation<double> animation;

  /// Millisecond at which the sound accent should land.
  static const accentMs = 900;

  static const _durationMs = 1450.0;
  static const _openingEndMs = 660.0;
  static const _highlightExitMs = 840.0;
  static const _pushStartMs = 900.0;
  static const _lipReadyMs = 1000.0;

  static const _baseScale = 288.0 / 108.0;
  static const _centre = Offset(54, 54);
  static const _initialLip = 96.0;
  static const _finalLip = 3.0;
  static const _entrance = Cubic(0.16, 1, 0.3, 1);

  static final Path _mark = FlickMark.masterPath;
  static final Path _cut = FlickMark.masterCutPath;
  static const _cutVertices = <Offset>[
    Offset(40, 65),
    Offset(50, 65),
    Offset(68, 43),
    Offset(58, 43),
  ];

  static final Shader _highlightShader = RadialGradient(
    colors: [
      FlickTokens.warning.withValues(alpha: 0.12),
      FlickTokens.warning.withValues(alpha: 0),
    ],
  ).createShader(
    Rect.fromCircle(
      center: _centre,
      radius: 48 / _baseScale,
    ),
  );

  final Paint _backgroundPaint = Paint()..color = FlickTokens.background;
  final Paint _markPaint = Paint()..color = FlickTokens.flickMark;
  final Paint _lipPaint = Paint()
    ..color = FlickTokens.flickMark
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;

  final Paint _highlightPaint = Paint()
    ..shader = _highlightShader
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2 / _baseScale);

  final Path _cover = Path()..fillType = PathFillType.evenOdd;
  final Float64List _openingMatrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  Size? _cachedSize;
  double _endScale = 1;

  static double _progress(double ms, double start, double end) {
    return ((ms - start) / (end - start)).clamp(0.0, 1.0).toDouble();
  }

  void _updateSize(Size size) {
    if (_cachedSize == size) {
      return;
    }
    _cachedSize = size;

    // A one-pixel margin moves every final edge beyond the viewport.
    final halfWidth = (size.width / 2 + 1) / _baseScale;
    final halfHeight = (size.height / 2 + 1) / _baseScale;
    var requiredScale = 1.0;

    // Vertices are clockwise. For each edge, solve its half-plane inequality
    // for the scale needed to contain every viewport corner.
    for (var i = 0; i < _cutVertices.length; i++) {
      final vertex = _cutVertices[i] - _centre;
      final next = _cutVertices[(i + 1) % _cutVertices.length] - _centre;
      final edge = next - vertex;
      final denominator = edge.dx * vertex.dy - edge.dy * vertex.dx;

      for (var xSign = -1; xSign <= 1; xSign += 2) {
        for (var ySign = -1; ySign <= 1; ySign += 2) {
          final x = halfWidth * xSign;
          final y = halfHeight * ySign;
          final scale = (edge.dx * y - edge.dy * x) / denominator;
          requiredScale = math.max(requiredScale, scale);
        }
      }
    }
    _endScale = requiredScale;
  }

  Path _opening(double amount) {
    if (amount >= 1) {
      return _cut;
    }
    _openingMatrix[0] = amount;
    _openingMatrix[5] = amount;
    _openingMatrix[12] = _centre.dx * (1 - amount);
    _openingMatrix[13] = _centre.dy * (1 - amount);
    return _cut.transform(_openingMatrix);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final value = animation.value.clamp(0.0, 1.0).toDouble();
    if (value >= 1 || size.isEmpty) {
      return;
    }

    _updateSize(size);

    final ms = value * _durationMs;
    final opening = _entrance.transform(_progress(ms, 0, _openingEndMs));
    final push = _progress(ms, _pushStartMs, _durationMs);

    // A restrained initial push gives the opaque red carving time to finish.
    // Logarithmic scale interpolation then accelerates through the aperture.
    final zoom = math.pow(_endScale, push * push).toDouble();
    final units = _baseScale * zoom;
    final windowCentre = size.center(Offset.zero);
    final halfWidth = size.width / (2 * units);
    final halfHeight = size.height / (2 * units);
    final margin = 1 / units;

    canvas.save();
    canvas.translate(windowCentre.dx, windowCentre.dy);
    canvas.scale(units);
    canvas.translate(-_centre.dx, -_centre.dy);

    final viewport = Rect.fromLTRB(
      _centre.dx - halfWidth - margin,
      _centre.dy - halfHeight - margin,
      _centre.dx + halfWidth + margin,
      _centre.dy + halfHeight + margin,
    );

    Path? aperture;
    if (opening <= 0) {
      canvas.drawRect(viewport, _backgroundPaint);
    } else {
      aperture = _opening(opening);
      _cover
        ..reset()
        ..fillType = PathFillType.evenOdd
        ..addRect(viewport)
        ..addPath(aperture, Offset.zero);
      canvas.drawPath(_cover, _backgroundPaint);
    }

    if (ms < _pushStartMs) {
      canvas.drawPath(_mark, _markPaint);
    } else {
      final carving = _entrance.transform(
        _progress(ms, _pushStartMs, _lipReadyMs),
      );
      final lip = _initialLip + (_finalLip - _initialLip) * carving;

      // Clip a stroke to the original mark: its hole and outer silhouette
      // remain exact. Stroke width is converted back to viewport pixels.
      _lipPaint.strokeWidth = 2 * lip / units;
      canvas.save();
      canvas.clipPath(_mark);
      canvas.drawPath(_cut, _lipPaint);
      canvas.restore();
    }

    if (aperture != null && ms < _pushStartMs) {
      final departure = _progress(ms, _highlightExitMs, _pushStartMs);
      final intensity = opening * (1 - _entrance.transform(departure));
      if (intensity > 0) {
        _highlightPaint.color = FlickTokens.warning.withValues(alpha: intensity);
        canvas.save();
        canvas.clipPath(aperture);
        canvas.drawCircle(_centre, 48 / _baseScale, _highlightPaint);
        canvas.restore();
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant IntroPainter oldDelegate) {
    return oldDelegate.animation != animation;
  }
}
