import 'package:flutter/material.dart';

import '../audio_sync.dart';
import '../kit/focus.dart';
import 'player_tools.dart';

/// The Audio sync row in the player tools sheet. The sheet's builder runs once,
/// so this listens for itself.
class AudioSyncRow extends StatelessWidget {
  const AudioSyncRow({required this.sync, super.key});

  final AudioSync sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      // A disabled button gives up focus, and the next Select would land on
      // whichever neighbour took it: possibly Reset. On TV the end stops are
      // no-ops instead. Writes never disable a step, for the same reason.
      final tv = context.tv;
      return ToolRow(
        icon: Icons.graphic_eq,
        label: 'Audio sync',
        child: ToolStepper(
          status: sync.label,
          position: .5 + sync.milliseconds / 10000,
          earlierLabel: 'Earlier',
          laterLabel: 'Later',
          onEarlier: tv || sync.canStepEarlier ? sync.earlier : null,
          onLater: tv || sync.canStepLater ? sync.later : null,
          onReset: sync.reset,
          error: sync.failed ? 'Could not change audio sync.' : null,
          onRetry: sync.failed ? sync.retry : null,
        ),
      );
    },
  );
}
