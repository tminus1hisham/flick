import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' show ClientException;

import 'addons.dart';
import 'kit/cached_image.dart';
import 'kit/intro.dart';
import 'theme.dart';

/// What failed and why, for a notice: the sentence names the failure, the cause says why. Neither tells the viewer
/// to try again; the notice's Retry action does.
({String sentence, String? cause}) friendlyNotice(Object e) => switch (e) {
      AddonException(:final kind) => switch (kind) {
        AddonError.timeout => (sentence: "Couldn't reach this addon", cause: 'It took too long to respond.'),
        AddonError.unreachable => (sentence: "Couldn't reach this addon", cause: 'Check your connection.'),
        AddonError.server => (sentence: "Couldn't load from this addon", cause: 'Its server had a problem.'),
        AddonError.invalid => (sentence: "Couldn't use this addon's answer", cause: 'It returned an invalid response.'),
        AddonError.duplicate => (sentence: 'This addon is already added', cause: null),
      },
      TimeoutException() => (sentence: "Couldn't reach this addon", cause: 'It took too long to respond.'),
      SocketException() || ClientException() => (sentence: "Couldn't reach this addon", cause: 'Check your connection.'),
      _ => (sentence: '$e', cause: null),
    };

/// The same failure as one string that says what to do next, where there is no separate cause line.
String friendlyError(Object e) => switch (e) {
      AddonException(:final kind) => switch (kind) {
        AddonError.timeout => 'This addon took too long to respond. Try again.',
        AddonError.unreachable => "Couldn't reach this addon. Check your connection or try again later.",
        AddonError.server => "The addon's server had a problem. Try again in a moment.",
        AddonError.invalid => 'This addon returned an invalid response.',
        AddonError.duplicate => 'This addon is already added.',
      },
      TimeoutException() => friendlyError(AddonException(AddonError.timeout)),
      SocketException() || ClientException() => friendlyError(AddonException(AddonError.unreachable)),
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
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.artworkFadeDuration,
                  curve: FlickTokens.curveIn,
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

/// The Through the Cut intro (design/splash.md), mounted once at engine startup. Home keeps its state and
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
              child: widget.child,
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
                  child: CustomPaint(painter: IntroPainter(_c)),
                ),
              ),
            ),
        ]),
      );
}
