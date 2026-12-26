import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../theme.dart';

/// An episode's watched mark, which is also its control. An eye: outlined to mark as seen, filled once seen, so the
/// state reads by shape as well as tone. Spec: design/watched.md.
class WatchedToggle extends StatelessWidget {
  const WatchedToggle({required this.watched, required this.label, required this.onPressed, super.key});

  final bool watched;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    // Only a change animates: a row built while scrolling starts settled.
    final glyph = SizedBox.square(dimension: FlickTokens.minTouchTarget, child: Center(child: AnimatedSwitcher(
      duration: still ? Duration.zero : FlickTokens.stateDuration,
      switchInCurve: FlickTokens.curveIn,
      switchOutCurve: FlickTokens.curveOut,
      child: Icon(watched ? Icons.visibility : Icons.visibility_outlined, key: ValueKey(watched), size: 24,
        color: watched ? FlickTokens.textPrimary : FlickTokens.textSecondary),
    )));
    if (context.tv) {
      return Semantics(toggled: watched, child: FocusFrame.button(semanticLabel: label, onActivate: onPressed, child: glyph));  // stock:allow toggle
    }
    return Semantics(container: true, button: true, toggled: watched, label: label, onTap: onPressed, excludeSemantics: true,
      child: InkResponse(onTap: onPressed, radius: FlickTokens.minTouchTarget / 2, child: glyph));
  }
}

/// The line along a thumbnail's bottom edge, for a [Stack]: the accent for how far in, or a full quiet line once
/// [watched]. One line, so a season reads as a column of them.
class ThumbnailProgress extends StatelessWidget {
  const ThumbnailProgress({required this.value, this.watched = false, super.key});

  final double value;
  final bool watched;

  @override
  Widget build(BuildContext context) => Positioned(left: 0, right: 0, bottom: 0, height: FlickTokens.grid,
    child: ExcludeSemantics(child: ColoredBox(
      color: FlickTokens.background.withValues(alpha: 0.6),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: watched ? 1 : value.clamp(0.0, 1.0),
        child: ColoredBox(color: watched ? FlickTokens.textSecondary : FlickTokens.progress),
      ),
    )));
}

/// The house slash and "Next", in the row Watch Now would open. The row's own label says it aloud.
class NextMarker extends StatelessWidget {
  const NextMarker({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: [
    const SlashMarker(),
    const SizedBox(width: FlickTokens.grid * 2),
    Text('Next', style: (context.tv ? FlickTv.meta : FlickText.metadata)
      .copyWith(color: FlickTokens.textPrimary, fontWeight: FontWeight.bold)),
  ]));
}
