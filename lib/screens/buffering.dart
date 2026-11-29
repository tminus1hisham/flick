import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flick/stall.dart';
import '../kit/cached_image.dart';
import '../kit/focus.dart';
import '../kit/live_loading.dart';
import 'package:flick/theme.dart';

/// The card playback reports on. Its surface takes no touches, so only [child]'s own controls stop them reaching the video.
class StatusCard extends StatelessWidget {
  const StatusCard({required this.child, this.surface = true, super.key});

  static const padding = EdgeInsets.symmetric(horizontal: FlickTokens.grid * 6, vertical: FlickTokens.grid * 4);

  final Widget child;

  /// Off, the card keeps its size and place and paints nothing behind [child].
  final bool surface;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: FlickTokens.grid * (context.tv ? 110 : 80),
    child: Stack(children: [
      Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
        color: surface ? FlickTokens.surface1 : null,
        borderRadius: BorderRadius.circular(FlickTokens.modalRadius),
      )))),
      child,
    ]),
  );
}

/// Playback status on a pass-through surface: the player changes stream by itself, so there is nothing to press.
class BufferingPanel extends StatefulWidget {
  const BufferingPanel({required this.view,
    required this.title, this.logo, this.poster, this.waiting = false, this.liveSport, this.initiallyShown = false, this.held = false, super.key});

  final BufferView view;
  final String title;
  final String? logo, poster;
  /// A new buffering episode can still be inside its 600 ms suppression window.
  final bool waiting;
  final int? liveSport;

  /// Takes over from an identical panel on the page below, so it must not fade in again.
  final bool initiallyShown;

  /// Steps aside for a sheet over the player: fades out, stops moving, and comes back when released.
  final bool held;

  @override
  State<BufferingPanel> createState() => _BufferingPanelState();
}

class _BufferingPanelState extends State<BufferingPanel> {
  BufferView? _lastVisible;
  bool _shown = false;
  Timer? _dismiss;
  bool _completing = false;
  bool _handedOver = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant BufferingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final visible = widget.view.phase != BufferPhase.hidden;
    if (!visible) {
      if (_lastVisible == null) return;
      if (widget.waiting || MediaQuery.disableAnimationsOf(context)) {
        _dismiss?.cancel();
        _lastVisible = null;
        _shown = false;
        _completing = false;
        return;
      }
      if (_completing) return;
      _completing = true;
      _lastVisible = (phase: _lastVisible!.phase, progress: 1);
      _dismiss = Timer(FlickTokens.artworkFadeDuration, () {
        if (!mounted) return;
        setState(() => _shown = false);
        _dismiss = Timer(FlickTokens.stateDuration, () {
          if (mounted) {
            setState(() {
              _lastVisible = null;
              _completing = false;
            });
          }
        });
      });
      return;
    }
    _dismiss?.cancel();
    _completing = false;
    final appearing = _lastVisible == null;
    _lastVisible = widget.view;
    if (!appearing) {
      _shown = true;
      return;
    }
    // Only the first appearance takes over from another panel; later stalls fade in as usual.
    _shown = widget.initiallyShown && !_handedOver;
    _handedOver = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.view.phase != BufferPhase.hidden) {
        setState(() => _shown = true);
      }
    });
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = _lastVisible;
    if (view == null) return const SizedBox.shrink();

    final visible = widget.view.phase != BufferPhase.hidden;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final enter = reducedMotion ? Duration.zero : FlickTokens.artworkFadeDuration;
    final exit = reducedMotion ? Duration.zero : FlickTokens.stateDuration;
    final shown = _shown && !widget.held;
    final live = widget.liveSport != null;
    final offline = view.phase == BufferPhase.offline;
    final content = Padding(
      padding: StatusCard.padding,
      child: live ? Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IgnorePointer(
            child: _PhaseText(view.phase, enter: enter, exit: exit),
          ),
          const SizedBox(height: FlickTokens.grid * 4),
          IgnorePointer(
            child: TickerMode(enabled: visible,
              child: LiveLoading(sport: widget.liveSport!, label: '')),
          ),
        ],
      // The title alone says it's loading. Words appear only offline, when a stopped title would look like a hang.
      ) : IgnorePointer(
        child: Semantics(
          container: true,
          liveRegion: true,
          label: offline ? '${_phaseTitle(view.phase)}. $_offlineNote' : _phaseTitle(view.phase),
          excludeSemantics: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ArtworkProgress(
                title: widget.title,
                logo: widget.logo,
                poster: widget.poster,
                progress: view.progress,
                // Offline nothing is happening, and the panel says so.
                indeterminate: !offline,
              ),
              _FadeContent(
                enter: enter,
                exit: exit,
                child: offline
                    ? Padding(
                        key: const ValueKey('offline'),
                        padding: const EdgeInsets.only(top: FlickTokens.grid * 3),
                        child: _OfflineNote(_phaseTitle(view.phase)),
                      )
                    : const SizedBox.shrink(key: ValueKey('online')),
              ),
            ],
          ),
        ),
      ),
    );
    final panel = ExcludeSemantics(
      excluding: !visible || widget.held,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: shown ? enter : exit,
        curve: shown ? FlickTokens.curveIn : FlickTokens.curveOut,
        child: StatusCard(
          surface: false,
          child: TickerMode(
            enabled: !widget.held,
            child: reducedMotion ? content : AnimatedSize(
              alignment: Alignment.topCenter,
              duration: enter,
              curve: FlickTokens.curveIn,
              child: content,
            ),
          ),
        ),
      ),
    );

    // A landscape phone keeps the top of the screen for the player's short messages, and a card needs the extra room.
    final short = live && MediaQuery.sizeOf(context).height < FlickTokens.grid * 120;
    return Align(alignment: short ? const Alignment(0, 0.5) : Alignment.center, child: panel);
  }
}

class _FadeContent extends StatelessWidget {
  const _FadeContent({
    required this.enter,
    required this.exit,
    required this.child,
  });

  final Duration enter;
  final Duration exit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: AnimatedSwitcher(
        duration: enter,
        reverseDuration: exit,
        switchInCurve: FlickTokens.curveIn,
        switchOutCurve: FlickTokens.curveOut,
        layoutBuilder: (currentChild, previousChildren) {
          return Stack(
            alignment: Alignment.topLeft,
            children: [
              ...previousChildren,
              ?currentChild,
            ],
          );
        },
        child: child,
      ),
    );
  }
}

String _phaseTitle(BufferPhase phase) => switch (phase) {
  BufferPhase.starting => 'Starting playback',
  BufferPhase.stalled => 'Buffering',
  BufferPhase.offline => 'Waiting for connection',
  BufferPhase.hidden => '',
};

const _offlineNote = 'Playback will resume automatically.';

/// Holds words with no card behind them on a bright video frame.
const _onVideo = [Shadow(color: FlickTokens.background, blurRadius: 4)];

/// Offline words with no card behind them: the shadow holds them on a bright video frame.
class _OfflineNote extends StatelessWidget {
  const _OfflineNote(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    TextStyle style(TextStyle base) => base.copyWith(color: FlickTokens.textPrimary,
      shadows: const [Shadow(color: FlickTokens.background, blurRadius: 4)]);
    return SizedBox(
      width: double.infinity,
      child: Column(children: [
        Text(title, textAlign: TextAlign.center, style: style(context.tv ? FlickTv.railHeading : FlickText.cardTitle)),
        const SizedBox(height: FlickTokens.grid),
        Text(_offlineNote, textAlign: TextAlign.center, style: style(context.tv ? FlickTv.body : FlickText.body)),
      ]),
    );
  }
}

class _PhaseText extends StatelessWidget {
  const _PhaseText(this.phase, {required this.enter, required this.exit});

  final BufferPhase phase;
  final Duration enter;
  final Duration exit;

  @override
  Widget build(BuildContext context) {
    final title = _phaseTitle(phase);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          label: title,
          excludeSemantics: true,
          child: Row(children: [
            const SlashMarker(),
            const SizedBox(width: FlickTokens.grid * 2),
            Expanded(child: _FadeContent(
              enter: enter,
              exit: exit,
              child: Text(
                title,
                key: ValueKey(phase),
                textAlign: TextAlign.start,
                style: (context.tv ? FlickTv.railHeading : FlickText.cardTitle).copyWith(color: FlickTokens.textSecondary,
                  shadows: _onVideo),
              ),
            )),
          ]),
        ),
        _FadeContent(
          enter: enter,
          exit: exit,
          child: phase == BufferPhase.offline
              ? Padding(
                  key: const ValueKey('offline'),
                  padding: const EdgeInsets.only(top: FlickTokens.grid * 2),
                  child: Text(
                    _offlineNote,
                    textAlign: TextAlign.start,
                    style: (context.tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary,
                      shadows: _onVideo),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('online')),
        ),
      ],
    );
  }
}

/// The sweep's soft band, [at] 0..1 of the way across. It masks the clear layer, so only its alpha matters.
LinearGradient artworkSweep(double at) {
  const band = 0.3;
  final left = (1 + band) * at - band;
  return LinearGradient(
    begin: Alignment(left * 2 - 1, 0),
    end: Alignment((left + band) * 2 - 1, 0),
    colors: [FlickTokens.textPrimary.withValues(alpha: 0), FlickTokens.textPrimary, FlickTokens.textPrimary.withValues(alpha: 0)],
  );
}

/// The same artwork in two layers: a quiet base and a clipped clear reveal. Until there is real progress to show, a
/// band of the clear layer sweeps across, so a long wait never looks like a hang.
class ArtworkProgress extends StatefulWidget {
  const ArtworkProgress({required this.title, required this.progress,
    this.logo, this.poster, this.indeterminate = false, super.key});

  final String title;
  final String? logo, poster;
  final double? progress;
  final bool indeterminate;

  @override
  State<ArtworkProgress> createState() => _ArtworkProgressState();
}

class _ArtworkProgressState extends State<ArtworkProgress> with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(vsync: this, duration: FlickTokens.liveLoadingDuration);

  bool get _unknown => widget.indeterminate && !((widget.progress ?? 0) > 0);

  void _syncSweep() {
    if (_unknown && !MediaQuery.disableAnimationsOf(context)) {
      if (!_sweep.isAnimating) {
        // On the wall clock, so a panel taking over from an identical one carries on from the same point.
        final period = FlickTokens.liveLoadingDuration.inMilliseconds;
        _sweep.value = DateTime.now().millisecondsSinceEpoch % period / period;
        _sweep.repeat();
      }
    } else if (_sweep.isAnimating) {
      _sweep.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSweep();
  }

  @override
  void didUpdateWidget(ArtworkProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSweep();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  Widget _layers(Widget base, Widget clear, double progress, double? sweep) => Stack(children: [
    base,
    Positioned.fill(child: sweep == null
        ? ClipRect(clipper: _ArtworkReveal(progress), child: clear)
        : ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => artworkSweep(sweep).createShader(bounds),
            child: clear,
          )),
  ]);

  Widget _artwork(double progress, double? sweep) {
    Text title(Color color) => Text(widget.title, textAlign: TextAlign.center,
      maxLines: 2, overflow: TextOverflow.ellipsis,
      style: (context.tv ? FlickTv.page : FlickText.railHeading).copyWith(color: color));
    // The title is the only identity when artwork is missing, so its base stays readable.
    final text = _layers(title(FlickTokens.textSecondary), title(FlickTokens.accent), progress, sweep);
    final fade = MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.artworkFadeDuration;
    // Until its first frame an image shows the layer below it, then crossfades over that layer and replaces it.
    Widget image(String url, Widget below) => Image(image: CachedImage(url),
      key: ValueKey(url),
      fit: BoxFit.contain,
      frameBuilder: (_, child, frame, _) => AnimatedSwitcher(
        duration: fade,
        switchInCurve: FlickTokens.curveIn,
        switchOutCurve: FlickTokens.curveOut,
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.center, children: [...previous, ?current]),
        child: frame == null
            ? KeyedSubtree(key: const ValueKey('below'), child: below)
            : KeyedSubtree(key: const ValueKey('image'), child: _layers(Opacity(opacity: 0.25, child: child), child, progress, sweep)),
      ),
      errorBuilder: (_, _, _) => below);
    final poster = widget.poster, logo = widget.logo;
    final cover = poster == null || poster.isEmpty ? text : image(poster, text);
    return logo == null || logo.isEmpty ? cover : image(logo, cover);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final progress = widget.progress;
    // Reduced motion has no sweep: show the artwork whole.
    final value = _unknown && still ? 1.0
        : progress == null || !progress.isFinite ? 0.0 : progress.clamp(0.0, 1.0).toDouble();
    final artwork = widget.logo?.isNotEmpty == true || widget.poster?.isNotEmpty == true;
    return ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        // A bare title needs only its own lines.
        height: artwork ? FlickTokens.grid * 18 : null,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: value),
          duration: still ? Duration.zero : FlickTokens.artworkFadeDuration,
          curve: FlickTokens.curveIn,
          builder: (context, value, child) => Center(
            child: _unknown && !still
                ? RepaintBoundary(child: AnimatedBuilder(animation: _sweep, builder: (_, _) => _artwork(0, _sweep.value)))
                : _artwork(value, null)),
        ),
      ),
    );
  }
}

class _ArtworkReveal extends CustomClipper<Rect> {
  const _ArtworkReveal(this.progress);
  final double progress;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * progress, size.height);

  @override
  bool shouldReclip(_ArtworkReveal oldClipper) => progress != oldClipper.progress;
}
