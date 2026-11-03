import 'package:flutter/material.dart';

import '../live.dart';
import '../theme.dart';

/// The phone Live page, independent of the native video surface.
class LivePlayerPage extends StatelessWidget {
  const LivePlayerPage({required this.video, required this.title, required this.onQueue,
    this.event, this.channel, this.feedback, super.key});
  final Widget video;
  final String title;
  final LiveEvent? event;
  final LiveChannel? channel;
  final Widget? feedback;
  final VoidCallback onQueue;

  @override
  Widget build(BuildContext context) => SafeArea(child: LayoutBuilder(builder: (_, box) => Column(children: [
    Row(children: [
      const SizedBox.square(dimension: 48, child: BackButton()),
      Expanded(child: Text('Live', style: FlickText.button)),
    ]),
    SizedBox(width: double.infinity, height: (box.maxWidth * 9 / 16).clamp(0, box.maxHeight / 2), child: video),
    Expanded(child: ListView(padding: const EdgeInsets.all(FlickTokens.pageGutter), children: [
      Text(event?.name ?? title, style: FlickText.railHeading),
      if (event?.league.isNotEmpty == true) ...[
        const SizedBox(height: 8),
        Text(event!.league, style: FlickText.metadata),
      ],
      if (channel != null) ...[
        const SizedBox(height: 8),
        Semantics(liveRegion: true, child: Text('Server · ${channel!.name}', style: FlickText.metadata)),
      ],
      const SizedBox(height: 12),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(
        onPressed: onQueue, icon: const Icon(Icons.playlist_play),
        label: const Text('Queue / Server'))),
      ?feedback,
    ])),
  ])));
}
