import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../anime.dart';
import '../addons.dart';
import '../history.dart';
import '../kit/focus.dart';
import '../kit/pressable.dart';
import '../kit/progress.dart';
import '../kit/refresh.dart';
import '../miruro_browser.dart';
import '../playback.dart';
import '../resume_source.dart';
import '../player_keys.dart' show playerTime;
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'anime.dart';
import 'title.dart';
import 'player.dart';

/// Saved source identities resolve fresh links when the viewer resumes.
class ContinueWatching extends StatelessWidget {
  const ContinueWatching({this.home = false, this.type, super.key});
  final bool home;

  /// 'movie' or 'series' when Home shows only one of them.
  final String? type;

  static List<WatchProgress> shown(String? type) =>
    [for (final e in history.entries) if (type == null || (type == 'movie') == (e.type == 'movie')) e];

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: history, builder: (context, _) {
    final entries = shown(type);
    if (entries.isEmpty) return const SizedBox.shrink();
    final gutter = context.tv ? (home ? 8.0 : FlickTv.gridPad) : FlickTokens.pageGutter;
    return Padding(
      // On the phone's Home the row's own 12 below makes this the section gap.
      padding: home && !context.tv ? const EdgeInsets.only(bottom: FlickTokens.sectionGap - FlickTokens.railGap)
        : EdgeInsets.symmetric(vertical: home ? FlickTokens.sectionGap / 2 : FlickTokens.railGap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Semantics(header: true, child: Text('Continue Watching', style: context.tv ? (home ? FlickHome.heading : FlickTv.railHeading) : FlickText.railHeading))),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: gutter,
            vertical: FlickTokens.railGap),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final (i, progress) in entries.indexed) Padding(
            key: ValueKey(progress.key), padding: const EdgeInsets.only(right: FlickTokens.railGap),
            child: Builder(builder: (context) {
              void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => WatchSourcesScreen(progress)));
              final kind = progress.subtitle ?? (progress.type == 'movie' ? 'Movie' : 'Series');
              final left = progress.isNext ? 'Next episode' : progress.duration > Duration.zero
                  ? '${playerTime(progress.duration - progress.position)} left' : 'Resume · ${playerTime(progress.position)}';
              final label = [progress.title, kind, left].join(', ');
              final content = Container(
                width: context.tv ? 320 : 260,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: FlickTokens.surface1,
                  borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AspectRatio(aspectRatio: 16 / 9, child: Stack(fit: StackFit.expand, children: [
                    if (progress.artwork ?? progress.poster case final artwork?)
                      NetImage(artwork, fallback: progress.artwork == null ? null : progress.poster) else
                      const ColoredBox(color: FlickTokens.surface2),
                    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                      begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [FlickTokens.surface1.withValues(alpha: 0), FlickTokens.surface1.withValues(alpha: 0.8)]))),
                    Center(child: Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(color: FlickTokens.surface1.withValues(alpha: 0.85), shape: BoxShape.circle),
                      child: const Icon(Icons.play_arrow_rounded))),
                  ])),
                  if (!progress.isNext && progress.duration > Duration.zero)
                    FlickProgress(value: (progress.position.inMilliseconds / progress.duration.inMilliseconds).clamp(0.0, 1.0),
                      color: FlickTokens.accent, slash: true),
                  Padding(padding: const EdgeInsets.all(FlickTokens.railGap),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(progress.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: context.tv ? FlickTv.body.copyWith(fontWeight: FontWeight.w700) : FlickText.cardTitle),
                  const SizedBox(height: FlickTokens.grid),
                  Text(kind, maxLines: 1,
                    overflow: TextOverflow.ellipsis, style: context.tv ? FlickTv.meta : FlickText.metadata),
                  const SizedBox(height: FlickTokens.grid),
                  Text(left, style: context.tv ? FlickTv.meta : FlickText.metadata),
                  ])),
                ]),
              );
              if (context.tv) {
                final card = RevealArea(child: FocusFrame.button(outline: true, compact: false,  // stock:allow card
                  semanticLabel: label, onActivate: open, child: content));
                return home && i == 0 ? InitialFocus(child: card) : card;
              }
              return Semantics(label: label, button: true, onTap: open, excludeSemantics: true,
                child: FocusFrame.button(outline: true, compact: false, onActivate: open, child: content));  // stock:allow card
            }),
          )]),
        ),
      ]),
    );
  });
}

/// Resolves the exact saved episode, never a nearby episode or a saved media URL.
class WatchSourcesScreen extends StatefulWidget {
  const WatchSourcesScreen(this.progress, {this.anime, super.key});
  final WatchProgress progress;
  final Anime? anime;

  @override
  State<WatchSourcesScreen> createState() => _WatchSourcesScreenState();
}

class _WatchSourcesScreenState extends State<WatchSourcesScreen> {
  final _browser = MiruroBrowser();
  Anime? _anime;
  bool _choosing = false, _launching = false;
  int _generation = 0;
  Object? _resumeError;
  late Future<Widget> _screen = _load();

  void _cancel() => unawaited(_browser.cancel().catchError((Object _) {}));

  Future<void> _refresh() async {
    addons.forget();
    _resumeError = null;
    setState(() => _screen = _load());
    await _screen;
  }

  Future<Widget> _load() async {
    final generation = ++_generation;
    final p = history.entry(widget.progress.type, widget.progress.videoId, scope: widget.progress.scope) ?? widget.progress;
    if (!_choosing && p.source?.kind == 'download') {
      _scheduleResume(p, generation: generation);
      return const SizedBox.shrink();
    }
    final parts = p.videoId.split(':');
    if (p.scope == null && parts.first == 'anilist') {
      final anime = _anime ??= widget.anime ?? Anime(browser: _browser.request);
      final id = int.parse(parts[1]), number = int.parse(parts[2]);
      final episode = (await anime.episodes(id)).where((e) => e.number == number).firstOrNull;
      if (episode == null) throw const AnimeException(AnimeError.unavailable);
      if (!_choosing && p.source != null) _scheduleResume(p, generation: generation, episode: episode);
      return AnimeSourcesScreen(card: (id: id, title: p.title, poster: p.poster),
        episode: episode, anime: anime, cancel: _cancel);
    }
    final id = p.scope?.titleId ?? (parts.first == 'kitsu' ? parts.take(2).join(':') : parts.first);
    if (p.type == 'movie') {
      if (!_choosing && p.source != null) {
        final meta = await addons.scopedMeta(p.type, id, p.scope);
        _scheduleResume(p, generation: generation, meta: meta);
      }
      return TitleScreen((id: id, type: p.type, name: p.title, poster: p.poster, scope: p.scope, releaseInfo: null));
    }
    final meta = await addons.scopedMeta(p.type, id, p.scope);
    final video = meta.videos.where((v) => v.id == p.videoId).firstOrNull;
    if (video == null) throw StateError('This episode is no longer listed by your sources.');
    if (!_choosing && p.source != null) _scheduleResume(p, generation: generation, meta: meta, video: video);
    return StreamsScreen(meta, video);
  }

  void _chooseServer() {
    if (!mounted) return;
    setState(() {
      _choosing = true;
      _resumeError = null;
      _screen = _load();
      _screen.ignore();
    });
  }

  void _scheduleResume(WatchProgress p, {required int generation, Meta? meta, Video? video, AnimeEpisode? episode}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation && !_launching && !_choosing) {
        _resume(p, meta: meta, video: video, episode: episode);
      }
    });
  }

  Future<void> _resume(WatchProgress p, {Meta? meta, Video? video, AnimeEpisode? episode}) async {
    _launching = true;
    final source = p.source!;
    final playback = video != null && meta != null ? episodePlayback(meta, video) : (
      title: p.title, subtitle: p.subtitle, logo: meta?.logo, poster: p.poster,
      type: p.type, videoId: p.videoId, scope: p.scope, season: null, episode: episode?.number, meta: meta);
    try {
      if (source.kind == 'download') {
        final native = downloads.items.where((d) => d.taskId == source.identity).firstOrNull;
        final path = native?.path ?? await downloads.localPath(source.identity);
        if (path == null || !File(path).existsSync()) throw StateError('The saved download is no longer available.');
        final caption = await downloads.subtitles.get(source.identity);
        final record = downloads.recordFor(source.identity);
        final stream = downloads.torrentRecords.where((r) => r.taskId == source.identity).firstOrNull?.stream ??
          (record == null ? null : downloads.streamOf(record));
        final savedPlayback = native?.playback ?? stream?.playback;
        if (savedPlayback == null || savedPlayback.type != p.type || savedPlayback.videoId != p.videoId ||
            videoScope(savedPlayback.videoId, savedPlayback.scope) != videoScope(p.videoId, p.scope)) {
          throw StateError('The saved download does not match this video.');
        }
        if (!mounted) return;
        final result = await Navigator.push<Object?>(context, MaterialPageRoute(builder: (_) => PlayerScreen(
          title: p.title, source: path, playback: savedPlayback, start: p.position, exactResume: true,
          downloadId: source.identity, offlineSubtitle: caption, subtitles: native?.subtitles ?? stream?.subtitles ?? const [])));
        if (!mounted) return;
        if (result is ChooseResumeServer) { _chooseServer(); return; }
        await continueMovieQueue(context, result);
      } else {
        Future<AddonStream> freshMiruro() async {
          final result = await _anime!.resolve(episode!);
          final matches = [for (final variant in result.variants) for (final link in variant.streams)
            if (miruroResumeSource(variant, link) == source) animeStream(variant, link)];
          if (matches.length != 1) throw const AnimeException(AnimeError.unavailable);
          return matches.single;
        }
        if (source.kind == 'miruro' && episode == null) throw StateError('The saved anime episode is unavailable.');
        await play(context, null, playback, start: p.position, resume: source,
          source: source.kind == 'miruro' ? source : null,
          resolveResume: source.kind == 'miruro' ? freshMiruro : null, onChooseServer: _chooseServer);
      }
      if (mounted && !_choosing) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _resumeError = error);
    } finally {
      _launching = false;
    }
  }

  @override
  void dispose() {
    if (_anime != null) {
      _cancel();
      if (widget.anime == null) _anime!.close();
    }
    super.dispose();
  }

  Widget _action(String label, VoidCallback action, {FlickButtonKind kind = FlickButtonKind.secondary}) =>
    FlickButton(label, onPressed: action, kind: kind);

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(future: _screen, builder: (context, snapshot) {
    final exact = !_choosing && (history.entry(widget.progress.type, widget.progress.videoId,
      scope: widget.progress.scope) ?? widget.progress).source != null;
    if (snapshot.hasData && !exact) return snapshot.data!;
    return Scaffold(body: SafeArea(child: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: FlickRefresh(onRefresh: _refresh, child: ListView(padding: EdgeInsets.all(context.tv ? FlickTv.insetH : FlickTokens.pageGutter), children: [
        Align(alignment: Alignment.centerLeft, child: _action('Back', () => Navigator.pop(context), kind: FlickButtonKind.quiet)),
        Text(widget.progress.title, style: context.tv ? FlickTv.page : FlickText.pageTitle),
        const SizedBox(height: FlickTokens.railGap),
        if (snapshot.hasError || _resumeError != null) ...[
          Text(exact ? 'The saved server is unavailable. Retry or choose another server. Your progress is kept.' :
            'Could not find this video. Check your connection and enabled sources, then retry.',
            style: context.tv ? FlickTv.body : FlickText.body),
          Align(alignment: Alignment.centerLeft, child: _action('Retry', () => setState(() {
            _resumeError = null;
            addons.forget();
            _screen = _load();
            // An immediate failure can arrive before FutureBuilder subscribes on the next frame.
            _screen.ignore();
          }))),
          if (exact) Align(alignment: Alignment.centerLeft, child: _action('Choose another server', _chooseServer)),
        ] else ...[
          Text('Finding sources…', style: context.tv ? FlickTv.body : FlickText.body),
          const SizedBox(height: FlickTokens.railGap),
          const Skeleton(height: 72),
        ],
      ])),
    )));
  });
}
