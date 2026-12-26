import 'package:flutter/material.dart';

import '../theme.dart';
import 'focus.dart';

/// A quiet option: selection uses the house slash, focus uses a quiet tint.
class FlickChoice extends StatelessWidget {
  const FlickChoice({required this.label, required this.selected,
    required this.onSelected, this.autofocus = false, this.avatar, this.preview, this.focusNode, this.pill = false, super.key});
  final Widget label;
  final Widget? avatar;
  final Widget? preview;
  final FocusNode? focusNode;
  final bool selected, autofocus;

  /// The compact house pill: 32 dp to look at, 48 dp to press. For filters above a list.
  final bool pill;
  final ValueChanged<bool>? onSelected;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected, inMutuallyExclusiveGroup: true, enabled: onSelected != null,
    child: RevealArea(child: FocusFrame.button(autofocus: autofocus, focusNode: focusNode, compact: false, radius: pill ? FlickTokens.pillRadius : FlickTokens.controlRadius,
      onActivate: onSelected == null ? null : () => onSelected!(!selected),
      child: pill ? _pill(context) : Container(constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: selected ? FlickTokens.surface2 : null,
          borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
        child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          ?preview,
          Row(mainAxisSize: MainAxisSize.min, children: [
          Visibility(visible: selected, maintainSize: true, maintainAnimation: true, maintainState: true,
            child: const SlashMarker()), const SizedBox(width: 8),
          if (avatar != null) ...[ExcludeSemantics(child: IconTheme.merge(data: const IconThemeData(size: 18), child: avatar!)), const SizedBox(width: 8)],
          Flexible(child: DefaultTextStyle.merge(
            style: (context.tv ? FlickTv.body : FlickText.button).copyWith(
              color: selected ? FlickTokens.textPrimary : FlickTokens.textSecondary), child: label)),
        ])])),
    )),
  );

  Widget _pill(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Container(
    constraints: const BoxConstraints(minHeight: 32, minWidth: FlickTokens.minTouchTarget),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(color: selected ? FlickTokens.surface2 : FlickTokens.surface1,
      borderRadius: BorderRadius.circular(FlickTokens.pillRadius)),
    child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (selected) ...[const SlashMarker(), const SizedBox(width: 8)] else const HalfSlash(),
      Flexible(child: DefaultTextStyle.merge(style: (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(
        color: selected ? FlickTokens.textPrimary : FlickTokens.textSecondary), child: label)),
      if (!selected) const HalfSlash(),
    ]),
  ));
}
