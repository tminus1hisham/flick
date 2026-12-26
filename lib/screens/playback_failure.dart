import 'package:flutter/material.dart';

import '../kit/notice.dart' show LedgerGlyph, LedgerGlyphIcon, NoticeSwitcher;
import '../kit/pressable.dart' show FlickButton, FlickButtonKind, tvTarget;
import '../playback.dart' show Playback;
import '../theme.dart';
import '../widgets.dart' show NetImage;

/// Shared recovery layer for the phone, desktop and TV players.
class PlaybackFailure extends StatelessWidget {
  const PlaybackFailure({
    required this.cause,
    required this.retrying,
    required this.onRetry,
    this.escapeLabel,
    this.onEscape,
    this.episode,
    this.context,
    this.poster,
    this.live,
    this.retryFocus,
    super.key,
  });

  final String cause;
  final bool retrying;
  final VoidCallback? onRetry;
  final String? escapeLabel;
  final VoidCallback? onEscape;
  final String? episode;
  final String? context;
  final String? poster;
  final Widget? live;
  final FocusNode? retryFocus;

  static const _sentence = "Couldn't play this video";

  String _said(String text) => text.endsWith('.') || text.endsWith('…') ? text : '$text.';

  double _gutterWidth(BuildContext buildContext, bool tv) {
    final painter = TextPainter(
      text: const TextSpan(text: 'E00', style: monoStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(buildContext),
      locale: Localizations.maybeLocaleOf(buildContext),
    )..layout();
    final measured = painter.width + FlickTokens.grid * 4;
    painter.dispose();
    final minimum = tv ? FlickTokens.ledgerGutterTv : FlickTokens.minTouchTarget;
    return measured > minimum ? measured : minimum;
  }

  Widget _copy(bool tv) {
    final label = [
      _said(_sentence),
      _said(cause),
      if (context != null) _said(context!),
    ].join(' ');

    return Semantics(
      container: true,
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _sentence,
            style: (tv ? FlickTv.title : FlickText.pageTitle).copyWith(color: FlickTokens.textPrimary),
          ),
          const SizedBox(height: FlickTokens.grid * 2),
          Text(
            cause,
            style: (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary),
          ),
          if (context != null) ...[
            const SizedBox(height: FlickTokens.grid),
            Text(
              context!,
              style: (tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _block(BuildContext buildContext, double availableWidth) {
    final tv = tvTarget(buildContext);
    final gutter = _gutterWidth(buildContext, tv);
    final padding = availableWidth < 600 ? FlickTokens.pageGutter : FlickTokens.grid * 6;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.all(padding),
          decoration: const BoxDecoration(
            color: FlickTokens.background,
            border: Border.fromBorderSide(BorderSide(color: FlickTokens.outline, width: 1)),
            borderRadius: BorderRadius.all(Radius.circular(FlickTokens.ledgerRadius)),
          ),
          child: CustomPaint(
            painter: _FailureRule(gutter),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: gutter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (episode != null) ...[
                          Text(
                            episode!,
                            softWrap: false,
                            style: monoStyle.copyWith(color: FlickTokens.textPrimary),
                          ),
                          const SizedBox(height: FlickTokens.grid * 2),
                        ],
                        LedgerGlyphIcon(LedgerGlyph.playback, size: tv ? 32 : 24),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 1 + FlickTokens.grid * 4),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _copy(tv),
                      const SizedBox(height: FlickTokens.grid * 4),
                      Wrap(
                        alignment: WrapAlignment.start,
                        spacing: FlickTokens.railGap,
                        runSpacing: FlickTokens.railGap,
                        children: [
                          FlickButton(
                            'Retry',
                            kind: FlickButtonKind.primary,
                            busy: retrying,
                            busyLabel: 'Retrying',
                            notice: true,
                            focusNode: retryFocus,
                            onPressed: onRetry,
                          ),
                          if (escapeLabel != null)
                            FlickButton(
                              escapeLabel!,
                              kind: FlickButtonKind.quiet,
                              notice: true,
                              onPressed: onEscape,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext buildContext) {
    return LayoutBuilder(
      // The phone Live page shows it below the video, inside a scroll view: no height to fill, so no backdrop either.
      builder: (buildContext, constraints) => !constraints.hasBoundedHeight
          ? live ?? _FailureEntrance(child: _block(buildContext, constraints.maxWidth))
          : Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: FlickTokens.background),
          if (poster != null) NetImage(poster!, icon: false),
          ColoredBox(color: FlickTokens.failureScrim),
          NoticeSwitcher(
            stateKey: live == null ? 'failure' : 'live',
            child: SizedBox.expand(
              child: live ??
                  Center(
                    // Scrolls only if a short landscape phone at large text can't fit the block.
                    child: SingleChildScrollView(
                      child: _FailureEntrance(
                        child: _block(buildContext, constraints.maxWidth),
                      ),
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The episode code ("E04") the failure layer shows, or null for a film.
String? failureEpisode(Playback? playback) {
  final episode = playback?.episode;
  return episode == null ? null : 'E${episode.toString().padLeft(2, '0')}';
}

/// The context line ("Severance · S2 E4"), or just the title for a film.
String? failureContext(Playback? playback) {
  if (playback == null) return null;
  final episode = playback.episode;
  return episode == null ? playback.title : '${playback.title} · S${playback.season} E$episode';
}

/// Holds the failure layer's slot: it enters through [PlaybackFailure]'s own entrance, then fades out over
/// [FlickTokens.noticeExit] (instantly with reduced motion), inert while it leaves.
class FailureSlot extends StatelessWidget {
  const FailureSlot({required this.show, required this.failure, super.key});

  final bool show;
  final Widget Function() failure;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Duration.zero,
      reverseDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.noticeExit,
      switchOutCurve: FlickTokens.curveEmphasis.flipped,
      // No wrapper on outgoing children: re-parenting would remount the keyed block (entrance replays,
      // live region re-announces). They go inert in the transition builder instead, with a fixed tree shape.
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final leaving = animation.status == AnimationStatus.reverse || animation.status == AnimationStatus.dismissed;
          return IgnorePointer(
            ignoring: leaving,
            child: ExcludeFocus(
              excluding: leaving,
              child: ExcludeSemantics(excluding: leaving, child: FadeTransition(opacity: animation, child: child)),
            ),
          );
        },
      ),
      child: show ? KeyedSubtree(key: const ValueKey('failure'), child: failure()) : const SizedBox.shrink(key: ValueKey('none')),
    );
  }
}

/// Runs once per failure mount; busy updates keep the block stationary.
class _FailureEntrance extends StatefulWidget {
  const _FailureEntrance({required this.child});

  final Widget child;

  @override
  State<_FailureEntrance> createState() => _FailureEntranceState();
}

class _FailureEntranceState extends State<_FailureEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: FlickTokens.artworkFadeDuration,
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final progress = FlickTokens.curveEmphasis.transform(_controller.value);
        return Opacity(
          opacity: progress,
          child: Transform.scale(
            alignment: Alignment.center,
            scale: reduced ? 1 : 0.98 + 0.02 * progress,
            child: child,
          ),
        );
      },
    );
  }
}

/// Paint the full-height rule without intrinsic layout.
class _FailureRule extends CustomPainter {
  const _FailureRule(this.x);

  final double x;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(x, 0, 1, size.height),
      Paint()..color = FlickTokens.outline,
    );
  }

  @override
  bool shouldRepaint(covariant _FailureRule oldDelegate) => oldDelegate.x != x;
}
