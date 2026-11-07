import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../theme.dart';

/// Overlay directly in the player's full-size Stack. The parent owns removal.
class PlayerToast extends StatelessWidget {
  const PlayerToast({required this.message, super.key});

  final String message;

  static final _tvBarText = FlickTv.page.fontSize! * FlickTv.page.height! + FlickTv.body.fontSize! * FlickTv.body.height!;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final still = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(FlickTokens.controlRadius);
    final text = MediaQuery.textScalerOf(context);

    // Takes no touches, so they reach the player's controls.
    final card = IgnorePointer(child: DecoratedBox(
      decoration: BoxDecoration(
        color: FlickTokens.surface1,
        borderRadius: radius,
        border: Border.all(color: FlickTokens.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: FlickTokens.railGap),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const ExcludeSemantics(child: SlashMarker()),
          const SizedBox(width: FlickTokens.railGap),
          Flexible(child: Padding(
            padding: const EdgeInsets.symmetric(vertical: FlickTokens.grid * 2),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: message,
              child: ExcludeSemantics(child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textPrimary),
              )),
            ),
          )),
        ]),
      ),
    ));

    return ExcludeFocus(child: SafeArea(
      minimum: tv
          ? const EdgeInsets.symmetric(horizontal: FlickTv.insetH, vertical: FlickTv.insetV)
          : EdgeInsets.zero,
      child: Padding(
        // On TV, below the title and subtitle the bar shows at the top of the screen, whatever the text size.
        padding: tv ? EdgeInsets.only(top: text.scale(_tvBarText) + FlickTokens.grid) : const EdgeInsets.fromLTRB(
          FlickTokens.pageGutter,
          FlickTokens.grid * 16 + FlickTokens.railGap,
          FlickTokens.pageGutter,
          0,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: FlickTokens.grid * 140),
            child: TweenAnimationBuilder<double>(
              // Replaces the previous message immediately and restarts entry.
              key: ValueKey(message),
              tween: Tween<double>(begin: 0, end: 1),
              duration: still ? Duration.zero : FlickTokens.artworkFadeDuration,
              curve: FlickTokens.curveIn,
              child: card,
              builder: (context, value, child) => Opacity(
                opacity: value,
                alwaysIncludeSemantics: true,
                child: Transform.translate(
                  // Top-anchored: it comes down from the edge it sits near.
                  offset: Offset(0, still ? 0 : -FlickTokens.grid * 2 * (1 - value)),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    ));
  }
}

/// The player's toast: [message] appears at once and, when null, the last one fades out faster than it came in. A new
/// message replaces the old one outright, so the two never overlap.
class PlayerToastLayer extends StatelessWidget {
  const PlayerToastLayer({this.message, super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final message = this.message;
    return AnimatedSwitcher(
      // PlayerToast animates its own entry.
      duration: Duration.zero,
      reverseDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration,
      switchOutCurve: FlickTokens.curveOut,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.center, children: [if (message == null) ...previous, ?current]),
      child: message == null
          ? const SizedBox.shrink()
          : PlayerToast(key: ValueKey(message), message: message),
    );
  }
}
