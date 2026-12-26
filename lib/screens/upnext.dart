// Up Next transport and the player bar's Next episode button.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/focus.dart';
import '../kit/pressable.dart';
import '../state.dart' show device;
import '../theme.dart';
import '../upnext.dart' show NextEpisode, UpNextView, countdownLength;
import '../widgets.dart' show NetImage, Skeleton;
import 'sources.dart' show LedgerSwitch;

class UpNextCard extends StatelessWidget {
  const UpNextCard({
    required this.view,
    required this.episode,
    required this.autoplay,
    required this.onNext,
    required this.onDismiss,
    required this.onAutoplay,
    super.key,
  });

  final UpNextView view;
  final NextEpisode episode;
  final bool autoplay;
  final VoidCallback onNext, onDismiss;
  final ValueChanged<bool> onAutoplay;

  void _next() {
    if (view.resolving) return;
    HapticFeedback.lightImpact();
    onNext();
  }

  @override
  Widget build(BuildContext context) => _CardMotion(
        visible: view.visible,
        child: SizedBox(
          width: 360, // TV too: at 960×540 dp a wider card covers too much of the credits
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: FlickTokens.surface1,
              borderRadius: BorderRadius.all(Radius.circular(FlickTokens.ledgerRadius)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(FlickTokens.railGap),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    key: const ValueKey('episode-identity'),
                    container: true,
                    liveRegion: true,
                    label: 'Up next, ${episode.label}, ${episode.title}',
                    excludeSemantics: true,
                    child: IgnorePointer(child: _EpisodeHeader(episode)),
                  ),
                  const SizedBox(height: FlickTokens.railGap),
                  _NextAction(view: view, onPressed: _next),
                  const SizedBox(height: FlickTokens.grid * 2), // clears the 6 dp focus plate
                  Wrap(
                    spacing: FlickTokens.railGap,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FlickButton(
                        'Watch credits',
                        kind: FlickButtonKind.quiet,
                        onPressed: view.resolving ? null : onDismiss,
                      ),
                      _AutoplayControl(
                        value: autoplay,
                        onChanged: view.resolving ? null : onAutoplay,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

// One focus owner per control; mounting the card never requests focus.
Widget _tvFocus(
  BuildContext context,
  VoidCallback? onActivate,
  Widget child, {
  double radius = FlickTokens.buttonRadius,
  Color? tint,
  bool plate = false,
}) =>
    ExcludeFocus(
      excluding: onActivate == null,
      child: FocusFrame(
        onActivate: onActivate,
        outline: false,
        lift: tvTarget(context),
        radius: radius,
        tint: tint,
        plate: plate,
        child: ExcludeFocus(child: child),
      ),
    );

// Keep the label font's space while making the digits tabular.
const _seconds = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

class _NextAction extends StatefulWidget {
  const _NextAction({required this.view, required this.onPressed});

  final UpNextView view;
  final VoidCallback onPressed;

  @override
  State<_NextAction> createState() => _NextActionState();
}

class _NextActionState extends State<_NextAction> {
  /// The fill fades out from where it stood when counting stops, never jumping to empty or full first.
  double _lastProgress = 0;

  UpNextView get view => widget.view;
  VoidCallback get onPressed => widget.onPressed;

  void _activate() {
    if (view.resolving) return;
    onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final resolving = view.resolving;
    final counting = !resolving && view.countdown != null;
    final idle = !resolving && !counting;
    final target = tvTarget(context) ? 64.0 : FlickTokens.minTouchTarget;
    final foreground = idle ? FlickTokens.playFg : FlickTokens.textPrimary;
    final reduced = MediaQuery.disableAnimationsOf(context);
    // On TV the primary action is never smaller than the footer's FlickButton labels.
    final labelStyle = tvTarget(context) ? FlickTv.body.copyWith(fontWeight: FontWeight.w700) : FlickText.button;
    if (counting) {
      _lastProgress = (reduced ? 1 - view.secondsLeft / countdownLength.inSeconds : view.countdown!).clamp(0.0, 1.0);
    }
    final progress = _lastProgress;
    final fade = reduced ? Duration.zero : FlickTokens.artworkFadeDuration;
    final label = resolving
        ? 'Finding next episode…'
        : counting
            ? 'Next episode in ${view.secondsLeft} seconds'
            : 'Next episode';

    final surface = SizedBox(
      height: target,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedContainer(
              duration: reduced ? Duration.zero : FlickTokens.artworkFadeDuration,
              curve: FlickTokens.curveEmphasis,
              color: idle ? FlickTokens.playBg : FlickTokens.surface2,
            ),
          ),
          // Always mounted, so leaving the countdown fades the fill instead of cutting it.
          Positioned.fill(
            child: AnimatedOpacity(
              opacity: counting ? 1 : 0,
              duration: fade,
              curve: FlickTokens.curveEmphasis,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress,
                  heightFactor: 1,
                  child: const ColoredBox(color: FlickTokens.progress),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: FlickTokens.railGap),
                    // One left edge in every state; the content crossfades between them (opacity only).
                    child: AnimatedSwitcher(
                      duration: reduced ? Duration.zero : FlickTokens.artworkFadeDuration,
                      switchInCurve: FlickTokens.curveEmphasis,
                      switchOutCurve: FlickTokens.curveEmphasis.flipped,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: Row(
                      key: ValueKey(resolving ? 'finding' : idle ? 'idle' : 'counting'),
                      children: [
                        if (resolving)
                          const SprocketMark(color: FlickTokens.textPrimary)
                        else
                          Icon(
                            Icons.skip_next,
                            size: device.desktop ? 20 : 24,
                            color: foreground,
                          ),
                        const SizedBox(width: FlickTokens.grid * 2),
                        Flexible(
                          child: Text(
                            resolving ? 'Finding next episode…' : 'Next episode',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: labelStyle.copyWith(color: foreground),
                          ),
                        ),
                      ],
                    ),
                    ),
                  ),
                ),
                // The seconds cell folds away (fade + width) rather than vanishing in one frame.
                AnimatedSwitcher(
                  duration: fade,
                  switchInCurve: FlickTokens.curveEmphasis,
                  switchOutCurve: FlickTokens.curveEmphasis.flipped,
                  transitionBuilder: (child, animation) => SizeTransition(
                    axis: Axis.horizontal,
                    axisAlignment: 1,
                    sizeFactor: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: !counting ? const SizedBox(key: ValueKey('no-seconds'), height: 0) : Container(
                    key: const ValueKey('seconds'),
                    width: target,
                    height: target,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      border: Border(left: BorderSide(color: FlickTokens.background)),
                    ),
                    child: DefaultTextStyle(
                      style: labelStyle.copyWith(color: foreground).merge(_seconds),
                      child: Stack(
                        alignment: Alignment.centerRight,
                        children: [
                          Visibility(
                            visible: false,
                            maintainState: true,
                            maintainAnimation: true,
                            maintainSize: true,
                            child: Text('${countdownLength.inSeconds} s'),
                          ),
                          Text('${view.secondsLeft} s'),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return MergeSemantics(child: Semantics(
      container: true,
      button: true,
      enabled: !resolving,
      label: label,
      onTap: resolving ? null : _activate,
      // The frame's Focus stays in the tree so screen readers follow keyboard and remote focus.
      child: _tvFocus(
        context,
        resolving ? null : _activate,
        ExcludeSemantics(
          child: Pressable(
            enabled: !resolving,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: resolving ? null : _activate,
              child: surface,
            ),
          ),
        ),
        radius: FlickTokens.ledgerRadius,
        tint: idle ? FlickTokens.focusFillOnLight : FlickTokens.focusFill,
        // An 8% tint over the red fill is invisible without a lift (Windows); the 12 dp card padding holds the plate.
        plate: true,
      ),
    ));
  }
}

class _AutoplayControl extends StatelessWidget {
  const _AutoplayControl({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  void _activate() => onChanged?.call(!value);

  @override
  Widget build(BuildContext context) => MergeSemantics(child: Semantics(
        container: true,
        label: 'Autoplay next episode',
        toggled: value,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : _activate,
        child: _tvFocus(
            context,
            onChanged == null ? null : _activate,
            ExcludeSemantics(child: Opacity(opacity: onChanged == null ? 0.38 : 1, child: Pressable(
              enabled: onChanged != null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: onChanged == null ? null : _activate,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: tvTarget(context) ? 64 : FlickTokens.minTouchTarget,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Autoplay',
                        style: (tvTarget(context) ? FlickTv.meta : FlickText.metadata).copyWith(
                          color: FlickTokens.textSecondary,
                        ),
                      ),
                      const SizedBox(width: FlickTokens.grid * 2),
                      LedgerSwitch(value),
                    ],
                  ),
                ),
              ),
            ))),
          ),
      ));
}

class _EpisodeHeader extends StatefulWidget {
  const _EpisodeHeader(this.episode);

  final NextEpisode episode;

  @override
  State<_EpisodeHeader> createState() => _EpisodeHeaderState();
}

class _EpisodeHeaderState extends State<_EpisodeHeader> {
  static final _labelPattern = RegExp(r'^S(\d+)\s*E(\d+)$');

  bool _failed = false;

  @override
  void didUpdateWidget(_EpisodeHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episode.thumbnail != widget.episode.thumbnail) _failed = false;
  }

  @override
  Widget build(BuildContext context) {
    final episode = widget.episode;
    final match = _labelPattern.firstMatch(episode.label);
    final url = _failed ? null : episode.thumbnail;
    // Inset 12 + mono "E00" + 8 at the current text scale, never under 48: "E04" must not wrap at 1.3×.
    final painter = TextPainter(text: TextSpan(text: 'E00', style: monoStyle), textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context))..layout();
    final gutter = (painter.width + FlickTokens.railGap + FlickTokens.grid * 2).clamp(FlickTokens.minTouchTarget, 96.0);
    painter.dispose();

    return Stack(
      children: [
        Positioned(
          left: gutter,
          top: 0,
          bottom: 0,
          width: 1,
          child: const ColoredBox(color: FlickTokens.outline),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Row(
            children: [
              SizedBox(
                width: gutter,
                child: Padding(
                  // Shares the left edge of the Next label and Watch credits (12 in from the card padding).
                  padding: const EdgeInsets.only(left: FlickTokens.railGap, right: FlickTokens.grid * 2),
                  child: match == null
                      ? Text(
                          episode.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle.copyWith(color: FlickTokens.textPrimary),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'S${match.group(1)}',
                              style: (tvTarget(context) ? FlickTv.meta : FlickText.metadata)
                                  .copyWith(color: FlickTokens.textSecondary),
                            ),
                            Text(
                              'E${match.group(2)!.padLeft(2, '0')}',
                              softWrap: false,
                              style: monoStyle.copyWith(color: FlickTokens.textPrimary),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(width: FlickTokens.railGap + 1),
              if (url != null && url.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                  child: SizedBox(
                    width: 96,
                    height: 54,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const Skeleton(radius: FlickTokens.artworkRadius),
                        NetImage(
                          url,
                          icon: false,
                          onError: () {
                            if (mounted && !_failed) setState(() => _failed = true);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: FlickTokens.railGap),
              ],
              Expanded(
                child: Text(
                  episode.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (tvTarget(context) ? FlickTv.card : device.desktop ? FlickText.button : FlickText.cardTitle)
                      .copyWith(
                    color: FlickTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Hidden cards leave input, focus and semantics immediately.
class _CardMotion extends StatelessWidget {
  const _CardMotion({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);

    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeFocus(
        excluding: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: visible ? 1 : 0),
            duration: visible ? FlickTokens.cardEnter : FlickTokens.cardExit,
            curve: FlickTokens.curveEmphasis,
            child: child,
            builder: (context, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: reduced ? Offset.zero : Offset(0, 8 * (1 - value)),
                child: Transform.scale(
                  scale: reduced ? 1 : 0.96 + 0.04 * value,
                  alignment: Alignment.bottomRight,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NextEpisodeButton extends StatelessWidget {
  const NextEpisodeButton({required this.onPressed, super.key});

  final VoidCallback? onPressed;

  void _next() {
    HapticFeedback.lightImpact();
    onPressed!();
  }

  @override
  Widget build(BuildContext context) => FlickButton(
        'Next episode',
        icon: Icons.skip_next,
        kind: FlickButtonKind.quiet,
        semanticsLabel: 'Play next episode',
        onPressed: onPressed == null ? null : _next,
      );
}
