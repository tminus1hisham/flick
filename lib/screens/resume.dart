import 'package:flutter/material.dart';

import '../kit/focus.dart';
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
      for (final (over, label) in [(false, 'Resume · ${playerTime(position)}'), (true, 'Start over')])
        FocusFrame.button(semanticLabel: label, autofocus: !over, onActivate: () => Navigator.pop(context, over),
          child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(padding: const EdgeInsets.all(12), child: Text(label, style: context.tv ? FlickTv.body : FlickText.button)))),
    ],
  )));
}
