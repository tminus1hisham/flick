import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' show ClientException;

import 'addons.dart';
import 'kit/cached_image.dart';
import 'theme.dart';

/// A sentence a viewer can act on, instead of an exception dump.
String friendlyError(Object e) => switch (e) {
      AddonException(:final kind) => switch (kind) {
        AddonError.timeout => 'This addon took too long to respond. Try again.',
        AddonError.unreachable => "Couldn't reach this addon. Check your connection or try again later.",
        AddonError.server => "The addon's server had a problem. Try again in a moment.",
        AddonError.invalid => 'This addon returned an invalid response.',
        AddonError.duplicate => 'This addon is already added.',
      },
      TimeoutException() => 'This addon took too long to respond. Try again.',
      SocketException() || ClientException() =>
        "Can't reach this addon. Check your connection and try again.",
      _ => '$e',
    };

/// Network artwork that fades in, falling back to [fallback] and then to a quiet placeholder.
class NetImage extends StatelessWidget {
  const NetImage(this.url, {this.fallback, this.icon = true, this.onError, super.key});
  final String url;
  final String? fallback;

  /// Told after the image (and any [fallback]) failed, for callers that drop the image instead of showing the tile.
  final VoidCallback? onError;

  /// Whether the placeholder shows a media icon; off where text sits on the artwork.
  final bool icon;

  @override
  Widget build(BuildContext context) => Image(
        image: CachedImage(url),
        fit: BoxFit.cover,
        // The skeleton colour sits behind the artwork until it arrives.
        frameBuilder: (context, child, frame, sync) => sync
            ? child
            : ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: child,
                ),
              ),
        errorBuilder: (context, _, _) {
          if (fallback != null) return NetImage(fallback!, icon: icon, onError: onError);
          final told = onError;
          if (told != null) WidgetsBinding.instance.addPostFrameCallback((_) => told());
          return ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: icon
                ? Center(
                    child: Icon(Icons.movie_outlined, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  )
                : null,
          );
        },
      );
}

/// A rounded block standing in for content that is still loading.
class Skeleton extends StatelessWidget {
  const Skeleton({this.width, this.height, this.radius = 8, super.key});
  final double? width, height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

/// Poster grid.
const posterGrid = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 130,
  childAspectRatio: 0.46,
  crossAxisSpacing: FlickTokens.railGap,
  mainAxisSpacing: 20,
);

/// Poster grid stand-in: artwork and a caption bar per cell, laid out by [delegate].
class GridSkeleton extends StatelessWidget {
  const GridSkeleton({required this.padding, this.delegate = posterGrid, super.key});
  final EdgeInsetsGeometry padding;
  final SliverGridDelegate delegate;

  @override
  Widget build(BuildContext context) => GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        gridDelegate: delegate,
        itemCount: 12,
        itemBuilder: (_, _) => const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(aspectRatio: 2 / 3, child: Skeleton(radius: FlickTokens.artworkRadius)),
          SizedBox(height: 8),
          Skeleton(width: 80, height: 12, radius: 4),
        ]),
      );
}

/// The Light Cut intro, mounted once at engine startup. Home keeps its state and
/// focus beneath the overlay; touch, remote Select or accessibility can skip it.
class SplashHandoff extends StatefulWidget {
  const SplashHandoff({super.key, required this.child});

  final Widget child;

  /// Matches res/drawable/splash_mark.xml: Android 12's icon box without an
  /// icon background, drawn centred in the window.
  static const markSize = 288.0;
  static const duration = FlickTokens.introDuration;

  @override
  State<SplashHandoff> createState() => _SplashHandoffState();
}

class _SplashHandoffState extends State<SplashHandoff> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _sound = MethodChannel('flick/intro');
  late final _c = AnimationController(vsync: this, duration: SplashHandoff.duration)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        unawaited(_audio('stop'));
        setState(() {});
      }
    });
  late final _content = CurvedAnimation(parent: _c, curve: const Interval(.75, 1, curve: FlickTokens.curveIn));
  bool _started = false;
  LogicalKeyboardKey? _skipKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addEarlyKeyEventHandler(_earlyKey);
  }

  Future<void> _audio(String method) async {
    try {
      await _sound.invokeMethod<void>(method, method == 'play' ? DateTime.now().millisecondsSinceEpoch : null);
    } on MissingPluginException {
      // Other platforms and tests can run the visual intro without native audio.
    } on PlatformException {
      // Optional branding audio must never interrupt startup.
    }
  }

  void _finish() {
    if (!_c.isCompleted) _c.value = 1;
  }

  bool _key(KeyEvent event) {
    if (event.logicalKey == _skipKey) {
      if (event is KeyUpEvent) _skipKey = null;
      return true;
    }
    if (_c.isCompleted) return false;
    if ({LogicalKeyboardKey.audioVolumeUp, LogicalKeyboardKey.audioVolumeDown, LogicalKeyboardKey.audioVolumeMute}
        .contains(event.logicalKey)) {
      return false;
    }
    if (event is KeyDownEvent && {
      LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.space, LogicalKeyboardKey.gameButtonA, LogicalKeyboardKey.escape, LogicalKeyboardKey.goBack,
    }.contains(event.logicalKey)) {
      _skipKey = event.logicalKey;
      _finish();
    }
    return true;
  }

  KeyEventResult _earlyKey(KeyEvent event) =>
      _key(event) ? KeyEventResult.handled : KeyEventResult.ignored;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _finish();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _finish();
    } else if (!_started && !_c.isCompleted) {
      _c.forward();
      unawaited(_audio('play'));
    }
    _started = true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeEarlyKeyEventHandler(_earlyKey);
    if (!_c.isCompleted) unawaited(_audio('stop'));
    _content.dispose();
    _c.dispose();
    super.dispose();
  }

  // The child keeps its slot when the mark leaves, so app state survives.
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: FlickTokens.background,
        child: Stack(fit: StackFit.expand, children: [
          IgnorePointer(
            ignoring: !_c.isCompleted,
            child: ExcludeSemantics(
              excluding: !_c.isCompleted,
              child: FadeTransition(opacity: _content, child: widget.child),
            ),
          ),
          if (!_c.isCompleted)
            Semantics(
              key: const ValueKey('flick-intro'),
              label: 'Flick. Skip intro',
              button: true,
              onTap: _finish,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _finish,
                child: RepaintBoundary(
                  child: CustomPaint(painter: _IntroPainter(_c)),
                ),
              ),
            ),
        ]),
      );
}

class _IntroPainter extends CustomPainter {
  _IntroPainter(this.animation) : super(repaint: animation);
  final Animation<double> animation;

  double _phase(double ms, double start, double end) =>
      FlickTokens.curveIn.transform(((ms - start) / (end - start)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final ms = animation.value * SplashHandoff.duration.inMilliseconds;
    final trace = _phase(ms, 250, 850);
    final open = _phase(ms, 850, 1350);
    final fade = 1 - _phase(ms, 1350, 1800);
    if (fade == 0) return;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final scale = SplashHandoff.markSize / 108 * (1 + .06 * trace + .12 * open);
    canvas.scale(scale);
    canvas.translate(-54, -54);
    final mark = FlickMark.masterPath;
    canvas.drawPath(mark, Paint()..color = FlickTokens.flickMark.withValues(alpha: fade));
    if (trace > 0) {
      final extent = math.sqrt(size.width * size.width + size.height * size.height) / scale;
      final start = Offset(45, 65) + Offset(-18, 22) * open * extent / 28;
      final end = Offset.lerp(const Offset(45, 65), const Offset(63, 43), trace)! +
          Offset(18, -22) * open * extent / 28;
      final beam = Path()..moveTo(start.dx, start.dy)..lineTo(end.dx, end.dy);
      canvas.drawPath(beam, Paint()
        ..color = FlickTokens.accent.withValues(alpha: .30 * trace * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12 + 50 * open
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      // The initial beam stays inside the actual logo cut before opening out.
      canvas.save();
      if (open == 0) canvas.clipPath(FlickMark.masterCutPath);
      canvas.drawPath(beam, Paint()
        ..color = FlickTokens.warning.withValues(alpha: .65 * trace * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 + 20 * open
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
      canvas.drawPath(beam, Paint()
        ..color = FlickTokens.textPrimary.withValues(alpha: trace * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8 + 2 * open);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _IntroPainter oldDelegate) => oldDelegate.animation != animation;
}
