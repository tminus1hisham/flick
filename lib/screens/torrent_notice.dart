import 'package:flutter/material.dart';

import '../data_saver.dart';
import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../state.dart';
import '../theme.dart';
import '../torrent.dart';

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
  return await showFlickSheet<bool>(context, (context) => const NoticeSheet(
    title: 'Before your first torrent',
    body: 'Torrents share your IP address with other people downloading the same file, and upload parts of the video while you watch. A VPN hides your IP.',
    primary: 'Continue',
    secondary: 'Cancel',
  )) ?? false;
}

/// The gate before anything streams. Answers true when it may spend mobile data. Spec: design/data-controls.md.
Future<bool> allowStreaming(BuildContext context, {String? size}) async {
  final metered = await networkMetered();
  dataSession.note(metered: metered);
  if (!metered) return true;
  final prompt = dataPrompt(settings.meteredPlayback, answered: dataSession.answered);
  if (prompt == null) return true;
  if (!context.mounted) return false;
  final go = await showDataNotice(context, startNotice(prompt, size: size));
  if (go && prompt == DataPrompt.ask) dataSession.answered = true;
  return go;
}

Future<bool> showDataNotice(BuildContext context, DataNotice notice) async =>
    noticeGoes(notice, await showFlickSheet<bool>(context, (_) => NoticeSheet.of(notice)));

/// Heading, a line of text, and a choice of two. Pops true for [primary], false for [secondary].
class NoticeSheet extends StatelessWidget {
  const NoticeSheet({required this.title, required this.body, required this.primary, required this.secondary, this.announce = false, super.key});

  factory NoticeSheet.of(DataNotice notice, {bool announce = false}) => NoticeSheet(
    title: notice.title, body: notice.body, primary: notice.primary, secondary: notice.secondary, announce: announce);

  final String title, body, primary, secondary;

  /// For a sheet the viewer didn't ask for and may not be looking at.
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;

    Widget button(String label, bool first) {
      void activate() => Navigator.pop(context, first);

      if (!tv) {
        return first
            ? FilledButton(onPressed: activate, child: Text(label))
            : OutlinedButton(onPressed: activate, child: Text(label));
      }

      return TvActionButton(label, onActivate: activate, primary: first, autofocus: first);
    }

    return InitialFocus(child: SingleChildScrollView(
      child: SafeArea(
        top: false,
        minimum: tv
            ? const EdgeInsets.symmetric(vertical: FlickTv.insetV)
            : EdgeInsets.zero,
        child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: FlickTokens.grid * 140),
          child: Padding(
            padding: const EdgeInsets.all(FlickTokens.pageGutter),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  liveRegion: announce,
                  child: Row(children: [
                    const ExcludeSemantics(child: SlashMarker()),
                    const SizedBox(width: FlickTokens.railGap),
                    Expanded(child: Text(
                      title,
                      style: (tv ? FlickTv.railHeading : FlickText.railHeading)
                          .copyWith(color: FlickTokens.textPrimary),
                    )),
                  ]),
                ),
                const SizedBox(height: FlickTokens.railGap),
                Text(
                  body,
                  style: (tv ? FlickTv.body : FlickText.body)
                      .copyWith(color: FlickTokens.textSecondary),
                ),
                const SizedBox(height: FlickTokens.sectionGap),
                // Side by side on wide screens, so the sheet fits a landscape phone without scrolling.
                if (MediaQuery.sizeOf(context).width >= FlickTokens.grid * 120 && MediaQuery.textScalerOf(context).scale(1) <= 1.3)
                  Row(children: [
                    Expanded(child: button(secondary, false)),
                    const SizedBox(width: FlickTokens.railGap),
                    Expanded(child: button(primary, true)),
                  ])
                else ...[
                  button(primary, true),
                  const SizedBox(height: FlickTokens.railGap),
                  button(secondary, false),
                ],
              ],
            ),
          ),
        )),
      ),
    ));
  }
}
