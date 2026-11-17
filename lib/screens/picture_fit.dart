import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../state.dart';
import '../theme.dart';
import '../kit/choice.dart';
import 'player_tools.dart';

const pictureFits = [(BoxFit.contain, 'Fit'), (BoxFit.cover, 'Fill'), (BoxFit.fill, 'Stretch')];

/// Changes the picture at once, then saves. A failed save answers false and leaves the picture as chosen.
Future<bool> choosePictureFit(ValueNotifier<BoxFit> picture, BoxFit fit) async {
  picture.value = fit;
  try {
    await settings.saveVideoFit(fit);
    return true;
  } catch (_) {
    await settings.restoreSaved();
    return false;
  }
}

/// The Picture row of the player tools. It listens itself because the sheet's builder runs once.
class PictureFitRow extends StatelessWidget {
  const PictureFitRow({required this.picture, required this.onChanged, super.key});

  final ValueListenable<BoxFit> picture;
  final ValueChanged<BoxFit> onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: picture,
    builder: (context, fit, _) => ToolRow(
      icon: Icons.fit_screen,
      label: 'Picture',
      value: pictureFits.firstWhere((item) => item.$1 == fit, orElse: () => pictureFits.first).$2,
      // The remote starts on the picture choice, with playback options reachable above it.
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (option, label) in pictureFits) FlickChoice(selected: option == fit,
          autofocus: context.tv && option == fit, onSelected: (_) { if (option != fit) onChanged(option); },
          label: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 48, height: 32, child: Center(child: Container(
              width: option == BoxFit.contain ? 40 : 48, height: option == BoxFit.contain ? 20 : 28,
              decoration: BoxDecoration(border: Border.all(color: FlickTokens.textSecondary),
                borderRadius: BorderRadius.circular(FlickTokens.grid)),
              child: option == BoxFit.cover ? const Center(child: Icon(Icons.crop, size: 16)) : null))),
            Text(label),
          ])),
      ]),
    ),
  );
}
