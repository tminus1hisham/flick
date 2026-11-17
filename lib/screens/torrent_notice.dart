import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../kit/task_panel.dart';
import '../state.dart';
import '../theme.dart';

/// Asks once, before the first torrent connects. Answers true when torrents may connect. A failed save still lets
/// this playback go ahead, and the notice shows again next time.
Future<bool> confirmTorrents(BuildContext context) async {
  if (settings.torrentNoticeSeen) return true;
  await WidgetsBinding.instance.endOfFrame;
  if (!context.mounted || !await showTorrentNotice(context)) return false;
  await settings.saveTorrentNoticeSeen().catchError((Object _) => false);
  return true;
}

/// The caller owns the once-only preference and connects only after Continue.
Future<bool> showTorrentNotice(BuildContext context) async {
  return await showFlickSheet<bool>(context, (context) => const _TorrentNotice()) ?? false;
}

class _TorrentNotice extends StatelessWidget {
  const _TorrentNotice();

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;

    Widget button(String label, bool proceed) {
      void activate() => Navigator.pop(context, proceed);

      if (!tv) {
        return proceed
            ? FilledButton(onPressed: activate, child: Text(label))
            : OutlinedButton(onPressed: activate, child: Text(label));
      }

      return TvActionButton(label, onActivate: activate, primary: proceed, autofocus: proceed);
    }

    return InitialFocus(child: FlickTaskPanel(title: 'Before your first torrent', details: [
      Text('Torrents share your IP address with other people downloading the same file, and upload parts of the video while you watch. A VPN hides your IP.',
        style: (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary)),
    ], actions: [button('Cancel', false), button('Continue', true)]));
  }
}
