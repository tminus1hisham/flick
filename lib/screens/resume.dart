import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../kit/pressable.dart';
import '../kit/sheet.dart';
import '../kit/task_panel.dart';
import '../playback.dart';
import '../player_keys.dart' show playerTime;
import '../state.dart';
import '../theme.dart';

/// Null means dismissed; choosing a mode never changes the saved checkpoint.
Future<bool?> chooseStartOver(BuildContext context, Playback playback) async {
  final position = history.position(playback.type, playback.videoId, scope: playback.scope);
  if (position == Duration.zero) return false;
  return showFlickSheet<bool>(context, (context) => InitialFocus(child: FlickTaskPanel(
    title: playback.title,
    details: [if (playback.subtitle != null) Text(playback.subtitle!, style: context.tv ? FlickTv.meta : FlickText.metadata)],
    actions: [
      FlickButton('Resume · ${playerTime(position)}', kind: FlickButtonKind.primary, autofocus: true,
        onPressed: () => Navigator.pop(context, false)),
      FlickButton('Start over', kind: FlickButtonKind.quiet, onPressed: () => Navigator.pop(context, true)),
    ],
  )));
}
