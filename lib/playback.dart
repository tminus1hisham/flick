import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'addons.dart';
import 'companion.dart';
import 'screens/companion.dart';
import 'data_saver.dart';
import 'history.dart';
import 'downloads.dart' show DownloadState;
import 'offline_subtitles.dart' show OfflineSubtitle;
import 'kit/route.dart';
import 'live.dart';
import 'net_speed.dart';
import 'player_engine.dart';
import 'queue.dart';
import 'screens/movie_queue.dart';
import 'screens/player.dart';
import 'screens/drama_feed.dart';
import 'screens/title.dart';
import 'screens/torrent_notice.dart';
import 'state.dart';
import 'stream_pick.dart';
import 'stream_start.dart';
import 'torrent.dart';
import 'touch_lock.dart';
import 'upnext.dart';

/// What the player needs to name a title and find its subtitles; [meta], when known, finds the next episode and runtime.
typedef Playback = ({
  ContentScope? scope,
  String title,
  String? subtitle,
  String? logo,
  String? poster,
  String type,
  String videoId,
  int? season,
  int? episode,
  Meta? meta,
});

Future<void> playLive(BuildContext context, String title, LiveSource source, Future<LiveSource> Function() resolve,
    {LiveEvent? event, LiveChannel? channel, LiveClient? client}) async {
  if (!await allowStreaming(context) || !context.mounted) return;
  await Navigator.push<void>(context, EpisodeRoute(builder: (_) => PlayerScreen(
    title: title, source: source.url, headers: source.headers, live: true, resolveLive: resolve,
    liveEvent: event, liveChannel: channel, liveClient: client,
  )));
}

Playback moviePlayback(QueuedMovie item) => (title: item.title, subtitle: null, logo: null,
  poster: item.poster, type: 'movie', videoId: item.id, season: null, episode: null, scope: item.scope, meta: null);

class MovieNext {
  MovieNext(this.choice);
  final MovieChoice choice;
}

/// A deliberate title/replay choice, resolved before leaving the completed player.
class TitleNext {
  const TitleNext(this.playback, {this.restart = false, this.partialMeta = false});
  final Playback playback;
  final bool restart;
  final bool partialMeta;
}

typedef LocalReplay = ({String path, String id, List<Subtitle> subtitles, OfflineSubtitle? caption});

Meta? downloadedSeriesMeta(Playback p) {
  if (p.type != 'series') return null;
  final id = p.scope?.titleId ?? p.videoId.split(':').first;
  final all = [p, for (final d in downloads.items) if (d.state == DownloadState.done) d.playback,
    for (final d in downloads.torrentRecords) d.stream.playback,
    for (final r in downloads.records) if (downloads.streamOf(r) case final d?) d.playback];
  final episodes = <String, Video>{};
  for (final q in all) {
    if (q.type != p.type || q.scope != p.scope || (q.scope == null && q.videoId.split(':').first != id)) continue;
    final parts = q.videoId.split(':');
    final season = q.season ?? (parts.length == 3 ? int.tryParse(parts[1]) : null);
    final episode = q.episode ?? (parts.length == 3 ? int.tryParse(parts[2]) : null);
    if (season == null || episode == null) continue;
    episodes[q.videoId] = (id: q.videoId, title: q.subtitle ?? episodeLabel(season, episode), season: season,
      episode: episode, released: null, thumbnail: null, imdb: null);
  }
  if (episodes.isEmpty) return null;
  return (id: id, type: p.type, name: p.title, poster: p.poster, background: null, logo: p.logo,
    scope: p.scope, description: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null,
    genres: [], trailers: [], videos: episodes.values.toList());
}

Future<LocalReplay?> localReplay(Playback p) async {
  bool same(Playback q) => p.type == q.type && p.videoId == q.videoId &&
    videoScope(p.videoId, p.scope) == videoScope(q.videoId, q.scope);
  for (final d in downloads.items) {
    if (d.state == DownloadState.done && same(d.playback) && await File(d.path).exists()) {
      return (path: d.path, id: d.taskId, subtitles: d.subtitles, caption: await downloads.subtitles.get(d.taskId));
    }
  }
  final candidates = [for (final d in downloads.torrentRecords) (id: d.taskId, stream: d.stream),
    for (final r in downloads.records) if (downloads.streamOf(r) case final stream?) (id: r.taskId, stream: stream)];
  for (final d in candidates) {
    if (!same(d.stream.playback)) continue;
    final path = await downloads.localPath(d.id);
    if (path != null && await File(path).exists()) {
      return (path: path, id: d.id, subtitles: d.stream.subtitles, caption: await downloads.subtitles.get(d.id));
    }
  }
  return null;
}

/// Direct offline player routes use the same queue handoff as addon playback.
Future<void> continueMovieQueue(BuildContext context, Object? result) async {
  if (result is TitleNext && context.mounted) {
    await play(context, null, result.playback, start: Duration.zero, restart: result.restart,
      partialMeta: result.partialMeta, preferDownload: true, local: true);
    return;
  }
  if (result is! MovieNext || !context.mounted) return;
  final choice = result.choice;
  await play(context, choice.stream, moviePlayback(choice.item), addon: choice.addon,
    start: choice.item.start, queued: choice.item, local: true);
}

/// One episode's [Playback]; the Streams screen and Up Next both build it here so they stay identical.
Playback episodePlayback(Meta meta, Video video) {
  final ep = episodeLabel(video.season, video.episode);
  return (
    title: meta.name,
    subtitle: video.title.isEmpty ? ep : '$ep · ${video.title}',
    logo: meta.logo,
    poster: meta.poster,
    type: meta.type,
    videoId: video.id,
    season: video.season,
    episode: video.episode,
    meta: meta,
    scope: videoScope(video.id, meta.scope),
  );
}

/// The history entry for the episode to offer after [videoId]: see `design/watched.md`.
WatchProgress? nextUpAfter(Meta meta, String videoId) {
  final video = history.restartCursor(meta.type, meta.id, scope: meta.scope) != null
    ? nextReleasedVideo(meta.videos, videoId)
    : nextUnwatched(meta.videos, videoId, (v) => history.isWatched(meta.type, v.id, scope: meta.scope));
  if (video == null) return null;
  final p = episodePlayback(meta, video);
  return WatchProgress(type: p.type, videoId: p.videoId, scope: p.scope, title: p.title, subtitle: p.subtitle,
    poster: p.poster, artwork: video.thumbnail ?? meta.background,
    position: Duration.zero, duration: Duration.zero, isNext: true);
}

WatchProgress? nextUpFor(Playback p) {
  final meta = p.meta;
  return meta == null ? null : nextUpAfter(meta, p.videoId);
}

/// What an addon episode's player pops with when the user moves on to the next episode.
sealed class AddonNext {}

/// The next episode's stream in the same binge group: plays straight away.
final class NextStream extends AddonNext {
  NextStream(this.stream, this.playback, this.addon, {this.sameAddon = false});
  final AddonStream stream;
  final Playback playback;
  final Addon addon;
  final bool sameAddon;
}

/// The next episode with no release to continue: the best stream is chosen again.
final class BestStream extends AddonNext {
  BestStream(this.playback);
  final Playback playback;
}

/// No stream to continue with: the user picks one on the next episode's Streams screen.
final class PickStream extends AddonNext {
  PickStream(this.meta, this.video);
  final Meta meta;
  final Video video;
}

/// Leaves a failed exact resume for the existing server picker.
class ChooseResumeServer {
  const ChooseResumeServer();
}

/// Plays [s], or the best stream for [p] when it is null: externalUrl goes to the service's app or site, anything else
/// to the player, which starts it and moves to another stream if it fails or is too slow. [addon] (the source of [s])
/// lets Up Next find the next episode's stream in the same binge group. Returns when the user is back on a stream list.
Future<void> play(BuildContext context, AddonStream? s, Playback p, {Addon? addon, Duration? start, QueuedMovie? queued, bool fade = false,
    ResumeSource? resume, ResumeSource? source, Future<AddonStream> Function()? resolveResume, VoidCallback? onChooseServer,
    String? companionRequest, bool local = false, bool restart = false, bool preferDownload = false, bool partialMeta = false}) async {
  if (!local && !device.tv && companion.connected && companionRequest == null && s?.externalUrl == null) {
    await sendCompanionPlayback(context, p, start ?? history.position(p.type, p.videoId, scope: p.scope));
    return;
  }
  queued ??= movieQueue.items.where((m) => m.sameMovie(p.videoId, addon?.base, scope: p.scope) && p.type == 'movie').firstOrNull;
  if (!device.tv && p.scope?.provider == 'bundled:$dramaWaveId' && p.meta != null && !partialMeta) {
    if (!await allowStreaming(context) || !context.mounted) return;
    final result = await Navigator.push<Object?>(context, EpisodeRoute(builder: (_) => DramaFeedScreen(
      starter: StreamStarter(p, first: s, addon: addon, resume: resume, source: source, resolveResume: resolveResume),
      start: start, restart: restart, companionRequest: companionRequest)));
    if (result is ChooseResumeServer) onChooseServer?.call();
    return;
  }
  final lock = TouchLock();
  var sameAddon = false;
  try {
    for (var moved = false;; moved = true) {
      final external = s?.externalUrl;
      if (external != null) {
        await openExternal(external);
        return;
      }
      if (s != null && s.url == null && s.infoHash == null) throw ArgumentError('Stream has no playable source');
      // Nobody chose this release: it carried over from the last video, so the mobile data limit still applies.
      if (moved && s != null && await _overDataCap(s)) (s, addon) = (null, sameAddon ? addon : null);
      final title = p.subtitle == null ? p.title : '${p.title} · ${p.subtitle}';
      final starter = StreamStarter(p, first: s, addon: addon, sameAddon: sameAddon, resume: resume, source: source, resolveResume: resolveResume);
      final offline = preferDownload ? await localReplay(p) : null;
      if (!context.mounted || offline == null && !await allowStreaming(context, size: s == null ? null : describe(s).size) || !context.mounted) {
        await starter.close();
        return;
      }
      starter.confirmOverLimit = (smallest) async {
        final info = describe(smallest);
        return context.mounted && await showDataNotice(context, overLimitNotice(info.quality, size: info.size));
      };
      final pending = queued;
      void started() {
        if (pending != null) movieQueue.remove(pending);
      }
      final following = p.meta == null ? null : nextReleasedVideo(p.meta!.videos, p.videoId);
      final next = partialMeta ? null : offline == null ? _nextUp(starter, p) : following == null ? null : Future<NextUp?>.value((
        episode: (label: episodeLabel(following.season, following.episode), title: following.title, thumbnail: following.thumbnail),
        resolve: () async => TitleNext(episodePlayback(p.meta!, following), partialMeta: partialMeta),
      ));
      final video = p, from = start;
      final handOff = fade && !moved;
      final result = await Navigator.push<Object?>(context, EpisodeRoute(next: moved || fade, crossfade: handOff, builder: (_) => PlayerScreen(
          title: title, starter: offline == null ? starter : null, source: offline?.path ?? '',
          downloadId: offline?.id, offlineSubtitle: offline?.caption, subtitles: offline?.subtitles ?? const [],
          playback: video, start: from, onStarted: started, next: next, restart: restart, partialMeta: partialMeta,
          resolveEpisode: video.type == 'series' && video.meta != null && video.meta!.videos.isNotEmpty
            ? offline != null ? (episode) async => TitleNext(episodePlayback(video.meta!, episode), partialMeta: partialMeta)
              : (episode) => resolveEpisode(starter, episode) : null,
          panelShown: handOff, touchLock: lock, companionRequest: moved ? null : companionRequest)));
      // Before the next episode's add (same season pack), or this release would remove the torrent under it.
      await starter.close();
      // The next player's video output is made only once this one's is gone: overlapping them froze the picture
      // after a few episodes on Windows while the audio played on.
      await playersSettled();
      if (!context.mounted) return;
      if (result is ChooseResumeServer) {
        onChooseServer?.call();
        return;
      }
      resume = source = null;
      resolveResume = null;
      sameAddon = false;
      restart = false;
      switch (result) {
        case TitleNext r:
          (s, p, addon, queued, start) = (null, r.playback, null, null, Duration.zero);
          restart = r.restart;
          partialMeta = r.partialMeta;
          preferDownload = true;
        case MovieNext r:
          final choice = r.choice;
          (s, p, addon, queued, start) = (choice.stream, moviePlayback(choice.item), choice.addon, choice.item, choice.item.start);
        case NextStream r:
          (s, p, addon) = (r.stream, r.playback, r.addon);
          sameAddon = r.sameAddon;
          start = null;
          queued = null;
        case BestStream r:
          (s, p, addon) = (null, r.playback, null);
          start = null;
          queued = null;
        case PickStream r:
          Navigator.push(context, EpisodeRoute(builder: (_) => StreamsScreen(r.meta, r.video), next: true));
          return;
        default:
          return;
      }
    }
  } finally {
    // A player handed off but none followed (a stream list, an error, Back): bring the bars and window back.
    if (PlayerScreen.handingOff) {
      PlayerScreen.handingOff = false;
      restorePlayerChrome();
    }
  }
}

Future<bool> _overDataCap(AddonStream s) async {
  if (!await networkMetered()) return false;
  final cap = dataCap(settings.meteredPlayback);
  return cap != null && qualityRank(describe(s).quality) > cap;
}

/// Manual episode choice stays with the playing pack or its addon; a failed lookup leaves playback in place.
Future<NextStream> resolveEpisode(StreamStarter starter, Video video) async {
  final current = starter.current;
  final addon = current?.addon ?? starter.addon;
  final meta = starter.playback.meta;
  if (meta == null || addon == null || !addons.isEnabled(addon)) throw StateError('Source unavailable');
  final playback = episodePlayback(meta, video);
  final stream = current?.stream ?? starter.first;
  final torrent = current?.torrent;
  if (torrent != null && stream?.infoHash != null && video.season != null && video.episode != null) {
    final matches = episodeFiles(await torrent.engine.files(torrent.id), season: video.season!, episode: video.episode!);
    if (matches.length == 1) {
      final file = matches.single;
      return NextStream((name: stream!.name, title: video.title, infoHash: stream.infoHash, fileIdx: file.index,
        url: null, externalUrl: null, trackers: stream.trackers, filename: file.name, headers: const {},
        subtitles: const [], videoSize: file.size, videoHash: null, bingeGroup: stream.bingeGroup), playback, addon, sameAddon: true);
    }
  }
  final streams = (await addons.streams(addon, meta.type, video.id))
    .where((s) => playable(s) && (s.url != null || s.infoHash != null)).toList();
  final match = stream?.bingeGroup == null ? null : bingeMatch(streams, stream!.bingeGroup!);
  final metered = await networkMetered();
  final ranked = rankStreams(streams.map((s) => (stream: s, addon: addon)), tv: device.tv,
    metered: metered, speed: connectionSpeed(metered: metered), maxQuality: settings.maxQuality);
  final picked = match ?? ranked.firstOrNull?.stream;
  if (picked == null) throw StateError('Episode unavailable from this source');
  return NextStream(picked, playback, addon, sameAddon: true);
}

/// Up Next for an addon episode: null for movies and the last episode. It follows whichever stream is playing by then.
Future<NextUp?>? _nextUp(StreamStarter starter, Playback p) {
  final meta = p.meta;
  final video = meta == null ? null : nextReleasedVideo(meta.videos, p.videoId);
  if (meta == null || video == null) return null;
  if (meta.scope?.provider == 'bundled:$dramaWaveId' &&
      addons.dramaWave.access(video.id) != DramaWaveAccess.free) { return null; }
  final NextUp up = (
    episode: (label: episodeLabel(video.season, video.episode), title: video.title, thumbnail: video.thumbnail),
    resolve: () async {
      final next = await resolveNext(starter.current?.addon ?? starter.addon, meta, video,
          (starter.current?.stream ?? starter.first)?.bingeGroup);
      // Its metadata and peers arrive while this episode finishes, instead of after the hand-off.
      if (next is NextStream) unawaited(starter.warm(next.stream));
      return next;
    },
  );
  return Future.value(up);
}

/// Whether this device can play [s]: torrent streams need the native engine ([Device.torrents]).
bool playable(AddonStream s) => device.torrents || s.infoHash == null;

/// The stremio-core rule: the same addon's stream in the same binge group plays on. Without a match the best stream is
/// chosen again; with no stream source at all the user lands on the stream list. Never throws.
Future<AddonNext> resolveNext(Addon? addon, Meta meta, Video video, String? group) async {
  if (addon != null && group != null) {
    try {
      final match = bingeMatch((await addons.streams(addon, meta.type, video.id)).where(playable).toList(), group);
      if (match != null) return NextStream(match, episodePlayback(meta, video), addon);
    } catch (_) {}
  }
  if (addons.autoSources(meta.type, video.id).isNotEmpty) return BestStream(episodePlayback(meta, video));
  return PickStream(meta, video);
}
