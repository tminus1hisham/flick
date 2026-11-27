import 'package:flutter/material.dart';

import '../addons.dart';
import '../companion.dart';
import '../companion_playback.dart' show companionTitle;
import '../history.dart';
import '../kit/focus.dart';
import '../kit/route.dart';
import '../playback.dart';
import '../stall.dart';
import '../state.dart';
import '../theme.dart';
import '../upnext.dart';
import 'buffering.dart';
import 'title.dart';

/// The episode Watch Now opens: the latest history entry for this show, unfinished or next up. Otherwise the first
/// unwatched episode after its latest mark, or null if there's none, because nothing already seen starts by itself.
/// Otherwise the first of the show.
Video? videoToWatch(Meta meta, Iterable<WatchProgress> entries, {Iterable<VideoKey> watched = const []}) {
  final cursor = history.restartCursor(meta.type, meta.id, scope: meta.scope);
  if (cursor != null) {
    final video = meta.videos.where((v) => v.id == cursor.videoId).firstOrNull;
    if (video != null) return video;
  }
  for (final e in entries) {
    if (e.type != meta.type) continue;
    for (final v in meta.videos) {
      if (v.id == e.videoId && videoScope(v.id, meta.scope) == videoScope(e.videoId, e.scope)) return v;
    }
  }
  VideoKey keyOf(Video v) => (meta.type, v.id, videoScope(v.id, meta.scope));
  final episodes = {for (final v in meta.videos) keyOf(v): v};
  final seen = watched.toSet();
  for (final mark in seen) {
    final v = episodes[mark];
    if (v != null) return nextUnwatched(meta.videos, v.id, (next) => seen.contains(keyOf(next)));
  }
  final regular = meta.videos.where((v) => (v.season ?? 0) >= 1);
  final videos = (regular.isEmpty ? meta.videos : regular).toList()..sort((a, b) {
    final s = (a.season ?? 0).compareTo(b.season ?? 0);
    return s != 0 ? s : (a.episode ?? 0).compareTo(b.episode ?? 0);
  });
  return videos.firstOrNull;
}

Future<void> _fadeToPlayer(BuildContext context, AddonStream? stream, Playback playback) =>
    play(context, stream, playback, fade: true);

/// Watch Now: the loading panel while the title resolves, then the player, which chooses the stream.
class WatchNowScreen extends StatefulWidget {
  const WatchNowScreen(this.preview, {this.player = _fadeToPlayer, super.key});
  final MetaPreview preview;
  final Future<void> Function(BuildContext, AddonStream?, Playback) player;

  @override
  State<WatchNowScreen> createState() => _WatchNowScreenState();
}

class _WatchNowScreenState extends State<WatchNowScreen> {
  Object? _error;
  bool _covered = false;
  String? _logo, _poster;

  @override
  void initState() {
    super.initState();
    _poster = widget.preview.poster;
    _run();
  }

  void _openTitle() => Navigator.pushReplacement(context,
    EpisodeRoute<void>(next: true, crossfade: true, builder: (_) => TitleScreen(widget.preview)));

  Future<void> _run() async {
    final p = widget.preview;
    try {
      // The stream lookup needs only the video's id, so it runs beside the title's details, not after them. A show's
      // episode is known this early only when history holds an unfinished one.
      final early = p.type == 'movie' ? p.id : history.entries
          .where((e) => e.type == p.type && e.videoId.startsWith('${p.id}:') &&
              videoScope(e.videoId, e.scope) == videoScope(e.videoId, p.scope))
          .firstOrNull?.videoId;
      if (early != null) addons.warmStreams(p.type, early);
      final meta = await addons.scopedMeta(p.type, p.id, p.scope);
      if (!mounted) return;
      setState(() {
        _logo = meta.logo;
        _poster = meta.poster ?? p.poster;
      });
      final series = p.type != 'movie';
      final video = series ? videoToWatch(meta, history.entries, watched: history.watchedLatestFirst) : null;
      if (meta.scope?.provider == 'bundled:$dramaWaveId' && video != null &&
          addons.dramaWave.access(video.id) != DramaWaveAccess.free) { return _openTitle(); }
      final Playback? playback = !series
          ? (title: meta.name, subtitle: null, logo: meta.logo, poster: meta.poster ?? p.poster, type: meta.type,
              videoId: meta.id, season: null, episode: null, scope: videoScope(meta.id, meta.scope), meta: meta)
          : video == null ? null : episodePlayback(meta, video);
      // The title page explains what's missing: no episodes yet, or no stream source switched on.
      final remote = !device.tv && companion.connected && playback != null && companionTitle({
        'type': playback.type, 'videoId': playback.videoId, 'position': 0,
      });
      if (playback == null || !remote && addons.autoSources(playback.type, playback.videoId).isEmpty) return _openTitle();
      final played = widget.player(context, null, playback);
      // Once the player has faded in, leaving it shows nothing here but the way back.
      await Future<void>.delayed(FlickTokens.artworkFadeDuration * 2);
      if (mounted) setState(() => _covered = true);
      await played;
      if (!mounted) return;
      // play() may have opened the next episode's stream list above this page.
      final route = ModalRoute.of(context)!;
      if (route.isCurrent) {
        Navigator.pop(context);
      } else {
        Navigator.removeRoute(context, route);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _retry() {
    // Its button stays under the finger while it fades out.
    if (_error == null) return;
    setState(() => _error = null);
    _run();
  }

  Widget _action(String label, VoidCallback action, {bool primary = false}) => context.tv
    ? TvActionButton(label, onActivate: action, primary: primary, autofocus: primary)
    : primary
        ? FilledButton(onPressed: action, child: Text(label))
        : TextButton(onPressed: action, child: Text(label));

  Widget _failure(Object error) {
    final tv = context.tv;
    final heading = (tv ? FlickTv.railHeading : FlickText.railHeading).copyWith(color: FlickTokens.textPrimary);
    return Center(child: SingleChildScrollView(padding: const EdgeInsets.all(FlickTokens.pageGutter), child: InitialFocus(
      child: StatusCard(child: Padding(padding: StatusCard.padding, child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(container: true, liveRegion: true, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // On the first line when a long title wraps.
              SizedBox(height: MediaQuery.textScalerOf(context).scale(heading.fontSize! * heading.height!),
                child: const Center(widthFactor: 1, child: ExcludeSemantics(child: SlashMarker()))),
              const SizedBox(width: FlickTokens.grid * 2),
              Expanded(child: Text("Couldn't open ${widget.preview.name}", style: heading)),
            ]),
            const SizedBox(height: FlickTokens.grid * 2),
            Text(switch (error) {
              DramaWaveException() => error.toString(),
              AddonException(kind: AddonError.timeout) => 'Its details took too long to load. Try again.',
              AddonException(kind: AddonError.server) => 'The server had a problem. Try again in a moment.',
              _ => "Its details didn't load. Check your connection and try again.",
            }, style: (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary)),
          ])),
          const SizedBox(height: FlickTokens.grid * 4),
          Wrap(spacing: FlickTokens.railGap, runSpacing: FlickTokens.railGap, children: [
            _action('Retry', _retry, primary: true),
            _action('More Info', _openTitle),
            _action('Back', () => Navigator.pop(context)),
          ]),
        ],
      ))),
    )));
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: FlickTokens.background,
      // Covered, this sits under the opaque player: nothing to fade.
      body: _covered ? const SizedBox.expand() : AnimatedSwitcher(
        duration: still ? Duration.zero : FlickTokens.artworkFadeDuration,
        reverseDuration: still ? Duration.zero : FlickTokens.stateDuration,
        switchInCurve: FlickTokens.curveIn,
        switchOutCurve: FlickTokens.curveOut,
        child: error != null
          ? KeyedSubtree(key: const ValueKey('failed'), child: _failure(error))
          : BufferingPanel(key: const ValueKey('loading'), view: const (phase: BufferPhase.starting, progress: null),
              title: widget.preview.name, logo: _logo, poster: _poster, waiting: true),
      ),
    );
  }
}
