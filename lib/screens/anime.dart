import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../addons.dart';
import '../anime.dart';
import '../kit/focus.dart';
import '../kit/choice.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/refresh.dart';
import '../miruro_browser.dart';
import '../playback.dart';
import '../resume_source.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'discover.dart';
import 'resume.dart';
import 'watched.dart';

String _message(Object error) => error is AnimeException
    ? error.toString()
    : 'Could not load anime. Try again.';

/// The Anime destination's glyph: a line-drawn blossom, the rail's stroke.
const animeIcon = Icons.filter_vintage_outlined;

class AnimeTab extends StatefulWidget {
  const AnimeTab({this.client, this.onAddSources, super.key});
  final Anime? client;

  /// TV: the shell selects its Sources destination. Otherwise the app's named Sources route is used.
  final VoidCallback? onAddSources;
  @override
  State<AnimeTab> createState() => _AnimeTabState();
}

class _AnimeTabState extends State<AnimeTab> {
  final _browser = MiruroBrowser();
  late final _anime = widget.client ?? Anime(browser: _browser.request);
  final _search = TextEditingController();
  List<AnimeCard> _results = [];
  (String, String, String)? _selected;
  String? _error;
  bool _busy = false, _searched = false;
  int _generation = 0;

  Future<void> _find(String query, {bool refresh = false}) async {
    final token = ++_generation;
    setState(() {
      _busy = query.trim().isNotEmpty;
      _searched = _busy;
      _error = null;
      if (!refresh) _results = [];
    });
    if (!_busy) return;
    try {
      final results = await _anime.search(query);
      if (mounted && token == _generation) setState(() => _results = results);
    } catch (e) {
      if (mounted && token == _generation) setState(() => _error = _message(e));
    } finally {
      if (mounted && token == _generation) setState(() => _busy = false);
    }
  }

  void _cancelBrowser() =>
      unawaited(_browser.cancel().catchError((Object _) {}));

  @override
  void dispose() {
    _cancelBrowser();
    // TV never builds the Miruro client.
    if (!device.tv) _anime.close();
    _search.dispose();
    super.dispose();
  }

  // TV: Kitsu catalogs only, no Miruro search or WebView. The header keeps its element across feeds, so the
  // chip just used keeps focus.
  final _tvHeader = GlobalKey(debugLabel: 'Anime header');

  void _addSources() => (widget.onAddSources ?? () => Navigator.pushNamed(context, '/sources'))();

  Widget _buildTv(List<Catalog> catalogs, Catalog? selected) {
    // One reveal area: focusing a chip scrolls the whole header in, title included, since nothing focusable
    // sits above the chips.
    final header = KeyedSubtree(
      key: _tvHeader,
      child: RevealArea(child: Padding(
        padding: const EdgeInsets.only(top: FlickTv.insetV),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad),
            child: SizedBox(
              height: FlickTokens.minTouchTarget,
              child: Align(alignment: Alignment.centerLeft, child: Text('Anime', style: FlickTv.page)),
            ),
          ),
          // The tab's initial target: entering Anime with nothing remembered lands on the first catalog chip.
          InitialFocus(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad, vertical: 6),
              child: Row(children: [
                for (final c in catalogs) ...[
                  if (c != catalogs.first) const SizedBox(width: 8),
                  TvChoice(
                    c.name,
                    selected: c == selected,
                    onActivate: () {
                      if (c == selected) return;
                      HapticFeedback.selectionClick();
                      setState(() => _selected = (c.addon.base, c.type, c.id));
                    },
                  ),
                ],
              ]),
            ),
          ),
        ]),
      )),
    );
    return FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: HeroMode(
        enabled: !MediaQuery.disableAnimationsOf(context),
        child: selected == null
            ? TvDiscoverScroll(header: header, slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(FlickTv.gridPad, 16, FlickTv.gridPad, 24),
                    child: FlickNotice(
                      sentence: 'No anime catalogs are switched on.',
                      glyph: LedgerGlyph.empty,
                      actions: [FlickButton('Add sources', kind: FlickButtonKind.primary, notice: true, onPressed: _addSources)],
                    ),
                  ),
                ),
              ])
            : CatalogFeed(
                selected,
                tvHeader: header,
                onAddSources: _addSources,
                key: ValueKey(('tv-anime', selected.addon.base, selected.type, selected.id)),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => context.tv
      ? ListenableBuilder(
          listenable: addons,
          builder: (context, _) {
            final catalogs = addons.animeCatalogs;
            return _buildTv(
              catalogs,
              catalogs.where((c) => (c.addon.base, c.type, c.id) == _selected).firstOrNull ?? catalogs.firstOrNull,
            );
          },
        )
      : Material(
    color: FlickTokens.background,
    child: ListenableBuilder(
      listenable: addons,
      builder: (context, _) {
        final catalogs = addons.animeCatalogs;
        final selected = catalogs.where(
          (c) => (c.addon.base, c.type, c.id) == _selected,
        ).firstOrNull ?? catalogs.firstOrNull;
        final heroes = !MediaQuery.disableAnimationsOf(context);
        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _search,
                        style: FlickText.body,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _find,
                        onChanged: (q) {
                          if (q.trim().isEmpty) _find(q);
                        },
                        decoration: InputDecoration(
                          labelText: 'Search anime',
                          constraints: const BoxConstraints(minHeight: 56),
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: FlickButton.icon(
                            Icons.arrow_forward,
                            label: 'Search anime',
                            tooltip: 'Search anime',
                            onPressed: () => _find(_search.text),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: IndexedStack(
                  index: _searched ? 1 : 0,
                  children: [
                    HeroMode(
                      enabled: heroes && !_searched,
                      child: Column(
                        children: [
                          if (catalogs.isNotEmpty) ...[
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                              child: Row(
                                children: [
                                  for (final c in catalogs) ...[
                                    if (c != catalogs.first) const SizedBox(width: 8),
                                    FlickChoice(
                                      label: Text(c.name),
                                      selected: c == selected,

                                      onSelected: (_) {
                                        if (c == selected) return;
                                        HapticFeedback.selectionClick();
                                        setState(() => _selected = (c.addon.base, c.type, c.id));
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Expanded(
                            child: selected == null
                                ? FlickRefresh(onRefresh: () async { setState(() {}); }, child: SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 16, FlickTokens.pageGutter, 24),
                                    child: FlickNotice(
                                      sentence: 'No anime catalogs are switched on.',
                                      glyph: LedgerGlyph.empty,
                                      actions: [
                                        FlickButton('Sources', kind: FlickButtonKind.primary, notice: true,
                                          onPressed: () => Navigator.pushNamed(context, '/sources')),
                                      ],
                                    ),
                                  ))
                                : CatalogFeed(
                                    selected,
                                    key: ValueKey((selected.addon.base, selected.type, selected.id)),
                                  ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                            child: FlickNotice(
                              sentence: _error!,
                              glyph: LedgerGlyph.source,
                              layout: NoticeLayout.inline,
                              actions: [FlickButton('Retry', notice: true, onPressed: () => _find(_search.text))],
                            ),
                          ),
                        Expanded(
                          key: const ValueKey('anime-results'),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                            child: FlickRefresh(onRefresh: () => _find(_search.text, refresh: true),
                              scrollable: _busy || (_searched && (_error != null || _results.isNotEmpty)),
                              child: _busy && _results.isEmpty
                                ? const GridSkeleton(padding: EdgeInsets.zero)
                                : !_searched
                                ? const SizedBox.shrink()
                                : _error == null && _results.isEmpty
                                ? const Center(child: Text('No anime found.'))
                                : ListView.builder(
                                    itemCount: _results.length,
                                    itemBuilder: (context, index) {
                                      final card = _results[index];
                                      return _LedgerRow(
                                        outline: true,
                                        leading: SizedBox(
                                          width: 48,
                                          height: 72,
                                          child: card.poster == null
                                              ? const Icon(Icons.movie_outlined)
                                              : NetImage(card.poster!),
                                        ),
                                        title: Text(card.title, style: FlickText.cardTitle),
                                        trailing: const Icon(Icons.chevron_right),
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                _AnimeEpisodes(card, _anime, _cancelBrowser),
                                          ),
                                        ),
                                      );
                                    },
                                  )),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _AnimeEpisodes extends StatefulWidget {
  const _AnimeEpisodes(this.card, this.anime, this.cancel);
  final AnimeCard card;
  final Anime anime;
  final VoidCallback cancel;
  @override
  State<_AnimeEpisodes> createState() => _AnimeEpisodesState();
}

class _AnimeEpisodesState extends State<_AnimeEpisodes> {
  late Future<List<AnimeEpisode>> _episodes = widget.anime.episodes(
    widget.card.id,
  );
  Future<void> _refresh() async {
    setState(() => _episodes = widget.anime.episodes(widget.card.id));
    await _episodes;
  }
  /// Miruro passes no episode list to the player, so marking here moves no Continue Watching card on.
  String? _failed;
  Future<void> _toggle(String id, bool watched) async {
    setState(() => _failed = null);
    try {
      await history.setWatched('anime', id, !watched);
      HapticFeedback.selectionClick();
    } catch (_) {
      if (mounted) setState(() => _failed = id);
    }
  }
  @override
  void dispose() {
    widget.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.card.title)),
    body: FlickRefresh(onRefresh: _refresh, child: FutureBuilder(
      future: _episodes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(FlickTokens.pageGutter),
            child: FlickNotice(
              sentence: _message(snapshot.error!),
              glyph: LedgerGlyph.source,
              actions: [
                FlickButton(
                  'Retry',
                  kind: FlickButtonKind.primary,
                  notice: true,
                  onPressed: () => setState(
                    () => _episodes = widget.anime.episodes(widget.card.id),
                  ),
                ),
              ],
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(FlickTokens.pageGutter),
            child: Text('Finding episodes…'),
          );
        }
        final episodes = snapshot.data!;
        if (episodes.isEmpty) {
          return const SingleChildScrollView(child: Center(child: Text('No episodes available.')));
        }
        return ListenableBuilder(listenable: history, builder: (context, _) => ListView.builder(
          itemCount: episodes.length,
          itemBuilder: (context, index) {
            final episode = episodes[index];
            final id = 'anilist:${widget.card.id}:${episode.number}';
            final watched = history.isWatched('anime', id);
            final started = history.position('anime', id) > Duration.zero;
            return _LedgerRow(
              key: ValueKey(id),
              outline: true,
              leading: Text('${episode.number}', style: FlickText.metadata),
              title: Text(episode.title, style: FlickText.cardTitle),
              subtitle: _failed == id
                  ? Semantics(liveRegion: true, child: Text("Couldn't save that. Try the eye again.",
                      style: FlickText.metadata.copyWith(color: FlickTokens.danger)))
                  : started ? const Text('In progress', style: FlickText.metadata) : watched ? const Text('Watched', style: FlickText.metadata) : null,
              trailing: WatchedToggle(watched: watched,
                label: 'Mark episode ${episode.number} ${watched ? 'unwatched' : 'watched'}',
                onPressed: () => _toggle(id, watched)),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AnimeSourcesScreen(
                    card: widget.card,
                    episode: episode,
                    anime: widget.anime,
                    cancel: widget.cancel,
                  ),
                ),
              ),
            );
          },
        ));
      },
    )),
  );
}

class AnimeSourcesScreen extends StatefulWidget {
  const AnimeSourcesScreen({
    required this.card,
    required this.episode,
    required this.anime,
    required this.cancel,
    super.key,
  });
  final AnimeCard card;
  final AnimeEpisode episode;
  final Anime anime;
  final VoidCallback cancel;
  @override
  State<AnimeSourcesScreen> createState() => _AnimeSourcesScreenState();
}

class _AnimeSourcesScreenState extends State<AnimeSourcesScreen> {
  AnimeResolution? _result;
  String _language = 'sub';
  String? _provider, _error, _notice;
  bool _busy = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    ++_generation;
    widget.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await widget.anime.resolve(widget.episode);
      if (!mounted || token != _generation) return;
      setState(() {
        _result = result;
        final available = result.variants.where((v) => v.language == _language);
        if (!available.any((v) => v.provider == _provider)) {
          _provider = available.firstOrNull?.provider;
        }
      });
    } catch (e) {
      if (mounted && token == _generation) setState(() => _error = _message(e));
    } finally {
      if (mounted && token == _generation) setState(() => _busy = false);
    }
  }

  void _choose({String? language, String? provider}) {
    ++_generation;
    widget.cancel();
    setState(() {
      _busy = false;
      _error = null;
      _notice = null;
      if (language != null) {
        _language = language;
        _provider = _result?.variants
            .where((v) => v.language == language)
            .firstOrNull
            ?.provider;
      } else {
        _provider = provider;
      }
    });
  }

  Future<void> _act(
    AnimeVariant variant,
    AnimeLink link, {
    String? copy,
    bool download = false,
  }) async {
    final Playback playback = (
      title: widget.card.title, subtitle: widget.episode.title, logo: null,
      poster: widget.card.poster, type: 'anime',
      videoId: 'anilist:${widget.card.id}:${widget.episode.number}',
      season: null, episode: widget.episode.number, scope: null, meta: null,
    );
    final token = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      bool? over = false;
      if (copy == null) {
        over = await chooseStartOver(context, playback);
        if (!mounted || token != _generation || over == null) return;
      }
      final result = await widget.anime.resolve(widget.episode);
      if (!mounted || token != _generation) return;
      final fresh = result.variants
          .where(
            (v) =>
                v.provider == variant.provider &&
                v.language == variant.language,
          )
          .firstOrNull;
      final target = (download ? fresh?.downloads : fresh?.streams)
          ?.where(
            (s) =>
                s.server == link.server &&
                s.quality == link.quality &&
                s.kind == link.kind,
          )
          .singleOrNull;
      if (fresh == null || target == null) {
        throw const AnimeException(AnimeError.unavailable);
      }
      setState(() => _result = result);
      if (copy != null) {
        await Clipboard.setData(
          ClipboardData(
            text: copy == 'headers'
                ? jsonEncode({'url': target.url, 'headers': target.headers})
                : target.url,
          ),
        );
        if (mounted && token == _generation) {
          setState(() => _notice = 'Copied. Links may expire.');
        }
      } else {
        await play(context, animeStream(fresh, target), playback, start: over ? Duration.zero : null,
          source: miruroResumeSource(fresh, target));
      }
    } catch (e) {
      if (mounted && token == _generation) setState(() => _error = _message(e));
    } finally {
      if (mounted && token == _generation) setState(() => _busy = false);
    }
  }

  Widget _links(
    AnimeVariant variant,
    List<AnimeLink> links, {
    bool download = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final link in links)
        DecoratedBox(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${switch (link.kind) {
                    AnimeLinkKind.hls => 'HLS playlist',
                    AnimeLinkKind.file => 'Direct file',
                    AnimeLinkKind.page => 'Download page',
                  }} · ${link.quality ?? 'Quality unknown'}',
                ),
                if (link.server.isNotEmpty)
                  Text(link.server, style: FlickText.metadata),
                Wrap(
                  spacing: 8,
                  children: [
                    if (!download && link.kind != AnimeLinkKind.page)
                      FlickButton(
                        'Play',
                        onPressed: _busy ? null : () => _act(variant, link),
                      ),
                    FlickButton(
                      'Copy URL',
                      kind: FlickButtonKind.quiet,
                      onPressed: _busy
                          ? null
                          : () => _act(
                              variant,
                              link,
                              copy: 'url',
                              download: download,
                            ),
                    ),
                    FlickButton(
                      'Copy URL + headers',
                      kind: FlickButtonKind.quiet,
                      onPressed: _busy
                          ? null
                          : () => _act(
                              variant,
                              link,
                              copy: 'headers',
                              download: download,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final variants =
        _result?.variants.where((v) => v.language == _language).toList() ??
        <AnimeVariant>[];
    final selected = variants.where((v) => v.provider == _provider).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text('Episode ${widget.episode.number} sources')),
      body: FlickRefresh(onRefresh: () async { if (!_busy) await _load(); }, child: ListView(
        padding: const EdgeInsets.all(FlickTokens.pageGutter),
        children: [
          Text(widget.card.title, style: FlickText.railHeading),
          Text(widget.episode.title),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              for (final (value, label) in [
                ('sub', 'Sub'),
                ('ssub', 'Soft sub'),
                ('dub', 'Dub'),
              ])
                FlickChoice(
                  label: Text(label),
                  selected: _language == value,
                  onSelected: (_) => _choose(language: value),
                ),
            ],
          ),
          if (_result != null)
            Wrap(
              spacing: 8,
              children: [
                for (final v in variants)
                  FlickChoice(
                    label: Text(v.provider),
                    selected: v.provider == _provider,
                    onSelected: (_) => _choose(provider: v.provider),
                  ),
              ],
            ),
          if (_busy)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Semantics(
                liveRegion: true,
                label: 'Finding fresh links',
                child: ExcludeSemantics(child: Skeleton(height: 48)),
              ),
            ),
          if (_error != null)
            FlickNotice(
              layout: NoticeLayout.inline,
              glyph: LedgerGlyph.source,
              sentence: _error!,
            ),
          if (_notice != null)
            Semantics(liveRegion: true, child: Text(_notice!)),
          if (!_busy)
            Align(
              alignment: Alignment.centerLeft,
              child: FlickButton(
                'Refresh sources',
                kind: FlickButtonKind.quiet,
                onPressed: _load,
              ),
            ),
          if (_result != null && variants.isEmpty)
            const FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.noStreams, sentence: 'No sources for this language.'),
          if (selected != null) ...[
            if (selected.streams.isEmpty)
              const FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.noStreams, sentence: 'No playable links from this provider.'),
            _links(selected, selected.streams),
            const SizedBox(height: 16),
            const Text('Download links', style: FlickText.railHeading),
            if (selected.downloads.isEmpty)
              const Text('No provider download URL returned.'),
            _links(selected, selected.downloads, download: true),
          ],
        ],
      )),
    );
  }
}

/// A ruled list row: poster or number, title, optional subtitle and trailing control.
class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.outline = false,
    super.key,
  });
  final Widget leading, title;
  final Widget? subtitle, trailing;
  final VoidCallback onTap;
  final bool outline;

  @override
  Widget build(BuildContext context) => FocusFrame(
    outline: outline,
    radius: FlickTokens.controlRadius,
    onActivate: onTap,
    child: Pressable(
      enabled: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))),
          child: Row(children: [
            leading,
            const SizedBox(width: 16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title,
              ?subtitle,
            ])),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ]),
        ),
      ),
    ),
  );
}
