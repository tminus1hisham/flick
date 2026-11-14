import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../theme.dart';

/// Through the Cut. Spec: design/splash.md.
/// Opaque red planes travel with the enlarging slit, preserving the sensation of entering the mark.
/// A slit-aligned clipping band caps their combined visible area at 12% of the viewport.
/// The planes leave geometrically through the edges; neither red opacity nor colour is animated.
class IntroPainter extends CustomPainter {
  IntroPainter(this.animation) : super(repaint: animation);

  /// 0..1 over [FlickTokens.introDuration]. Linear; phases apply their own curves.
  final Animation<double> animation;

  /// Millisecond at which the sound accent should peak.
  static const accentMs = 900;

  static const _durationMs = 1450.0;
  static const _openingEndMs = 660.0;
  static const _highlightExitMs = 840.0;
  static const _pushStartMs = 900.0;

  static const _baseScale = 288.0 / 108.0;
  static const _centre = Offset(54, 54);
  static const _redAreaFraction = 0.12;
  static const _entrance = Cubic(0.16, 1, 0.3, 1);

  static final Path _mark = FlickMark.masterPath;
  static final Path _cut = FlickMark.masterCutPath;

  static const _outerVertices = <Offset>[
    Offset(28, 34),
    Offset(74, 34),
    Offset(80, 40),
    Offset(80, 74),
    Offset(34, 74),
    Offset(28, 68),
  ];

  static const _cutVertices = <Offset>[
    Offset(40, 65),
    Offset(50, 65),
    Offset(68, 43),
    Offset(58, 43),
  ];

  static final double _normalLength = math.sqrt(808);
  static final double _normalX = 22 / _normalLength;
  static final double _normalY = 18 / _normalLength;
  static final double _centreProjection = _normalX * _centre.dx + _normalY * _centre.dy;
  static final double _maximumBand = _findMaximumBand();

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
  final Paint _highlightPaint = Paint()
    ..shader = _highlightShader
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2 / _baseScale);

  final Path _cover = Path()..fillType = PathFillType.evenOdd;
  final Path _band = Path();

  final Float64List _openingMatrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  // Convex clipping needs at most ten vertices here. Reuse all numeric buffers
  // during the area search instead of allocating intermediate polygons.
  final Float64List _outerClipped = Float64List(32);
  final Float64List _cutClipped = Float64List(32);
  final Float64List _scratchA = Float64List(32);
  final Float64List _scratchB = Float64List(32);

  Size? _cachedSize;
  double _endScale = 1;

  static double _progress(double ms, double start, double end) {
    return ((ms - start) / (end - start)).clamp(0.0, 1.0).toDouble();
  }

  static double _findMaximumBand() {
    var maximum = 0.0;
    for (final point in _outerVertices) {
      final projection = _normalX * point.dx + _normalY * point.dy - _centreProjection;
      maximum = math.max(maximum, projection.abs());
    }
    return maximum;
  }

  void _updateSize(Size size) {
    if (_cachedSize == size) {
      return;
    }
    _cachedSize = size;

    // Include a logical-pixel safety margin so the aperture clears the screen
    // before the final frame removes this painter.
    final halfWidth = (size.width / 2 + 1) / _baseScale;
    final halfHeight = (size.height / 2 + 1) / _baseScale;
    var requiredScale = 1.0;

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

  // Clip a convex polygon against nx * x + ny * y <= limit.
  static int _clip(
    Float64List input,
    int count,
    Float64List output,
    double nx,
    double ny,
    double limit,
  ) {
    if (count == 0) {
      return 0;
    }

    var written = 0;
    var previousX = input[(count - 1) * 2];
    var previousY = input[(count - 1) * 2 + 1];
    var previousDistance = nx * previousX + ny * previousY - limit;

    for (var i = 0; i < count; i++) {
      final x = input[i * 2];
      final y = input[i * 2 + 1];
      final distance = nx * x + ny * y - limit;
      final inside = distance <= 0;
      final previousInside = previousDistance <= 0;

      if (inside != previousInside) {
        final fraction = previousDistance / (previousDistance - distance);
        output[written * 2] = previousX + (x - previousX) * fraction;
        output[written * 2 + 1] = previousY + (y - previousY) * fraction;
        written++;
      }

      if (inside) {
        output[written * 2] = x;
        output[written * 2 + 1] = y;
        written++;
      }

      previousX = x;
      previousY = y;
      previousDistance = distance;
    }
    return written;
  }

  static double _area(Float64List polygon, int count) {
    if (count < 3) {
      return 0;
    }

    var twiceArea = 0.0;
    var previous = count - 1;
    for (var i = 0; i < count; i++) {
      twiceArea += polygon[previous * 2] * polygon[i * 2 + 1];
      twiceArea -= polygon[i * 2] * polygon[previous * 2 + 1];
      previous = i;
    }
    return twiceArea.abs() / 2;
  }

  int _clipToViewport(List<Offset> vertices, Rect viewport, Float64List output) {
    for (var i = 0; i < vertices.length; i++) {
      _scratchA[i * 2] = vertices[i].dx;
      _scratchA[i * 2 + 1] = vertices[i].dy;
    }

    var count = _clip(_scratchA, vertices.length, _scratchB, 1, 0, viewport.right);
    count = _clip(_scratchB, count, _scratchA, -1, 0, -viewport.left);
    count = _clip(_scratchA, count, _scratchB, 0, 1, viewport.bottom);
    count = _clip(_scratchB, count, output, 0, -1, -viewport.top);
    return count;
  }

  double _areaInBand(Float64List polygon, int count, double halfWidth) {
    var clippedCount = _clip(
      polygon,
      count,
      _scratchA,
      _normalX,
      _normalY,
      _centreProjection + halfWidth,
    );
    clippedCount = _clip(
      _scratchA,
      clippedCount,
      _scratchB,
      -_normalX,
      -_normalY,
      -_centreProjection + halfWidth,
    );
    return _area(_scratchB, clippedCount);
  }

  double _boundedBand(Rect viewport) {
    final outerCount = _clipToViewport(_outerVertices, viewport, _outerClipped);
    final cutCount = _clipToViewport(_cutVertices, viewport, _cutClipped);
    final budget = viewport.width * viewport.height * _redAreaFraction;
    final fullArea = _area(_outerClipped, outerCount) - _area(_cutClipped, cutCount);

    if (fullArea <= budget) {
      return _maximumBand;
    }

    var lower = 0.0;
    var upper = _maximumBand;

    // Area increases monotonically with band width. Retain the lower bound
    // so numerical approximation stays on the permitted side of the cap.
    for (var i = 0; i < 14; i++) {
      final candidate = (lower + upper) / 2;
      final redArea = _areaInBand(_outerClipped, outerCount, candidate) -
          _areaInBand(_cutClipped, cutCount, candidate);
      if (redArea <= budget) {
        lower = candidate;
      } else {
        upper = candidate;
      }
    }
    return lower;
  }

  void _drawRed(Canvas canvas, Rect viewport, bool pushing) {
    final halfWidth = pushing ? _boundedBand(viewport) : _maximumBand;
    if (halfWidth >= _maximumBand) {
      canvas.drawPath(_mark, _markPaint);
      return;
    }

    // The tangent extent only needs to enclose the original vector. This
    // rectangle clips its fill into substantial planes, without stroking it.
    const tangentExtent = 108.0;
    final nx = _normalX * halfWidth;
    final ny = _normalY * halfWidth;
    final tx = -_normalY * tangentExtent;
    final ty = _normalX * tangentExtent;

    _band
      ..reset()
      ..moveTo(_centre.dx + nx + tx, _centre.dy + ny + ty)
      ..lineTo(_centre.dx + nx - tx, _centre.dy + ny - ty)
      ..lineTo(_centre.dx - nx - tx, _centre.dy - ny - ty)
      ..lineTo(_centre.dx - nx + tx, _centre.dy - ny + ty)
      ..close();

    canvas.save();
    canvas.clipPath(_band);
    canvas.drawPath(_mark, _markPaint);
    canvas.restore();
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
    final zoom = 1 + (_endScale - 1) * math.pow(push, 1.6).toDouble();
    final units = _baseScale * zoom;
    final windowCentre = size.center(Offset.zero);
    final halfWidth = size.width / (2 * units);
    final halfHeight = size.height / (2 * units);

    final viewport = Rect.fromLTRB(
      _centre.dx - halfWidth,
      _centre.dy - halfHeight,
      _centre.dx + halfWidth,
      _centre.dy + halfHeight,
    );

    canvas.save();
    canvas.translate(windowCentre.dx, windowCentre.dy);
    canvas.scale(units);
    canvas.translate(-_centre.dx, -_centre.dy);

    Path? aperture;
    if (opening <= 0) {
      canvas.drawRect(viewport.inflate(1 / units), _backgroundPaint);
    } else {
      aperture = _opening(opening);
      _cover
        ..reset()
        ..fillType = PathFillType.evenOdd
        ..addRect(viewport.inflate(1 / units))
        ..addPath(aperture, Offset.zero);
      canvas.drawPath(_cover, _backgroundPaint);
    }

    _drawRed(canvas, viewport, ms >= _pushStartMs);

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
