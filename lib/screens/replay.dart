import 'package:flutter/material.dart';

import '../addons.dart';
import '../history.dart';
import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../kit/task_panel.dart';
import '../playback.dart';
import '../state.dart';
import '../theme.dart';
import '../upnext.dart';
import 'episodes.dart';

Playback titlePlayback(Meta meta) => (title: meta.name, subtitle: null, logo: meta.logo, poster: meta.poster,
  type: meta.type, videoId: meta.id, season: null, episode: null, scope: videoScope(meta.id, meta.scope), meta: meta);

Widget replayAction(BuildContext context, String label, VoidCallback? action, {bool autofocus = false}) =>
  FocusFrame.button(semanticLabel: label, autofocus: autofocus, onActivate: action,
    child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(label,
        style: context.tv ? FlickTv.body : FlickText.button))));

Future<Video?> chooseRestartVideo(BuildContext context, Meta meta, {bool downloadedOnly = false}) async {
  final first = downloadedOnly ? meta.videos.where((v) => v.season == 1 && v.episode == 1).firstOrNull : firstReleasedVideo(meta.videos);
  final beginning = await showFlickSheet<bool>(context, (context) => InitialFocus(child: FlickTaskPanel(
    title: 'Restart ${meta.name}', details: [
      if (meta.videos.isEmpty) const Text('No episodes are listed yet.'),
      if (downloadedOnly) const Text('Only saved episodes are listed while title details are unavailable.'),
    ], actions: [
      replayAction(context, 'Start from the beginning', first == null ? null : () => Navigator.pop(context, true), autofocus: true),
      replayAction(context, 'Choose season / episode', meta.videos.isEmpty ? null : () => Navigator.pop(context, false)),
    ],
  )));
  if (beginning == null || !context.mounted) return null;
  if (beginning) return first;
  return showFlickSheet<Video>(context, (_) => SizedBox(height: MediaQuery.sizeOf(context).height * .65,
    child: EpisodesPanel(meta: meta, current: '', resolve: (video) async => video)));
}

Future<void> replayTitle(BuildContext context, Meta meta) async {
  final video = meta.type == 'series' ? await chooseRestartVideo(context, meta) : null;
  if (!context.mounted || meta.type == 'series' && video == null) return;
  await play(context, null, video == null ? titlePlayback(meta) : episodePlayback(meta, video),
    start: Duration.zero, restart: video != null, preferDownload: true, local: true);
}

class ReplayTitleAction extends StatelessWidget {
  const ReplayTitleAction(this.meta, {super.key});
  final Meta meta;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: history, builder: (context, _) {
    final series = meta.type == 'series';
    if (!series && (meta.type != 'movie' || !history.isWatched(meta.type, meta.id, scope: meta.scope))) {
      return const SizedBox.shrink();
    }
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child:
      replayAction(context, series ? 'Restart' : 'Rewatch', () => replayTitle(context, meta)));
  });
}
