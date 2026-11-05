import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../theme.dart';

/// Overlay directly in the player's full-size Stack. The parent owns removal.
class PlayerToast extends StatelessWidget {
  const PlayerToast({required this.message, this.actionLabel, this.onAction, super.key});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  static final _tvBarText = FlickTv.page.fontSize! * FlickTv.page.height! + FlickTv.body.fontSize! * FlickTv.body.height!;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final still = MediaQuery.disableAnimationsOf(context);
    final phoneAction = !tv && actionLabel != null && onAction != null;
    final tvHint = tv && actionLabel != null;
    final radius = BorderRadius.circular(FlickTokens.controlRadius);
    final text = MediaQuery.textScalerOf(context);

    // Only the phone action takes part in hit testing, so touches on the message reach the player's controls.
    final card = Stack(children: [
      Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
        color: FlickTokens.surface1,
        borderRadius: radius,
        border: Border.all(color: FlickTokens.outline),
      )))),
      Padding(
        padding: EdgeInsets.only(left: FlickTokens.railGap, right: phoneAction ? FlickTokens.grid * 2 : FlickTokens.railGap),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const ExcludeSemantics(child: SlashMarker()),
          const SizedBox(width: FlickTokens.railGap),
          Flexible(child: IgnorePointer(child: Padding(
            padding: const EdgeInsets.symmetric(vertical: FlickTokens.grid * 2),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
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
              if (tvHint) ExcludeSemantics(child: Text('Press Up to undo',
                style: FlickTv.meta.copyWith(color: FlickTokens.textSecondary))),
            ]),
          ))),
          if (phoneAction) ...[
            const SizedBox(width: FlickTokens.grid * 2),
            Semantics(
              button: true,
              label: actionLabel!,
              onTap: onAction,
              // A 32 dp pill in a 48 dp target, so the action doesn't swell the card.
              child: ExcludeSemantics(child: TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  minimumSize: const Size(FlickTokens.minTouchTarget, FlickTokens.grid * 8),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  padding: const EdgeInsets.symmetric(horizontal: FlickTokens.railGap),
                  shape: const StadiumBorder(),
                  backgroundColor: FlickTokens.surface2,
                  foregroundColor: FlickTokens.textPrimary,
                  textStyle: FlickText.button,
                  animationDuration: still ? Duration.zero : FlickTokens.stateDuration,
                ),
                child: Text(actionLabel!, maxLines: 1, overflow: TextOverflow.ellipsis),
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
  const PlayerToastLayer({this.message, this.actionLabel, this.onAction, super.key});

  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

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
          : PlayerToast(key: ValueKey(message), message: message, actionLabel: actionLabel, onAction: onAction),
    );
  }
}
