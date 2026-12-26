import 'package:flutter/material.dart';

import '../live.dart';
import '../kit/pressable.dart';
import '../kit/queue_controls.dart';
import '../theme.dart';

/// The phone Live page, independent of the native video surface.
class LivePlayerPage extends StatelessWidget {
  const LivePlayerPage({required this.video, required this.title, required this.queue, required this.onLive,
    this.event, this.channel, this.feedback, super.key});
  final Widget video;
  final Widget queue;
  final String title;
  final LiveEvent? event;
  final LiveChannel? channel;
  final Widget? feedback;
  final VoidCallback onLive;

  @override
  Widget build(BuildContext context) => SafeArea(child: LayoutBuilder(builder: (_, box) => Column(children: [
    Row(children: [
      const SizedBox.square(dimension: 48, child: BackButton()),
      GoLiveButton(onPressed: onLive),
    ]),
    SizedBox(width: double.infinity, height: (box.maxWidth * 9 / 16).clamp(0, box.maxHeight / 2), child: video),
    Expanded(child: NestedScrollView(headerSliverBuilder: (_, _) => [SliverToBoxAdapter(
      child: Padding(padding: const EdgeInsets.all(FlickTokens.pageGutter), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(event?.name ?? title, style: FlickText.railHeading),
      if (event?.league.isNotEmpty == true) ...[
        const SizedBox(height: 8),
        Text(event!.league, style: FlickText.metadata),
      ],
      if (channel != null) ...[
        const SizedBox(height: 8),
        Semantics(liveRegion: true, child: Text('Server · ${channel!.name}', style: FlickText.metadata)),
      ],
      ?feedback,
    ])))], body: queue)),
  ])));
}

class GoLiveButton extends StatelessWidget {
  const GoLiveButton({required this.onPressed, super.key});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => FlickTooltip(message: 'Go live', child: Semantics(
    label: 'Go live', excludeSemantics: true, button: true, onTap: onPressed,
    child: QueueTextButton(onPressed: onPressed, child: const Text('Live'))));
}
