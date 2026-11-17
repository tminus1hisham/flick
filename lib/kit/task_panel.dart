import 'package:flutter/material.dart';

import '../theme.dart';
import 'focus.dart';
import 'tv_surface.dart';

/// A decision stays reachable while its explanation scrolls.
class FlickTaskPanel extends StatelessWidget {
  const FlickTaskPanel({required this.title, required this.details, required this.actions, super.key});
  final String title;
  final List<Widget> details, actions;
  @override
  Widget build(BuildContext context) => SafeArea(top: false, child: Padding(
    padding: const EdgeInsets.all(FlickTokens.pageGutter),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(header: true, child: Row(children: [
        const ExcludeSemantics(child: SlashMarker()), const SizedBox(width: FlickTokens.railGap),
        Expanded(child: Text(title, style: context.tv ? FlickTv.railHeading : FlickText.cardTitle)),
      ])),
      const SizedBox(height: FlickTokens.railGap),
      Flexible(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: details))),
      const SizedBox(height: FlickTokens.railGap),
      Wrap(spacing: FlickTokens.railGap, runSpacing: 8, alignment: WrapAlignment.end,
        children: [for (final action in actions) TvControl(child: action)]),
    ]),
  ));
}
