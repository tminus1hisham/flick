import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../state.dart';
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
      // The remote starts on the picture choice, with playback options reachable above it.
      child: ToolChoices<BoxFit>(label: 'Picture', options: pictureFits, value: fit, onChanged: onChanged, autofocus: context.tv),
    ),
  );
}
