import 'package:flutter/material.dart';

import '../addons.dart';
import '../history.dart';
import '../kit/focus.dart';
import '../kit/pressable.dart';
import '../kit/sheet.dart';
import '../kit/task_panel.dart';
import '../playback.dart';
import '../player_keys.dart' show playerTime;
import '../state.dart';
import '../upnext.dart';
import 'episodes.dart';
import 'watch_now.dart' show videoToWatch;

/// [poster] is what the caller already shows, for a source whose details carry none.
Playback titlePlayback(Meta meta, {String? poster}) => (title: meta.name, subtitle: null, logo: meta.logo, poster: meta.poster ?? poster,
  type: meta.type, videoId: meta.id, season: null, episode: null, scope: videoScope(meta.id, meta.scope), meta: meta);

Widget replayAction(BuildContext context, String label, VoidCallback? action,
  {bool autofocus = false, FlickButtonKind kind = FlickButtonKind.secondary}) =>
  FlickButton(label, onPressed: action, autofocus: autofocus, kind: kind);

Future<Video?> chooseRestartVideo(BuildContext context, Meta meta, {bool downloadedOnly = false}) async {
  final first = downloadedOnly ? meta.videos.where((v) => v.season == 1 && v.episode == 1).firstOrNull : firstReleasedVideo(meta.videos);
  final beginning = await showFlickSheet<bool>(context, (context) => InitialFocus(child: FlickTaskPanel(
    title: 'Restart ${meta.name}', details: [
      if (meta.videos.isEmpty) const Text('No episodes are listed yet.'),
      if (downloadedOnly) const Text('Only saved episodes are listed while title details are unavailable.'),
    ], actions: [
      replayAction(context, 'Start from the beginning', first == null ? null : () => Navigator.pop(context, true), autofocus: true, kind: FlickButtonKind.primary),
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

/// Restart once there is something to go back from: a show or film that has been started. Rewatch for a finished film.
String? replayLabel(Meta meta) {
  bool started(String id) => history.position(meta.type, id, scope: meta.scope) > Duration.zero;
  bool watched(String id) => history.isWatched(meta.type, id, scope: meta.scope);
  if (meta.type == 'series') return meta.videos.any((v) => started(v.id) || watched(v.id)) ? 'Restart' : null;
  return meta.type != 'movie' ? null : started(meta.id) ? 'Restart' : watched(meta.id) ? 'Rewatch' : null;
}

/// What the main button says, the same on Quick Look and the Title page: Play or Resume, then the episode, or for a
/// film where it resumes.
String playLabel(String type, String videoId, {ContentScope? scope, int? season, int? episode}) {
  final at = history.position(type, videoId, scope: scope);
  final verb = at > Duration.zero ? 'Resume' : 'Play';
  if (season != null && episode != null) return '$verb ${episodeLabel(season, episode)}';
  return at > Duration.zero && type != 'series' ? '$verb ${playerTime(at)}' : verb;
}

/// What the Title page's main button starts: [video], or the film, or the episode Watch Now would open. Null when
/// nothing can start by itself: no automatic source, an episode still to air or locked, or a show that is caught up.
({Playback playback, String label})? mainPlay(Meta meta, {Video? video, String? poster}) {
  final series = meta.type == 'series';
  if (series) video ??= videoToWatch(meta, history.entries, watched: history.watchedLatestFirst);
  if (series && video == null || video?.released?.isAfter(DateTime.now()) == true) return null;
  final playback = video == null ? titlePlayback(meta, poster: poster) : episodePlayback(meta, video);
  if (addons.autoSources(playback.type, playback.videoId).isEmpty) return null;
  if (meta.scope?.provider == 'bundled:$dramaWaveId' && video != null &&
      addons.dramaWave.access(video.id) != DramaWaveAccess.free) { return null; }
  return (playback: playback, label: playLabel(playback.type, playback.videoId, scope: playback.scope,
    season: playback.season, episode: playback.episode));
}
