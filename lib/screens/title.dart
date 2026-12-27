
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:background_downloader/background_downloader.dart' show TaskRecord, TaskStatus;

import '../kit/hover_icon.dart';
import '../addons.dart';
import '../history.dart';
import '../downloads.dart' show DownloadState, Downloads;
import '../kit/download_button.dart';
import '../kit/sheet.dart';
import '../kit/task_panel.dart';
import '../kit/toggle.dart';
import '../kit/focus.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/progress.dart';
import '../kit/choice.dart';
import '../kit/refresh.dart';
import '../kit/route.dart';
import '../kit/queue_controls.dart';
import '../playback.dart';
import '../season_download.dart';
import '../queue.dart';
import '../player_keys.dart' show playerTime;
import '../state.dart';
import '../theme.dart';
import '../trailers.dart' show trailerLink;
import '../upnext.dart';
import '../widgets.dart';
import 'season_action.dart';
import 'torrent.dart';
import 'quick_look.dart' show openTitleDetails, sagaSection;
import 'watch_now.dart' show WatchNowScreen, videoToWatch;
import 'watched.dart';
import 'replay.dart';
import 'companion.dart';

/// Row text for a stream. Tests swap it, since describe() belongs to the addons contract.
@visibleForTesting
StreamInfo Function(AddonStream) describeStream = describe;

const _seasonKey = ValueKey('season-action');

/// Seam: tests answer with a fake lookup.
@visibleForTesting
SeasonDownload Function(Meta, List<Video>) seasonDownloadFor = SeasonDownload.new;

/// Seam: "Open Downloads". Back to the shell, on its Downloads tab.
@visibleForTesting
Future<void> Function(BuildContext) openDownloads = (context) async {
  Navigator.popUntil(context, (route) => route.isFirst);
  shellTab.value = downloadsTab;
};

bool _episodeDone(Downloads d, Playback p) {
  bool same(Playback q) => q.videoId == p.videoId && q.scope == p.scope;
  bool stream(TaskRecord r) {
    try {
      final q = d.streamOf(r)?.playback;
      return q != null && same(q) && r.status == TaskStatus.complete;
    } catch (_) {
      return false;
    }
  }
  return d.items.any((x) => x.state == DownloadState.done && same(x.playback)) ||
      d.records.any(stream) ||
      d.torrentRecords.any((r) => r.status == TaskStatus.complete && same(r.stream.playback));
}

/// "Download a season": the Title page's one row for the selected season. Owns the run, so it outlives a season
/// change and ends with the page. Spec: design/season-download.md.
class _SeasonHost extends StatefulWidget {
  const _SeasonHost({required this.meta, required this.episodes});
  final Meta meta;
  final List<Video> episodes;

  @override
  State<_SeasonHost> createState() => _SeasonHostState();
}

class _SeasonHostState extends State<_SeasonHost> {
  late final Downloads _watched = downloads;
  SeasonDownload? _run;
  bool _stoppedByUser = false;

  @override
  void initState() {
    super.initState();
    _watched.addListener(_changed);
  }

  @override
  void dispose() {
    _watched.removeListener(_changed);
    _run?.removeListener(_changed);
    _run?.stop(); // closing the page ends the search; what is queued keeps downloading
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  int get _season => widget.episodes.first.season ?? 0;

  List<Video> _eligible() => [
        for (final v in widget.episodes)
          if (!episodeHeld(downloads, episodePlayback(widget.meta, v).videoId, episodePlayback(widget.meta, v).scope)) v,
      ];

  Future<void> _sheet() async {
    final eligible = _eligible().length;
    final q = await showSeasonSheet(context,
        season: _season, episodes: widget.episodes.length, eligible: eligible, quality: settings.downloadQuality, save: settings.saveDownloadQuality);
    if (q == null || !mounted || _run?.running == true) return;
    if (_eligible().isEmpty) return;
    _run?.removeListener(_changed);
    _run = seasonDownloadFor(widget.meta, widget.episodes)..addListener(_changed);
    _go();
  }

  void _go() {
    _stoppedByUser = false;
    unawaited(_run!.run());
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final eps = widget.episodes;
    if (eps.isEmpty || addons.autoSources(widget.meta.type, eps.first.id).isEmpty) return const SizedBox.shrink();
    final run = _run;
    final mine = run != null && run.season == eps.first.season;
    final eligible = _eligible().length;
    var phase = SeasonPhase.idle;
    var queued = 0, found = 0, total = 0, failed = 0;
    int? busySeason;
    VoidCallback? act = _sheet;
    if (run != null && run.running) {
      if (mine) {
        phase = run.waiting ? SeasonPhase.waiting : SeasonPhase.searching;
        found = run.done;
        total = run.total;
        queued = run.queued;
        act = () {
          _stoppedByUser = true;
          run.stop();
        };
      } else {
        phase = SeasonPhase.busy;
        busySeason = run.season ?? 0;
        act = null;
      }
    } else if (mine && (run.queued > 0 || run.missing.isNotEmpty || run.storageFull || _stoppedByUser)) {
      queued = run.queued;
      failed = run.missing.length;
      if (run.storageFull) {
        phase = SeasonPhase.storageFull;
        act = () => openDownloads(context);
      } else if (_stoppedByUser && eligible > 0) {
        phase = SeasonPhase.stopped;
        act = () {
          _go();
        };
      } else if (run.missing.isNotEmpty) {
        phase = SeasonPhase.partial;
        act = () {
          _go();
        };
      } else {
        phase = SeasonPhase.done;
        act = () => openDownloads(context);
      }
    } else if (eligible == 0) {
      final allDone = eps.every((v) => _episodeDone(downloads, episodePlayback(widget.meta, v)));
      phase = allDone ? SeasonPhase.downloaded : SeasonPhase.downloading;
      act = allDone ? null : () => openDownloads(context);
    }
    final view = (phase: phase, season: _season, eligible: eligible, found: found, total: total, queued: queued,
        failed: failed, busySeason: busySeason);
    final row = SeasonAction(view, onAction: act);
    return context.tv
        ? Padding(padding: const EdgeInsets.all(FlickTv.gridPad), child: RevealArea(child: row))
        : Padding(padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter, vertical: FlickTokens.grid * 2), child: row);
  }
}

const _muted = TextStyle(color: FlickTokens.textSecondary);
const _titleBarHeight = 56.0;
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _day(DateTime d) => '${d.day} ${_months[d.month - 1]}';
void _openSources(BuildContext context) => Navigator.pushNamed(context, '/sources');

/// D2 Title: a movie's streams inline, or a series' seasons and episodes (an episode opens [StreamsScreen]).
class TitleScreen extends StatefulWidget {
  const TitleScreen(this.preview, {this.art = false, super.key});

  /// Opened from the title's own featured artwork, which then travels to the backdrop.
  final bool art;

  /// What Discover already knows, shown while the full meta loads; its poster is the Hero (tag = id).
  final MetaPreview preview;

  @override
  State<TitleScreen> createState() => _TitleScreenState();
}

/// A movie's streams are asked for while its meta loads: the stream list's own requests then join these
/// (addons reuses a recent or in-flight answer), instead of starting after the meta round trip. An episode's
/// id comes from the meta, and Moviepire is never asked unprompted.
void warmStreams(MetaPreview p) {
  if (p.type == 'series') return;
  for (final a in addons.autoSources(p.type, p.id)) {
    unawaited(addons.streams(a, p.type, p.id).then<void>((_) {}, onError: (Object _) {}));
  }
}

class _TitleScreenState extends State<TitleScreen> {
  late Future<Meta> _meta = _load();
  final _streams = GlobalKey<_StreamListState>();
  final _scroll = ScrollController();
  final _nothing = ValueNotifier(false);
  int? _season;

  @override
  void initState() {
    super.initState();
    warmStreams(widget.preview);
  }

  @override
  void dispose() {
    _nothing.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _series => widget.preview.type == 'series';
  Future<Meta> _load() => addons.scopedMeta(widget.preview.type, widget.preview.id, widget.preview.scope);
  void _retry() => setState(() { _meta = _load(); });

  Future<void> _refresh() async {
    addons.forget();
    _retry();
    await Future.wait<Object?>([_meta, if (_streams.currentState case final streams?) streams.refresh()]);
  }

  @override
  Widget build(BuildContext context) {
    if (context.tv) { return _TvTitleScreen(widget.preview, art: widget.art); }
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Stack(children: [
        FlickRefresh(onRefresh: _refresh, child: FutureBuilder<Meta>(
          future: _meta,
          builder: (context, s) => CustomScrollView(controller: _scroll, slivers: [
            SliverToBoxAdapter(child: _hero(s.data, loading: !s.hasData && !s.hasError)),
            ..._body(s),
            ?_saga(context, widget.preview),
            SliverPadding(padding: EdgeInsets.only(bottom: 28 + MediaQuery.paddingOf(context).bottom)),
          ]),
        )),
        // Nothing behind the status bar and these buttons at rest, where the artwork belongs. Content scrolls under a solid bar.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: top + _titleBarHeight,
          child: ListenableBuilder(listenable: _scroll, builder: (context, _) {
            final shown = _scroll.hasClients ? (_scroll.offset / _titleBarHeight).clamp(0.0, 1.0) : 0.0;
            return IgnorePointer(
              ignoring: shown == 0,
              child: Opacity(
                key: const ValueKey('title-bar'),
                opacity: shown,
                child: const DecoratedBox(decoration: BoxDecoration(
                  color: FlickTokens.background,
                  border: Border(bottom: BorderSide(color: FlickTokens.outline)),
                )),
              ),
            );
          }),
        ),
        // Pinned so the way back stays reachable once the artwork scrolls away.
        Positioned(
          top: top + 4,
          left: 8,
          right: 8,
          child: _OnArtwork(scroll: _scroll, child: Row(children: [
            const _Disc(HoverIcon(child: BackButton())),
            const Spacer(),
            ListenableBuilder(listenable: history, builder: (context, _) => FutureBuilder<Meta>(future: _meta, builder: (context, snapshot) {
              final m = snapshot.data;
              final v = m == null || !_series ? null : videoToWatch(m, history.entries, watched: history.watchedLatestFirst);
              final Playback? p = m == null ? null : _series ? v == null ? null : episodePlayback(m, v) : titlePlayback(m);
              if (p == null) {
                final reason = m == null ? 'Loading title details' : 'No episode available to cast';
                return _Disc(FlickButton.icon(Icons.cast, label: reason, tooltip: reason, onPressed: null));
              }
              return _Disc(CompanionButton(playback: p, position: () => history.position(p.type, p.videoId, scope: p.scope)));
            })),
            _Disc(FlickButton.icon(Icons.extension_outlined, label: 'Sources', tooltip: 'Sources',
              onPressed: () => _openSources(context))),
          ])),
        ),
      ]),
    );
  }

  Widget _hero(Meta? m, {required bool loading}) {
    final p = widget.preview;
    final backdrop = m?.background ?? m?.poster ?? p.poster;
    final poster = p.poster ?? m?.poster;
    final meta = FlickText.metadata.merge(_muted);
    final top = MediaQuery.paddingOf(context).top + 68;
    return Stack(fit: StackFit.passthrough, children: [
      // Behind the name only: stretched under the synopsis too, a wide picture would be cropped to a sliver.
      Positioned(top: 0, left: 0, right: 0, height: top + 136, child: Stack(fit: StackFit.expand, children: [
        if (backdrop != null) widget.art ? TitleArt(p, child: NetImage(backdrop, icon: false)) : NetImage(backdrop, icon: false),
        DecoratedBox(decoration: BoxDecoration(gradient: context.flick.scrimTop)),
        DecoratedBox(decoration: BoxDecoration(gradient: context.flick.scrimBottom)),
      ])),
      Padding(
        padding: EdgeInsets.fromLTRB(20, top, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Hero(
              tag: previewKey(p),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                child: SizedBox(
                  width: 80,
                  height: 120,
                  child: poster == null ? const Skeleton(radius: 0) : NetImage(poster),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Already the largest text here: it grows less, and takes a third line, before it is cut.
                MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: Text(m?.name ?? p.name,
                  maxLines: 3, overflow: TextOverflow.ellipsis, style: FlickText.detailTitle)),
                const SizedBox(height: 4),
                if (loading && _factsOf(p, m).isEmpty) const Skeleton(width: 120, height: 14, radius: FlickTokens.grid)
                else Text(_factsOf(p, m).join(' · '), style: meta),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          if (m != null) _PlayButton(m, poster: p.poster, nothing: _nothing)
          else if (loading) const Padding(padding: EdgeInsets.only(bottom: FlickTokens.railGap),
            child: Skeleton(height: FlickTokens.minTouchTarget, radius: FlickTokens.buttonRadius)),
          // Outside the loading branch: the preview is enough to save while the meta loads.
          _TitleActions(p, m),
          if (loading) ...[
            const SizedBox(height: 12),
            const Skeleton(height: 14, radius: 4),
            const SizedBox(height: 6),
            const Skeleton(width: 200, height: 14, radius: 4),
          ] else if (m != null) ...[
            if ((m.description ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              _Synopsis(m.description!),
            ],
            if (_creditLines(m) case final lines when lines.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final line in lines) _Credit(line),
            ],
            if (m.genres.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(m.genres.join(' · '), style: meta),
            ],
          ],
        ]),
      ),
    ]);
  }

  /// A framed notice keeps the page's gutters.
  Widget _notice(Widget child) => SliverToBoxAdapter(child: Padding(
    padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 16, FlickTokens.pageGutter, 0), child: child));

  List<Widget> _body(AsyncSnapshot<Meta> s) {
    if (s.hasError) {
      return [
        _notice(FlickNotice(
            glyph: LedgerGlyph.source,
            sentence: s.error is AddonException || s.error is DramaWaveException ? friendlyNotice(s.error!).sentence : "Couldn't load this title.",
            cause: s.error is AddonException || s.error is DramaWaveException ? friendlyNotice(s.error!).cause : null,
            actions: [FlickButton('Retry', kind: FlickButtonKind.primary, onPressed: _retry)],
        )),
      ];
    }
    final m = s.data;
    if (m == null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Column(children: [
              for (var i = 0; i < 3; i++) _series ? const _EpisodeSkeleton() : const _RowSkeleton(),
            ]),
          ),
        ),
      ];
    }
    if (!_series) {
      return [
        const SliverToBoxAdapter(child: _Heading('All sources', style: FlickText.railHeading)),
        _StreamList(titlePlayback(m, poster: widget.preview.poster),
            poster: m.poster ?? widget.preview.poster, nothing: _nothing, key: _streams),
      ];
    }
    if (m.videos.isEmpty) {
      return [
        _notice(FlickNotice(glyph: LedgerGlyph.empty, sentence: 'No episodes listed yet', live: false,
          actions: [FlickButton('Refresh', kind: FlickButtonKind.primary, onPressed: _retry)])),
      ];
    }
    final seasons = {for (final v in m.videos) v.season ?? 0}.toList()..sort();
    // Specials (season 0) go last, as in Stremio.
    if (seasons.length > 1 && seasons.first == 0) { seasons.add(seasons.removeAt(0)); }
    // Once: the viewer's own choice then stays, even if watching changes where they are.
    _season ??= videoToWatch(m, history.entries, watched: history.watchedLatestFirst)?.season;
    final season = seasons.contains(_season) ? _season! : seasons.first;
    final eps = [for (final v in m.videos) if ((v.season ?? 0) == season) v]
      ..sort((a, b) => (a.episode ?? 0).compareTo(b.episode ?? 0));
    return [
      SliverToBoxAdapter(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Settings has no room left at 360x640, so the spoiler switch sits beside the episodes it hides.
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Expanded(child: _Heading('Episodes', style: FlickText.railHeading)),
            Padding(padding: const EdgeInsets.only(right: FlickTokens.pageGutter - 8),
              child: FlickButton.icon(
                settings.hideSpoilers ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                label: 'Hide spoilers',
                tooltip: 'Hide spoilers',
                toggled: settings.hideSpoilers,
                onPressed: () async {
                  try {
                    await settings.saveHideSpoilers(!settings.hideSpoilers);
                  } on StateError {
                    // Unsaved: the button keeps showing the stored value.
                  }
                  if (mounted) setState(() {});
                },
              )),
          ]),
          _Chips([for (final n in seasons) (n, n == 0 ? 'Specials' : 'S$n')], season,
              (n) => setState(() => _season = n)),
        ]),
      ),
      SliverToBoxAdapter(key: _seasonKey, child: _SeasonHost(meta: m, episodes: eps)),
      ListenableBuilder(listenable: history, builder: (context, _) {
        final next = _nextEpisode(m);
        return SliverList.list(children: [for (final v in eps) _EpisodeRow(m, v, next: v.id == next, key: ValueKey(v.id))]);
      }),
    ];
  }
}


/// TV keeps the title's identity fixed while episodes and streams share the right pane.
class _TvTitleScreen extends StatefulWidget {
  const _TvTitleScreen(this.preview, {this.meta, this.video, this.art = false});
  final bool art;
  final MetaPreview preview;
  final Meta? meta;
  final Video? video;

  @override
  State<_TvTitleScreen> createState() => _TvTitleScreenState();
}

class _TvTitleScreenState extends State<_TvTitleScreen> {
  /// Back and Sources stand in the gutter, clear of the artwork: Windows has a narrower one than TV.
  static double get _besideArt => FlickTv.railColumn + FlickTv.contentGap - 72;
  late Future<Meta> _meta = widget.meta == null
      ? addons.scopedMeta(widget.preview.type, widget.preview.id, widget.preview.scope) : Future.value(widget.meta!);
  late Video? _video = widget.video;
  int? _season;
  final _episodes = GlobalKey<_TvPaneFocusState>(), _sourcePane = GlobalKey<_TvPaneFocusState>();

  /// Every source answered the film or episode in the right pane, with nothing to play.
  final _nothing = ValueNotifier(false);

  @override
  void dispose() {
    _nothing.dispose();
    super.dispose();
  }

  void _retry() => setState(() { _meta = addons.scopedMeta(widget.preview.type, widget.preview.id, widget.preview.scope); });

  void _backToEpisodes() {
    _nothing.value = false;
    setState(() => _video = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => _episodes.currentState?.enter());
  }

  Widget _facts(Meta? meta, BoxConstraints box, {required bool loading}) {
    final p = widget.preview;
    final large = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // The artwork itself is behind all of this, from the screen's corner. Larger text, or a TV's height, takes its
      // room from the artwork before the synopsis.
      SizedBox(height: large || box.maxHeight < 520 ? 100 : (box.maxHeight * 0.3).clamp(100, FlickTv.artPane * 9 / 16)),
      Text(meta?.name ?? p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: FlickTv.title),
      const SizedBox(height: 8),
      if (loading && _factsOf(p, meta).isEmpty) const Skeleton(width: 120, height: 16, radius: FlickTokens.grid)
      else Text(_factsOf(p, meta).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
        style: FlickTv.meta.merge(_muted)),
      const SizedBox(height: 12),
      if (meta != null) _PlayButton(meta, video: _video, poster: p.poster, nothing: _nothing,
        onGone: () => _sourcePane.currentState?.enter())
      else if (loading) Padding(padding: const EdgeInsets.only(bottom: FlickTokens.railGap),
        child: Skeleton(height: device.desktop ? 48 : 64, radius: FlickTokens.buttonRadius)),
      _TitleActions(p, meta),
      const SizedBox(height: 12),
      Expanded(child: loading ? const Align(alignment: Alignment.topLeft, child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min, children: [
          Skeleton(height: 16, radius: FlickTokens.grid), SizedBox(height: 8), Skeleton(width: 180, height: 16, radius: FlickTokens.grid)]))
        : _story(meta)),
    ]);
  }

  /// The title's picture from the screen's corner, gone before the list beside it and under the words below it.
  Widget _backdrop(Meta? meta) {
    final p = widget.preview, art = meta?.background ?? meta?.poster ?? p.poster;
    if (art == null) return const SizedBox.shrink();
    final width = FlickTv.railColumn + FlickTv.contentGap + FlickTv.artPane + FlickTv.paneGap, picture = NetImage(art, icon: false);
    final clear = FlickTokens.background.withValues(alpha: 0);
    // Whole pixels, and shades that reach past the picture, so no line of it shows along the edges.
    return Positioned(left: 0, top: 0, width: width, height: (width * 9 / 16).ceilToDouble(), child: ExcludeSemantics(child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
      widget.art ? TitleArt(p, child: picture) : picture,
      Positioned.fill(bottom: -1, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [clear, FlickTokens.failureScrim, FlickTokens.background], stops: const [.2, .58, .99])))),
      Positioned.fill(right: -1, bottom: -1, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [clear, FlickTokens.background], stops: const [.6, .99])))),
    ])));
  }

  /// The synopsis and credits in the height left over. The synopsis keeps two lines before any credit shows.
  Widget _story(Meta? meta) => LayoutBuilder(builder: (context, space) {
    if (meta == null) return const SizedBox.shrink();
    double line(TextStyle style) => MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    final body = line(FlickTv.body), small = line(FlickTv.meta);
    final description = meta.description ?? '';
    final wanted = description.isEmpty ? 0 : 2;
    final credits = _creditLines(meta).take(((space.maxHeight - wanted * body - 8) / small).floor().clamp(0, 2)).toList();
    final left = space.maxHeight - (credits.isEmpty ? 0 : credits.length * small + 8);
    final lines = (left / body).floor();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (description.isNotEmpty && lines > 0) _TvSynopsis(meta.name, description, lines),
      if (credits.isNotEmpty) const SizedBox(height: 8),
      for (final credit in credits) _Credit(credit, maxLines: 1),
    ]);
  });

  Widget _pane(List<Widget> slivers, {Key? key, bool autofocus = true}) => _TvPaneFocus(
    key: key,
    autofocus: autofocus,
    child: CustomScrollView(
      cacheExtent: MediaQuery.sizeOf(context).height,
      slivers: [...slivers, ?_saga(context, widget.preview), const SliverToBoxAdapter(child: SizedBox(height: FlickTv.insetV))],
    ),
  );

  Widget _streams(Meta meta, Video? video) => _pane([
    SliverToBoxAdapter(child: Padding(
      // One left edge for everything in this pane: headings, filters, rows and notices.
      padding: const EdgeInsets.fromLTRB(FlickTv.gridPad, 0, FlickTv.gridPad, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (video != null) ...[
          Align(alignment: Alignment.centerLeft,
            child: FlickButton('Back to episodes', kind: FlickButtonKind.quiet, onPressed: _backToEpisodes)),
          const SizedBox(height: 12),
        ],
        Text(video == null ? 'All sources' : 'Streams', style: FlickTv.railHeading),
        if (video != null) Text('${episodeLabel(video.season, video.episode)} · ${video.title}',
          style: FlickTv.meta.merge(_muted)),
      ]),
    )),
    _StreamList(video == null
        ? titlePlayback(meta, poster: widget.preview.poster)
        : episodePlayback(meta, video), poster: meta.poster ?? widget.preview.poster, nothing: _nothing, key: ValueKey(video?.id ?? meta.id)),
  ], key: _sourcePane, autofocus: video != null || mainPlay(meta) == null);

  Widget _right(AsyncSnapshot<Meta> snapshot) {
    if (snapshot.hasError) { return _pane([
      SliverToBoxAdapter(child: InitialFocus(child: FlickNotice(
        glyph: LedgerGlyph.source,
        sentence: snapshot.error is AddonException || snapshot.error is DramaWaveException ? friendlyNotice(snapshot.error!).sentence : "Couldn't load this title.",
        cause: snapshot.error is AddonException || snapshot.error is DramaWaveException ? friendlyNotice(snapshot.error!).cause : null,
        actions: [FlickButton('Retry', kind: FlickButtonKind.primary, onPressed: _retry)],
      ))),
    ]); }
    final meta = snapshot.data;
    if (meta == null) { return _pane([
      const SliverToBoxAdapter(child: InitialFocus(child: FocusFrame(
        semanticLabel: 'Loading title', child: _EpisodeSkeleton(),
      ))),
      const SliverToBoxAdapter(child: _EpisodeSkeleton()),
      const SliverToBoxAdapter(child: _EpisodeSkeleton()),
    ]); }
    if (meta.type != 'series') { return _streams(meta, null); }
    final seasons = {for (final v in meta.videos) v.season ?? 0}.toList()..sort();
    if (seasons.length > 1 && seasons.first == 0) { seasons.add(seasons.removeAt(0)); }
    _season ??= videoToWatch(meta, history.entries, watched: history.watchedLatestFirst)?.season;
    final season = seasons.contains(_season) ? _season : seasons.firstOrNull;
    final episodes = [for (final v in meta.videos) if ((v.season ?? 0) == season) v]
      ..sort((a, b) => (a.episode ?? 0).compareTo(b.episode ?? 0));
    return IndexedStack(index: _video == null ? 0 : 1, children: [
      _pane([
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(left: FlickTv.gridPad, bottom: 6),
          child: Text('Episodes', style: FlickTv.railHeading))),
        if (seasons.isNotEmpty) SliverToBoxAdapter(child: InitialFocus(child: RevealArea(
          child: _Chips([for (final n in seasons) (n, n == 0 ? 'Specials' : 'S$n')], season,
            (n) => setState(() => _season = n)),
        ))),
        SliverToBoxAdapter(key: _seasonKey, child: _SeasonHost(meta: meta, episodes: episodes)),
        if (episodes.isEmpty) SliverToBoxAdapter(child: InitialFocus(child: FlickNotice(
          glyph: LedgerGlyph.empty, sentence: 'No episodes listed yet', live: false,
          actions: [FlickButton('Refresh', kind: FlickButtonKind.primary, onPressed: _retry)],
        ))),
        ListenableBuilder(listenable: history, builder: (context, _) {
          final next = _nextEpisode(meta);
          return _capped(SliverList.list(children: [for (final video in episodes)
            // The picture stands on the pane's edge; the focus outline hangs outside it.
            Padding(key: ValueKey(video.id), padding: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad - _episodeInset, vertical: 4),
              child: RevealArea(child: _EpisodeRow(meta, video, next: video.id == next,
                onSelect: () => setState(() { _nothing.value = false; _video = video; })))),
          ]));
        }),
      ], key: _episodes, autofocus: _video != null || mainPlay(meta) == null),
      if (_video != null) _streams(meta, _video),
    ]);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _video == null,
    onPopInvokedWithResult: (didPop, _) { if (!didPop && _video != null) _backToEpisodes(); },
    child: Scaffold(body: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: Stack(children: [
        FutureBuilder<Meta>(future: _meta, builder: (context, snapshot) => _backdrop(snapshot.data)),
        Padding(
          padding: EdgeInsets.fromLTRB(FlickTv.railColumn + FlickTv.contentGap, FlickTv.insetV,
            FlickTv.insetH, FlickTv.insetV),
          child: FutureBuilder<Meta>(future: _meta, builder: (context, snapshot) => LayoutBuilder(
            builder: (context, box) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: FlickTv.artPane, child: _facts(snapshot.data, box, loading: !snapshot.hasData && !snapshot.hasError)),
              const SizedBox(width: FlickTv.paneGap),
              Expanded(child: _right(snapshot)),
            ]),
          )),
        ),
        Positioned(left: _besideArt, top: FlickTv.insetV,
          child: _TvTitleAction(Icons.arrow_back, 'Back',
            () => _video != null ? _backToEpisodes() : Navigator.maybePop(context), disc: true)),
        Positioned(left: _besideArt, bottom: FlickTv.insetV,
          child: _TvTitleAction(Icons.extension_outlined, 'Sources', () => _openSources(context))),
      ]),
    )),
  );
}

/// A wide window's rows stop where the action at their end still belongs to the title at their start.
Widget _capped(Widget sliver) => device.desktop ? SliverConstrainedCrossAxis(maxExtent: 720, sliver: sliver) : sliver;

/// Room inside an episode row before its picture.
const _episodeInset = 4.0;

/// The featured title's artwork on its way between Home's carousel and the Title page's backdrop. Both pages keep
/// theirs: the travelling copy comes up over one and dissolves into the other, so neither page's words blink out.
class TitleArt extends StatelessWidget {
  const TitleArt(this.title, {required this.child, super.key});
  final MetaPreview title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Hero(
    tag: ('backdrop', previewKey(title)),
    createRectTween: (a, b) => RectTween(begin: a, end: b),
    placeholderBuilder: (_, _, child) => child,
    // Home's picture both ways: the title page may still be waiting to learn which one is its own.
    flightShuttleBuilder: (context, animation, direction, from, to) => FadeTransition(
      opacity: animation.drive(TweenSequence([
        TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 25),
        TweenSequenceItem(tween: ConstantTween(1.0), weight: 40),
        TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 35),
      ])),
      child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
        ((direction == HeroFlightDirection.push ? from : to).widget as Hero).child,
        Positioned.fill(bottom: -1, child: DecoratedBox(decoration: BoxDecoration(gradient: context.flick.scrimBottom))),
      ])),
    child: child,
  );
}

/// How far the phone's artwork has scrolled away from under the buttons on it.
class _OnArtwork extends InheritedNotifier<ScrollController> {
  const _OnArtwork({required ScrollController scroll, required super.child}) : super(notifier: scroll);
  static double of(BuildContext context) {
    final scroll = context.dependOnInheritedWidgetOfExactType<_OnArtwork>()?.notifier;
    return scroll == null || !scroll.hasClients ? 1 : 1 - (scroll.offset / _titleBarHeight).clamp(0.0, 1.0);
  }
}

/// Darkens the artwork behind a button that stands on it, whatever the picture's colours are.
class _Disc extends StatelessWidget {
  const _Disc(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, children: [
    IgnorePointer(child: Opacity(opacity: _OnArtwork.of(context), child: Container(width: 40, height: 40,
      decoration: BoxDecoration(color: FlickTokens.failureScrim, shape: BoxShape.circle)))),
    child,
  ]);
}

class _TvTitleAction extends StatelessWidget {
  const _TvTitleAction(this.icon, this.label, this.onActivate, {this.selected, this.disc = false});

  /// Stands on the artwork.
  final bool disc;
  final IconData icon;
  final String label;
  final VoidCallback? onActivate;
  final bool? selected;

  @override
  Widget build(BuildContext context) => FlickTooltip(message: label, child: MergeSemantics(child: Semantics(toggled: selected, child: FocusFrame.button(iconOnly: true,  // stock:allow toggle
    semanticLabel: label, onActivate: onActivate,
    child: SizedBox.square(dimension: FlickTokens.minTouchTarget, child: disc ? Center(child: _Disc(Icon(icon, size: 20))) : Icon(icon, size: 20)),
  ))));
}

/// A loading slot hands focus to its replacement only while this pane still owns focus.
class _TvPaneFocus extends StatefulWidget {
  const _TvPaneFocus({required this.child, this.autofocus = true, super.key});
  final Widget child;
  final bool autofocus;
  @override
  State<_TvPaneFocus> createState() => _TvPaneFocusState();
}

class _TvPaneFocusState extends State<_TvPaneFocus> {
  final _scope = FocusScopeNode(debugLabel: 'Title pane',
    directionalTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope);
  void enter() => enterScope(_scope);
  void _changed() {
    if (_scope.hasPrimaryFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scope.hasPrimaryFocus) { enter(); }
      });
    }
  }
  @override
  void initState() {
    super.initState();
    _scope.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.autofocus && primaryFocus?.context?.findAncestorWidgetOfExactType<_TvTitleAction>() == null) { enter(); }
    });
  }
  @override
  void dispose() {
    _scope.removeListener(_changed);
    _scope.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => FocusScope(node: _scope, includeSemantics: false, child: widget.child);
}

/// Rating, year and length: what decides whether a title is worth opening.
List<String> _factsOf(MetaPreview p, Meta? m) => [
  if ((m?.imdbRating ?? '').isNotEmpty) 'IMDb ${m!.imdbRating}',
  ?(m?.releaseInfo ?? p.releaseInfo),
  if (p.type == 'series') 'Series' else ?m?.runtime,
];

List<({String role, String names})> _creditLines(Meta m) => [
  if (m.credits?.directors case final people? when people.isNotEmpty)
    (role: people.length > 1 ? 'Directors' : 'Director', names: people.join(', ')),
  if (m.credits?.cast case final people? when people.isNotEmpty) (role: 'Cast', names: people.join(', ')),
];

class _Credit extends StatelessWidget {
  const _Credit(this.line, {this.maxLines = 2});
  final ({String role, String names}) line;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(children: [
      TextSpan(text: '${line.role}  ', style: _muted),
      TextSpan(text: line.names),
    ]),
    maxLines: maxLines, overflow: TextOverflow.ellipsis,
    style: context.tv ? FlickTv.meta : FlickText.metadata,
  );
}

/// TV's synopsis: what fits, and Select on a cut one opens all of it.
class _TvSynopsis extends StatelessWidget {
  const _TvSynopsis(this.name, this.text, this.lines);
  final String name, text;
  final int lines;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, space) {
    final painter = TextPainter(text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(FlickTv.body)),
      maxLines: lines, textScaler: MediaQuery.textScalerOf(context), textDirection: Directionality.of(context))
      ..layout(maxWidth: space.maxWidth);
    final cut = painter.didExceedMaxLines;
    painter.dispose();
    final shown = Text(text, maxLines: lines, overflow: TextOverflow.ellipsis, style: FlickTv.body);
    if (!cut) return shown;
    return FocusFrame.button(semanticLabel: '$text\nRead the whole synopsis', child: ExcludeSemantics(child: shown),  // stock:allow row
      onActivate: () => showFlickSheet<void>(context, (context) => InitialFocus(child: FlickTaskPanel(title: name,
        details: [Text(text, style: FlickTv.body)],
        actions: [FlickButton('Close', autofocus: true, onPressed: () => Navigator.pop(context))]))));
  });
}

/// The phone's synopsis: three lines, and a press shows the rest in place.
class _Synopsis extends StatefulWidget {
  const _Synopsis(this.text);
  final String text;
  @override
  State<_Synopsis> createState() => _SynopsisState();
}

class _SynopsisState extends State<_Synopsis> {
  bool _open = false;
  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, space) {
    final style = DefaultTextStyle.of(context).style.merge(FlickText.body);
    final painter = TextPainter(text: TextSpan(text: widget.text, style: style), maxLines: 3,
      textScaler: MediaQuery.textScalerOf(context), textDirection: Directionality.of(context))
      ..layout(maxWidth: space.maxWidth);
    final cut = painter.didExceedMaxLines;
    painter.dispose();
    if (!cut) return Text(widget.text, style: FlickText.body);
    return Semantics(button: true, expanded: _open, label: widget.text, onTap: _toggle, excludeSemantics: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggle, child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          AnimatedSize(alignment: Alignment.topLeft, curve: FlickTokens.curveEmphasis,
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.artworkFadeDuration,
            child: SizedBox(width: double.infinity, child: Text(widget.text, maxLines: _open ? null : 3,
              overflow: _open ? null : TextOverflow.ellipsis, style: FlickText.body))),
          Padding(padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(_open ? 'Less' : 'More', style: FlickText.metadata.copyWith(fontWeight: FontWeight.w700))),
        ])));
  });
}

/// The page's one red button: it starts playback and never opens a list. Takes no room when nothing can start by itself.
class _PlayButton extends StatefulWidget {
  const _PlayButton(this.meta, {required this.nothing, this.onGone, this.video, this.poster});

  /// Every source has answered with nothing to play, so there is nothing for this button to start.
  final ValueListenable<bool> nothing;

  /// The button went while it had focus.
  final VoidCallback? onGone;
  final Meta meta;
  final Video? video;
  final String? poster;
  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> {
  final _focus = FocusNode(debugLabel: 'Title play');
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    // On TV the page opens here, unless the viewer already moved to Back or an action, or came for one episode's list.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.tv && widget.video == null && _focus.context != null &&
          primaryFocus?.context?.findAncestorWidgetOfExactType<_TvTitleAction>() == null) { _focus.requestFocus(); }
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _start(Playback playback) async {
    if (_starting) return;
    _starting = true;
    try {
      await play(context, null, playback);
    } finally {
      _starting = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([history, addons, widget.nothing]), builder: (context, _) {
    final main = widget.nothing.value ? null : mainPlay(widget.meta, video: widget.video, poster: widget.poster);
    if (main == null) {
      if (_focus.hasFocus) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) widget.onGone?.call(); });
      return const SizedBox.shrink();
    }
    final p = main.playback, at = history.entry(p.type, p.videoId, scope: p.scope);
    final left = at == null || at.isNext || at.position <= Duration.zero ? Duration.zero : at.duration - at.position;
    return Padding(padding: const EdgeInsets.only(bottom: FlickTokens.railGap), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: double.infinity, child: FlickButton(main.label, icon: Icons.play_arrow_rounded, kind: FlickButtonKind.primary, focusNode: _focus,
        onPressed: () => _start(p))),
      // Where it was left, as on Home's card.
      if (left > Duration.zero) ...[
        const SizedBox(height: FlickTokens.railGap),
        FlickProgress(value: at!.position.inMilliseconds / at.duration.inMilliseconds, color: FlickTokens.accent, slash: true),
        const SizedBox(height: 6),
        Text('${playerTime(left)} left', style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted)),
      ],
    ]));
  });
}

/// My List, Like, Trailer and Restart, beside the main button. The first two are saved on this device.
class _TitleActions extends StatefulWidget {
  const _TitleActions(this.preview, this.meta);
  final MetaPreview preview;
  final Meta? meta;
  @override
  State<_TitleActions> createState() => _TitleActionsState();
}

class _TitleActionsState extends State<_TitleActions> {
  String? _error;

  /// The icon a remote is on. Its name stands after them all, so none of them moves: a TV shows no tooltip.
  IconData? _on;
  String? _named;

  Future<bool> _run(Future<void> Function() change, {String error = 'Could not save. Try the action again.'}) async {
    try {
      await change();
      if (mounted) setState(() => _error = null);
      return true;
    } catch (_) {
      if (mounted) setState(() => _error = error);
      return false;
    }
  }

  Widget _action(String caption, IconData icon, String label, Future<bool> Function() run,
      {bool? on, IconData? onIcon, String? onLabel}) {
    if (_on == icon) _named = caption;
    return context.tv ? Focus(canRequestFocus: false, skipTraversal: true, includeSemantics: false,
        onFocusChange: (focused) => setState(() => _on = focused ? icon : _on == icon ? null : _on),
        child: _TvTitleAction(on == true ? onIcon! : icon, on == true ? onLabel! : label, run, selected: on))
    : Expanded(child: ToggleAction(on: on, icon: icon, onIcon: onIcon ?? icon, label: label,
        onLabel: onLabel ?? label, caption: caption, onPressed: run));
  }

  /// Icons and the focused one's name on TV; equal columns on the phone.
  Widget _line(List<Widget> actions) => context.tv ? Row(children: [...actions,
      if (_named case final name? when !device.desktop) Expanded(child: Padding(padding: const EdgeInsets.only(left: 8),
        child: ExcludeSemantics(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: FlickTv.meta))))])
    : Row(crossAxisAlignment: CrossAxisAlignment.start, children: actions);

  @override
  Widget build(BuildContext context) {
    final p = widget.preview, m = widget.meta;
    return ListenableBuilder(listenable: Listenable.merge([saved, history]), builder: (context, _) {
      final trailer = m?.trailers.firstOrNull;
      final replay = m == null ? null : replayLabel(m);
      _named = null;
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _line([
          _action(saved.inMyList(p) ? 'In My List' : 'My List', Icons.playlist_add, 'Add to My List', () => _run(() => saved.toggleMyList(p)),
            on: saved.inMyList(p), onIcon: Icons.playlist_add_check, onLabel: 'Remove from My List'),
          _action(saved.isLiked(p.id, scope: p.scope, type: p.type) ? 'Liked' : 'Like', Icons.thumb_up_outlined, 'Like title',
            () => _run(() => saved.toggleLike(p.id, scope: p.scope, type: p.type)),
            on: saved.isLiked(p.id, scope: p.scope, type: p.type), onIcon: Icons.thumb_up_rounded, onLabel: 'Unlike title'),
          if (trailer != null) _action('Trailer', Icons.movie_outlined, 'Watch trailer',
            () => _run(() => openExternal(trailerLink(trailer)), error: 'Could not open the trailer: ${trailerLink(trailer)}')),
          if (replay != null) _action(replay, Icons.replay_rounded, replay, () => _run(() => replayTitle(context, m!),
            error: 'Could not start it. Try again.')),
        ]),
        if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: context.tv ? FlickTv.meta : FlickText.body)),
      ]);
    });
  }
}

/// D3 Streams for one episode.
class StreamsScreen extends StatefulWidget {
  const StreamsScreen(this.meta, this.video, {super.key});
  final Meta meta;
  final Video video;

  @override
  State<StreamsScreen> createState() => _StreamsScreenState();
}

class _StreamsScreenState extends State<StreamsScreen> {
  final _streams = GlobalKey<_StreamListState>();
  Meta get meta => widget.meta;
  Video get video => widget.video;

  @override
  Widget build(BuildContext context) {
    if (context.tv) { return _TvTitleScreen(
      (id: meta.id, type: meta.type, name: meta.name, poster: meta.poster, scope: meta.scope, releaseInfo: meta.releaseInfo),
      meta: meta, video: video,
    ); }
    final ep = episodeLabel(video.season, video.episode);
    return Scaffold(
      appBar: AppBar(title: const Text('Streams'), actions: [
        CompanionButton(playback: episodePlayback(meta, video), position: () =>
          history.position(meta.type, video.id, scope: videoScope(video.id, meta.scope))),
        FlickButton.icon(Icons.extension_outlined, label: 'Sources', tooltip: 'Sources', onPressed: () => _openSources(context)),
        const SizedBox(width: 8),
      ]),
      body: FlickRefresh(onRefresh: () async { await _streams.currentState?.refresh(); }, child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${meta.name} · $ep', style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted)),
              if (video.title.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(video.title, style: FlickText.railHeading),
              ],
            ]),
          ),
        ),
        _StreamList(episodePlayback(meta, video), poster: meta.poster, key: _streams),
        SliverPadding(padding: EdgeInsets.only(bottom: 28 + MediaQuery.paddingOf(context).bottom)),
      ])),
    );
  }
}

/// Every stream source asked in parallel, one group each; external services gather under "Where to watch".
class _StreamList extends StatefulWidget {
  const _StreamList(this.playback, {this.poster, this.nothing, super.key});
  final Playback playback;
  final String? poster;

  /// Told when every source that Play would ask has answered with nothing to play, and when one has something again.
  final ValueNotifier<bool>? nothing;

  @override
  State<_StreamList> createState() => _StreamListState();
}

class _StreamListState extends State<_StreamList> {
  var _sources = <Addon>[];

  /// Addon id → its streams, or the error it failed with; absent while asking.
  final _results = <String, Object>{};

  /// Addon id → the request whose answer is still wanted; a stale answer is dropped.
  final _asking = <String, Object>{};
  String? _filter;

  /// Parsed quality label ('1080p', 'Unknown', ...) the rows are narrowed to; null shows all.
  String? _quality;
  bool _startOver = false;

  /// Qualities among loaded streams, best first, 'Unknown' last.
  List<String> _qualities(Iterable<Addon> from) {
    const order = ['4K', '2160p', '1080p', '720p', '480p', '360p'];
    final found = {
      for (final a in from)
        if (_results[a.id] case final List<AddonStream> l)
          for (final s in l)
            if (s.externalUrl == null && playable(s)) describeStream(s).quality,
    };
    int rank(String q) => q == 'Unknown' ? order.length : order.indexOf(q);
    return found.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  Future<void> refresh() async {
    addons.forget();
    // Pull/automatic refresh must never open a provider verification page.
    for (final a in _sources.where((a) => a.isMoviepire)) {
      final owner = _asking.remove(a.id);
      if (owner != null) unawaited(addons.moviepire.cancel(owner));
      _results.remove(a.id);
    }
    final requests = _sources.where((a) => !a.isMoviepire).map(_ask).toList();
    setState(() {});
    await Future.wait(requests);
  }

  @override
  void initState() {
    super.initState();
    _sync();
    addons.addListener(_changed);
  }

  @override
  void dispose() {
    addons.removeListener(_changed);
    for (final owner in _asking.values) { unawaited(addons.moviepire.cancel(owner)); }
    super.dispose();
  }

  void _changed() => setState(_sync);

  /// Keeps groups for sources still there, asks only the new ones.
  void _sync() {
    final next = addons.streamSources(widget.playback.type, widget.playback.videoId);
    final ids = {for (final a in next) a.id};
    for (final entry in _asking.entries.where((e) => !ids.contains(e.key))) {
      unawaited(addons.moviepire.cancel(entry.value));
    }
    _results.removeWhere((id, _) => !ids.contains(id));
    _asking.removeWhere((id, _) => !ids.contains(id));
    if (!ids.contains(_filter)) _filter = null;
    for (final a in next) {
      if (!a.isMoviepire && !_sources.any((o) => o.id == a.id)) _ask(a);
    }
    _sources = next;
  }

  /// While a source is still being asked, the last answer stands, so a refresh doesn't flash the button.
  void _report() {
    final answers = [for (final a in _sources) if (!a.isMoviepire) _results[a.id]];
    if (answers.any((r) => r is List<AddonStream> && r.any((s) => s.externalUrl == null && playable(s)))) {
      widget.nothing?.value = false;
    } else if (!answers.contains(null)) {
      // A source that failed may still have it.
      widget.nothing?.value = answers.isNotEmpty && answers.every((r) => r is List<AddonStream>);
    }
  }

  Future<void> _ask(Addon a) async {
    final token = Object();
    _asking[a.id] = token;
    _results.remove(a.id);
    Object r;
    try {
      r = a.isMoviepire
        ? await addons.moviepireStreams(widget.playback.type, widget.playback.videoId, owner: token)
        : await addons.streams(a, widget.playback.type, widget.playback.videoId);
    } catch (e) {
      r = e;
    }
    if (!mounted || _asking[a.id] != token) return;
    _asking.remove(a.id);
    setState(() => _results[a.id] = r);
    _report();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: history,
    builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final children = _children();
    if (!context.tv) { return SliverList.list(children: children); }
    return _capped(SliverMainAxisGroup(slivers: [for (final child in children)
      if (child is _TvPaneFocus)
        SliverPadding(key: child.key, padding: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad, vertical: 6),
          sliver: InitialFocus(child: child))
      else
        SliverToBoxAdapter(child: Padding(key: child.key,
          padding: EdgeInsets.symmetric(horizontal: FlickTv.gridPad, vertical: child is _Chips<String?> || child is _Chips<bool> ? 0 : 6),
          child: RevealArea(child: child is _Chips<String?> || child is _Heading
              ? child : InitialFocus(child: child)))),
    ]));
  }

  /// The TV pane already stands its content on one edge; the phone's rows run edge to edge and keep the gutter inside.
  double get _edge => context.tv ? 0 : FlickTokens.pageGutter;

  List<Widget> _children() {
    if (_sources.isEmpty) {
      return [
        FlickNotice(glyph: LedgerGlyph.empty, sentence: 'Install a stream source to find playable links',
            layout: NoticeLayout.inline, live: false,
            actions: [FlickButton('Add a source', kind: FlickButtonKind.primary, onPressed: () => _openSources(context))]),
      ];
    }
    // A source that answered with nothing is named once below; a chip for it would only lead to an empty list.
    final offered = [for (final a in _sources) if (!_nothing(a)) a];
    final filter = offered.any((a) => a.id == _filter) ? _filter : null;
    final shown = [for (final a in _sources) if (filter == null || filter == a.id) a];
    final services = [
      for (final a in shown)
        if (_results[a.id] case final List<AddonStream> l)
          for (final s in l)
            if (s.externalUrl != null) (a, s),
    ];
    // Every source answered with only services (or nothing): say so, and offer a real stream source.
    final noStreams = _sources.every((a) => switch (_results[a.id]) {
          final List<AddonStream> l => l.every((s) => s.externalUrl != null),
          _ => false,
        });
    final noun = widget.playback.type == 'series' ? 'episode' : 'movie';
    final qualities = _qualities(_sources);
    final quality = qualities.contains(_quality) ? _quality : null;
    final position = history.position(widget.playback.type, widget.playback.videoId, scope: widget.playback.scope);
    return [
      if (position > Duration.zero && !noStreams) ...[
        // Where a source below starts. "Resume" is the main button's word.
        _Chips([(false, 'From ${playerTime(position)}'), (true, 'From the beginning')], _startOver,
          (value) => setState(() => _startOver = value), scroll: true, inset: _edge),
      ],
      if (offered.length >= 2)
        _Chips([(null, 'All'), for (final a in offered) (a.id, _results[a.id] == null || _results[a.id] is List ? a.name : '${a.name} · no answer')],
            filter, scroll: true, inset: _edge,
            (id) => setState(() => _filter = id)),
      if (qualities.length >= 2 && !noStreams)
        _Chips([(null, 'Any quality'), for (final q in qualities) (q, q)], quality, scroll: true, inset: _edge,
            (q) => setState(() => _quality = q)),
      if (noStreams)
        FlickNotice(
          glyph: LedgerGlyph.noStreams,
          sentence: 'No streams for this $noun',
          cause: 'Asked ${_sources.map((a) => a.name).join(', ')}',
          layout: NoticeLayout.inline,
          live: false,
          actions: [
            FlickButton('Refresh streams', onPressed: () { refresh(); }),
            FlickButton('Add a source', kind: FlickButtonKind.primary, onPressed: () => _openSources(context)),
          ],
        ),
      for (final a in shown)
        if ((!noStreams || a.isMoviepire) && !_nothing(a)) ..._group(a, quality),
      if (!noStreams && shown.any(_nothing))
        Padding(padding: EdgeInsets.fromLTRB(_edge, 20, _edge, 8),
          child: Text('No streams from ${[for (final a in shown) if (_nothing(a)) a.name].join(', ')}',
            style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted))),
      if (services.isNotEmpty) ...[
        const _Heading('Where to watch'),
        Padding(
          padding: EdgeInsets.fromLTRB(_edge, 0, _edge, 8),
          child: Text('${{for (final (a, _) in services) a.name}.join(', ')} · Opens another app or website.',
              style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted)),
        ),
        for (final (a, s) in services) _ServiceRow(s, widget.playback, a, key: ValueKey(s.externalUrl)),
      ],
    ];
  }

  /// Answered, with nothing. Moviepire keeps its own row, because asking it is the viewer's choice.
  bool _nothing(Addon a) => !a.isMoviepire && switch (_results[a.id]) { final List<AddonStream> l => l.isEmpty, _ => false };

  List<Widget> _group(Addon a, String? quality) {
    final r = _results[a.id];
    final List<Widget> children;
    final empty = r is List<AddonStream> && r.isEmpty;
    if (a.isMoviepire && !_asking.containsKey(a.id) && (r == null || empty || r is MoviepireException && r.cancelled)) {
      children = [_Heading(a.name), FlickNotice(glyph: LedgerGlyph.playback,
        sentence: empty ? 'No Moviepire source found for this title' : 'Find a source with Moviepire',
        cause: 'Provider verification may be required. Downloads are unavailable.',
        live: false,
        actions: [FlickButton('Find Moviepire sources', kind: FlickButtonKind.primary, onPressed: () => setState(() { _ask(a); }))])];
    } else if (r is List<AddonStream>) {
      final rows = [
        for (final s in r)
          if (s.externalUrl == null && playable(s) && (quality == null || describeStream(s).quality == quality))
            _StreamRow(s, widget.playback, a, start: _startOver ? Duration.zero : null,
              poster: widget.poster, key: ValueKey((a.id, s))),
      ];
      // A services-only answer lives under "Where to watch" and must not read as streams found.
      if (rows.isEmpty && r.isNotEmpty && r.every((s) => s.externalUrl != null)) { return const []; }
      final torrents = r.where((s) => s.externalUrl == null && !playable(s)).length;
      children = [
        _Heading(a.name),
        if (torrents > 0)
          Padding(
            padding: EdgeInsets.fromLTRB(_edge, 0, _edge, 8),
            child: Text('$torrents torrent ${torrents == 1 ? 'stream needs' : 'streams need'} the Android app',
              style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted)),
          ),
        if (rows.isEmpty && (torrents == 0 || quality != null))
          Padding(
            padding: EdgeInsets.fromLTRB(_edge, 0, _edge, 8),
            child: Text(quality == null ? 'Nothing found' : 'No $quality streams from this source', style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted)),
          ),
        ...rows,
      ];
    } else {
      children = [
        _Heading(a.name),
        if (r == null)
          for (var i = 0; i < 2; i++)
            if (context.tv) const FocusFrame(semanticLabel: 'Loading streams', child: _RowSkeleton())
            else const _RowSkeleton()
        else
          FlickNotice(
            glyph: LedgerGlyph.source,
            sentence: r is DramaWaveException ? friendlyNotice(r).sentence : "${a.name} didn't answer",
            cause: r is AddonException ? (friendlyNotice(r).cause ?? friendlyNotice(r).sentence) : r is MoviepireException ? r.message : null,
            layout: NoticeLayout.inline,
            actions: r is DramaWaveException && r.kind == DramaWaveError.locked ? const []
              : [FlickButton('Retry', onPressed: () => setState(() { _ask(a); }))],
          ),
      ];
    }
    if (!context.tv) { return children; }
    // Each source retains focus while another source inserts or replaces its rows.
    return [_TvPaneFocus(key: ValueKey(('source', a.id)), autofocus: false,
      child: SliverList.list(children: [
        for (final child in children) Padding(key: child.key, padding: const EdgeInsets.symmetric(vertical: 6),
          child: RevealArea(child: child)),
      ]),
    )];
  }

}

/// Keeps each dot with what follows it, so a line never ends on one.
const _dot = ' ·\u00A0';

class _StreamRow extends StatefulWidget {
  const _StreamRow(this.stream, this.playback, this.addon, {this.poster, this.start, super.key});
  final AddonStream stream;
  final Playback playback;
  final Addon addon;
  final String? poster;
  final Duration? start;

  @override
  State<_StreamRow> createState() => _StreamRowState();
}

class _StreamRowState extends State<_StreamRow> {
  String? _playbackQueueNotice;
  var _queuing = false;
  var _queued = false;
  var _failed = false;

  Future<void> _download() async {
    if (_queuing || _queued) return;
    setState(() {
      _queuing = true;
      _failed = false;
    });
    try {
      var queued = true;
      final stream = widget.stream;
      final playback = widget.playback;
      if (stream.infoHash != null) {
        queued = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TorrentScreen(
          magnetFor(stream),
          fileIdx: stream.fileIdx,
          season: playback.season,
          episode: playback.episode,
          title: playback.title,
          playback: playback,
          download: true,
          subtitles: stream.subtitles,
          poster: widget.poster,
        ))) == true;
      } else {
        await downloads.enqueueStream(
          url: stream.url!,
          headers: stream.headers,
          title: playback.title,
          poster: widget.poster,
          playback: playback,
          subtitles: stream.subtitles,
        );
      }
      if (mounted) setState(() => _queued = queued);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _queuing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stream = widget.stream;
    final playback = widget.playback;
    final addon = widget.addon;
    final i = describeStream(stream);
    final release = i.lines.firstOrNull ?? stream.filename ??
        (stream.name == i.quality ? null : stream.name) ?? playback.title;
    // A release name has no spaces: let it turn after its dots and dashes, not in the middle of a word.
    final shownRelease = release.replaceAllMapped(RegExp(r'[.\-_](?=\w)'), (m) => '${m[0]}\u200B');
    // Larger text needs the badge's room for the name.
    final large = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    final seeders = i.seeders;
    final tint = switch (seeders) {
      null => FlickTokens.textSecondary,
      >= 20 => context.flick.success,
      0 => context.flick.warning,
      _ => FlickTokens.textSecondary,
    };
    final telemetry = <List<InlineSpan>>[
      if (large && !context.tv) [TextSpan(text: i.quality, style: const TextStyle(color: FlickTokens.textPrimary, fontWeight: FontWeight.w700))],
      // Seeders only mean something for torrents; unknown is "—", never 0.
      if (stream.infoHash != null)
        [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.person_outline, size: 14, color: tint),
          ),
          TextSpan(text: ' ${seeders ?? '—'}', style: streamMonoStyle.copyWith(color: tint, fontSize: context.tv ? 14 : 12)),
        ],
      if (i.size != null) [TextSpan(text: i.size, style: context.tv ? streamMonoStyle.copyWith(fontSize: 14) : streamMonoStyle)],
      if (i.origin != null) [TextSpan(text: i.origin)],
    ];
    final source = (stream.url != null || stream.infoHash != null) && stream.externalUrl == null;
    final downloadable = source && !addon.isMoviepire && !addon.isDramaWave && (stream.infoHash == null || device.torrentDownloads);
    final queueAction = playback.type == 'movie' && source
      ? ListenableBuilder(listenable: movieQueue, builder: (context, _) => QueueIconButton(
          tooltip: movieQueue.contains(playback.videoId, provider: addon.base, scope: playback.scope) ? 'Already in playback queue' : 'Add to playback queue',
          onPressed: () async {
            final added = await movieQueue.add(QueuedMovie.fromStream(playback.videoId, playback.title,
              playback.poster ?? widget.poster, addon, stream, start: widget.start, scope: playback.scope));
            if (mounted) {
              setState(() => _playbackQueueNotice = movieQueue.error ??
                (added ? 'Added to playback queue.' : 'Already in playback queue.'));
            }
          }, icon: Icon(movieQueue.contains(playback.videoId, provider: addon.base, scope: playback.scope) ? Icons.playlist_add_check : Icons.playlist_add)))
      : null;
    final downloadLabel = stream.infoHash != null ? 'Download torrent' : 'Download';
    final status = _playbackQueueNotice ?? (_queued ? 'Queued' : _queuing ? 'Queuing…' : _failed ? "Couldn't queue download. Try again." : null);
    if (context.tv) { return Row(children: [
      Expanded(child: _Press(
        label: [i.quality, release, if (seeders != null) '$seeders seeders', ?i.size].join(', '),
        onTap: () async => play(context, stream, playback, addon: addon, start: widget.start),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: FlickTokens.surface1,
            borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
          child: Row(children: [
            const Icon(Icons.play_arrow_rounded, size: 24),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.quality, style: streamMonoStyle.copyWith(fontSize: 16, height: 22 / 16)),
              Text(shownRelease, maxLines: 2, overflow: TextOverflow.ellipsis, style: FlickTv.meta.merge(_muted)),
              if (telemetry.isNotEmpty) Text.rich(TextSpan(style: FlickTv.meta.merge(_muted), children: [
                for (final (n, part) in telemetry.indexed) ...[if (n > 0) const TextSpan(text: _dot), ...part],
              ])),
              if (status != null) Semantics(liveRegion: true, child: Text(status, style: FlickTv.meta.copyWith(
                color: _failed ? context.flick.danger : FlickTokens.textSecondary))),
            ])),
          ]),
        ),
      )),
      if (downloadable) ...[
        const SizedBox(width: 12),
        _TvTitleAction(_queued ? Icons.check : Icons.download_outlined,
          status ?? downloadLabel, _queuing || _queued ? null : _download),
      ],
      ?queueAction,
    ]); }
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Press(
              label: [
                i.quality,
                release,
                if (seeders != null) '$seeders seeders',
                ?i.size,
                if (i.origin != null) 'from ${i.origin}',
              ].join(', '),
              onTap: () async {
                HapticFeedback.lightImpact();
                await play(context, stream, playback, addon: addon, start: widget.start);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(children: [
                  if (!large) SizedBox(
                    width: FlickTokens.streamQualityWidth,
                    child: Container(
                      height: 24,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: FlickTokens.surface2,
                        borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(i.quality, style: FlickText.metadata.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                  if (!large) const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(shownRelease, maxLines: large ? 3 : 2, overflow: TextOverflow.ellipsis, style: context.tv ? FlickTv.body : FlickText.body),
                      for (final l in i.lines.skip(1)) Text(l, style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted)),
                      if (telemetry.isNotEmpty)
                        Text.rich(TextSpan(style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted), children: [
                          for (final (n, part) in telemetry.indexed) ...[if (n > 0) const TextSpan(text: _dot), ...part],
                        ])),
                    ]),
                  ),
                ]),
              ),
            ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(status, style: FlickText.metadata.copyWith(
                    color: _failed ? context.flick.danger : FlickTokens.textSecondary,
                  )),
                ),
              ),
          ]),
        ),
        ?queueAction,
        if (downloadable && stream.infoHash == null)
          Semantics(
            container: true,
            label: downloadLabel,
            button: true,
            enabled: !_queuing && !_queued,
            onTap: _queuing || _queued ? null : _download,
            excludeSemantics: true,
            child: FlickButton.icon(
              _queued ? Icons.check : Icons.download_outlined,
              label: downloadLabel,
              tooltip: downloadLabel,
              onPressed: _queuing || _queued ? null : _download,
            ),
          ),
        if (downloadable && stream.infoHash != null)
          ListenableBuilder(listenable: downloads, builder: (context, _) {
            final hash = stream.infoHash;
            final d = hash == null ? null : downloads.of(hash, stream.fileIdx, playback.videoId);
            final done = d?.state == DownloadState.done;
            final active = d != null && d.state != DownloadState.failed && !done;
            return DownloadButton(
              progress: active ? (d.total > 0 ? (d.bytes / d.total).clamp(0.0, 1.0) : 0) : null,
              done: done,
              label: downloadLabel,
              onPressed: _queuing || _queued || active || done ? null : _download,
            );
          }),
      ]),
    );
  }
}

/// A "where to watch" offer (externalUrl): opens the service's app or site.
class _ServiceRow extends StatefulWidget {
  const _ServiceRow(this.stream, this.playback, this.addon, {super.key});
  final AddonStream stream;
  final Playback playback;
  final Addon addon;

  @override
  State<_ServiceRow> createState() => _ServiceRowState();
}

class _ServiceRowState extends State<_ServiceRow> {
  var _failed = false;
  var _noHandler = false;

  Future<void> _open() async {
    HapticFeedback.lightImpact();
    setState(() => _failed = _noHandler = false);
    try {
      await play(context, widget.stream, widget.playback, addon: widget.addon);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => e.code == 'noHandler' ? _noHandler = true : _failed = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.stream.name ?? 'This service';
    final offer = widget.stream.title;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Press(
        label: '${[name, ?offer].join(', ')}. Opens another app or website.',
        link: true,
        onTap: _open,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: EdgeInsets.symmetric(horizontal: context.tv ? 0 : FlickTokens.pageGutter, vertical: 10),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))),
          child: Row(children: [
            SizedBox(
              width: FlickTokens.streamQualityWidth,
              child: Center(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: FlickTokens.surface1,
                    borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
                  ),
                  child: const Icon(Icons.open_in_new, size: 20),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: context.tv ? FlickTv.card : FlickText.cardTitle),
                if (offer != null) Text(offer, style: (context.tv ? FlickTv.meta : FlickText.metadata).merge(_muted)),
              ]),
            ),
          ]),
        ),
      ),
      if (_noHandler)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('No browser on this device. Open on your phone:', style: FlickText.body),
            SelectableText(widget.stream.externalUrl!, style: context.tv ? monoStyle : streamMonoStyle),
          ]),
        ),
      if (_failed)
        FlickNotice(glyph: LedgerGlyph.playback, sentence: "Couldn't open $name", layout: NoticeLayout.inline,
            actions: [FlickButton('Retry', onPressed: _open)]),
    ]);
  }
}

/// The episode Watch Now would open, once the viewer has started the show; a new show marks nothing.
String? _nextEpisode(Meta m) {
  final started = m.videos.any((v) =>
      history.isWatched(m.type, v.id, scope: m.scope) || history.entry(m.type, v.id, scope: m.scope) != null);
  return started ? videoToWatch(m, history.entries, watched: history.watchedLatestFirst)?.id : null;
}

/// An episode, with where the viewer is in it: in progress, next, watched or untouched, in that order. Spec:
/// design/watched.md.
class _EpisodeRow extends StatefulWidget {
  const _EpisodeRow(this.meta, this.video, {this.onSelect, this.next = false, super.key});
  final Meta meta;
  final Video video;
  final VoidCallback? onSelect;
  final bool next;

  @override
  State<_EpisodeRow> createState() => _EpisodeRowState();
}

class _EpisodeRowState extends State<_EpisodeRow> {
  bool _failed = false;

  Future<void> _toggle(bool watched) async {
    final m = widget.meta, v = widget.video;
    setState(() => _failed = false);
    try {
      await history.setWatched(m.type, v.id, !watched, scope: m.scope, next: watched ? null : nextUpAfter(m, v.id));
      if (mounted && !context.tv) HapticFeedback.selectionClick();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.meta, v = widget.video, tv = context.tv;
    final released = v.released?.toLocal();
    final future = released != null && released.isAfter(DateTime.now());
    final name = [if (v.episode != null) 'E${v.episode}', if (v.title.isNotEmpty) v.title].join(' · ');
    final date = released == null ? null : (future ? 'Airs ${_day(released)}' : '${_day(released)} ${released.year}');
    final entry = history.entry(meta.type, v.id, scope: meta.scope);
    final watched = history.isWatched(meta.type, v.id, scope: meta.scope);
    final playing = entry != null && !entry.isNext && entry.position > Duration.zero ? entry : null;
    final next = playing == null && widget.next;
    final seen = playing == null && !next && watched;
    final left = playing != null && playing.duration > playing.position ? playing.duration - playing.position : null;
    final status = playing != null
        ? ['in progress', if (left != null) '${playerTime(playing.position)} of ${playerTime(playing.duration)}'].join(', ')
        : next ? 'next episode' : seen ? 'watched' : null;
    // Episode pictures can give the story away, so unwatched ones are blurred on request. The title stays (a decision:
    // titles can spoil too, but the row needs a name). Static filter, so reduced motion changes nothing.
    final hidden = settings.hideSpoilers && !watched && playing == null;
    final style = (tv ? FlickTv.meta : FlickText.metadata).merge(_muted);
    final ep = episodeLabel(v.season, v.episode);
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: _Press(
          outline: true, label: [name, ?date, ?status, if (hidden) 'Hidden to avoid spoilers'].join(', '),
          onTap: future
              ? null
              : widget.onSelect ?? () => Navigator.push(context, MaterialPageRoute(builder: (_) => StreamsScreen(meta, v))),
          child: Container(
            constraints: BoxConstraints(minHeight: tv ? 70 : 78),
            padding: EdgeInsets.fromLTRB(tv ? _episodeInset : 20, 8, future ? 20 : 4, 8),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                child: SizedBox(
                  width: 96,
                  height: 54,
                  child: Stack(fit: StackFit.expand, children: [
                    // Seen episodes recede, so a long season shows where the viewer is at a glance.
                    AnimatedOpacity(
                      opacity: seen ? 0.55 : 1,
                      duration: still ? Duration.zero : FlickTokens.stateDuration,
                      curve: FlickTokens.curveIn,
                      child: _blurred(hidden, v.thumbnail != null ? NetImage(v.thumbnail!)
                        // No picture to come, so not a skeleton: its number instead.
                        : ColoredBox(color: FlickTokens.surface2, child: Center(child: ExcludeSemantics(child: Text(v.episode == null ? '' : '${v.episode}',
                          textScaler: TextScaler.noScaling, style: FlickText.cardTitle.merge(_muted)))))),
                    ),
                    if (playing != null && left != null)
                      ThumbnailProgress(value: playing.position.inMilliseconds / playing.duration.inMilliseconds)
                    else if (seen)
                      const ThumbnailProgress(value: 1, watched: true),
                  ]),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: tv ? FlickTv.body : FlickText.body),
                  Wrap(spacing: FlickTokens.grid * 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (next) const NextMarker(),
                    if (playing != null) Text(left == null ? 'In progress' : '${playerTime(left)} left', style: style),
                    if (seen) Text('Watched', style: style),
                    if (date != null) Text(date, style: style),
                  ]),
                ]),
              ),
            ]),
          ),
        )),
        if (!future) Padding(
          padding: const EdgeInsets.only(right: FlickTokens.grid * 2),
          child: WatchedToggle(watched: watched, label: 'Mark $ep ${watched ? 'unwatched' : 'watched'}',
            onPressed: () => _toggle(watched)),
        ),
      ]),
      if (_failed) Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Semantics(liveRegion: true, child: Text("Couldn't save that. Try the eye again.",
          style: (tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.danger))),
      ),
    ]);
  }
}

Widget _blurred(bool on, Widget picture) =>
    on ? ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: picture) : picture;

/// Scale 0.97 while pressed (not under reduced motion); one semantics node with [label].
class _Press extends StatefulWidget {
  const _Press({required this.label, required this.onTap, required this.child, this.link = false, this.outline = false});
  final String label;
  final VoidCallback? onTap;
  final Widget child;
  final bool link, outline;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  @override
  Widget build(BuildContext context) => context.tv
      ? FocusFrame.button(  // stock:allow card
          outline: widget.outline,
          semanticLabel: widget.label,
          onActivate: widget.onTap,
          child: ExcludeSemantics(child: widget.child),
        )
      : Semantics(
        container: true,
        button: !widget.link,
        link: widget.link,
        enabled: widget.onTap != null,
        label: widget.label,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: FocusFrame.button(  // stock:allow card
          outline: widget.outline,
          compact: false,
          onActivate: widget.onTap,
          child: widget.child,
        ),
      );
}

/// Horizontal choice chips; a change gives a selection haptic.
class _Chips<T> extends StatelessWidget {
  const _Chips(this.items, this.selected, this.onSelect, {this.scroll = false, this.inset});

  /// Where the first one stands, when not on the page's own edge.
  final double? inset;

  /// One line on the phone, running past the edge, for filters that would push what they filter off the screen.
  final bool scroll;
  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final padding = EdgeInsets.symmetric(horizontal: inset ?? (context.tv ? FlickTv.gridPad : FlickTokens.pageGutter));
    final line = scroll && !context.tv;
    final chips = [for (final (value, label) in items) FlickChoice(pill: true, label: Text(label), selected: value == selected,
      onSelected: (_) {
        if (value == selected) return;
        if (!context.tv) HapticFeedback.selectionClick();
        onSelect(value);
      })];
    final keys = Focus(canRequestFocus: false, skipTraversal: true, includeSemantics: false, onKeyEvent: (scope, event) {
      if (event is KeyUpEvent || (event.logicalKey != LogicalKeyboardKey.arrowLeft && event.logicalKey != LogicalKeyboardKey.arrowRight)) return KeyEventResult.ignored;
      final nodes = scope.traversalDescendants.where((node) => node.canRequestFocus && !node.skipTraversal && node is! FocusScopeNode).toList();
      final index = nodes.indexWhere((node) => node.hasFocus);
      final next = index + (event.logicalKey == LogicalKeyboardKey.arrowRight ? 1 : -1);
      if (index < 0 || next < 0 || next >= nodes.length) return KeyEventResult.ignored;
      tvReveal(nodes[next]);
      return KeyEventResult.handled;
      // No traversal group of its own: a second focus history swallows a press on the way back down.
    }, child: line ? Row(spacing: 8, children: chips) : Wrap(spacing: 8, children: chips));
    return line ? SingleChildScrollView(scrollDirection: Axis.horizontal, padding: padding, child: keys)
      : Padding(padding: padding, child: keys);
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.style = FlickText.cardTitle});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(context.tv ? 0 : 20, 20, context.tv ? 0 : 20, 8),
        child: Semantics(header: true, child: Text(text, style: context.tv ? FlickTv.railHeading : style)),
      );
}

class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(children: [
          Skeleton(width: FlickTokens.streamQualityWidth, height: 24, radius: FlickTokens.controlRadius),
          SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Skeleton(height: 16, radius: 4),
              SizedBox(height: 4),
              Skeleton(width: 140, height: 12, radius: 4),
            ]),
          ),
        ]),
      );
}

class _EpisodeSkeleton extends StatelessWidget {
  const _EpisodeSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 17),
        child: Row(children: [
          Skeleton(width: 96, height: 54),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Skeleton(width: 160, height: 16, radius: 4),
              SizedBox(height: 8),
              Skeleton(width: 80, height: 12, radius: 4),
            ]),
          ),
        ]),
      );
}

/// The franchise order after the title's own content; its entries open Quick Look, then Watch Now or their Title page.
Widget? _saga(BuildContext context, MetaPreview current) {
  final strip = sagaSection(context, current,
    onPlay: (p) => Navigator.push(context, EpisodeRoute<void>(next: true, crossfade: true, builder: (_) => WatchNowScreen(p))),
    onDetails: (p) => openTitleDetails(context, p));
  return strip == null ? null
    : SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(top: FlickTokens.sectionGap), child: strip));
}
