import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../theme.dart';

/// Overlay directly in the player's full-size Stack. The parent owns removal.
class PlayerToast extends StatelessWidget {
  const PlayerToast({required this.message, this.actionLabel, this.onAction, super.key});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final still = MediaQuery.disableAnimationsOf(context);
    final phoneAction = !tv && actionLabel != null && onAction != null;
    final tvHint = tv && actionLabel != null;
    final radius = BorderRadius.circular(FlickTokens.controlRadius);

    // Only the phone action takes part in hit testing, so touches on the message reach the player's controls.
    final card = Stack(children: [
      Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
        color: FlickTokens.surface1,
        borderRadius: radius,
        border: Border.all(color: FlickTokens.outline),
      )))),
      Padding(
        padding: EdgeInsets.fromLTRB(FlickTokens.railGap, FlickTokens.grid * 2,
          phoneAction ? FlickTokens.grid * 2 : FlickTokens.railGap, FlickTokens.grid * 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const ExcludeSemantics(child: SlashMarker()),
          const SizedBox(width: FlickTokens.railGap),
          Flexible(child: IgnorePointer(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
              container: true,
              liveRegion: true,
              label: tvHint ? '$message. Press Up to undo' : message,
              child: ExcludeSemantics(child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textPrimary),
              )),
            ),
            if (tvHint) Text('Press Up to undo',
              style: FlickTv.meta.copyWith(color: FlickTokens.textSecondary)),
          ]))),
          if (phoneAction) ...[
            const SizedBox(width: FlickTokens.grid * 2),
            Semantics(
              button: true,
              label: actionLabel!,
              onTap: onAction,
              child: ExcludeSemantics(child: Material(
                color: FlickTokens.surface2,
                // Concentric with the card's corner, 8 dp further in.
                borderRadius: BorderRadius.circular(FlickTokens.controlRadius - FlickTokens.grid * 2),
                child: TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(FlickTokens.minTouchTarget, FlickTokens.minTouchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: FlickTokens.railGap),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FlickTokens.controlRadius - FlickTokens.grid * 2)),
                    foregroundColor: FlickTokens.textPrimary,
                    textStyle: FlickText.button,
                    animationDuration: still ? Duration.zero : FlickTokens.stateDuration,
                  ),
                  child: Text(actionLabel!, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              )),
            ),
          ],
        ]),
      ),
    ]);

    return ExcludeFocus(child: SafeArea(
      minimum: tv
          ? const EdgeInsets.symmetric(horizontal: FlickTv.insetH, vertical: FlickTv.insetV)
          : EdgeInsets.zero,
      child: Padding(
        // On TV, below the title the bar shows at the top of the screen.
        padding: tv ? const EdgeInsets.only(top: FlickTokens.grid * 14) : const EdgeInsets.fromLTRB(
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
