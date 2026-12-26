import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../addons.dart';
import '../history.dart';
import '../kit/cached_image.dart';
import '../kit/focus.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/refresh.dart';
import '../kit/route.dart';
import '../kit/search_field.dart';
import '../kit/sidebar.dart';
import '../state.dart';
import '../suggestions.dart';
import '../theme.dart';
import '../trailers.dart';
import '../widgets.dart';
import 'continue_watching.dart';
import 'companion.dart';
import 'discover.dart' show BrowseScreen, CatalogFeed;
import 'movie_queue.dart';
import 'quick_look.dart';
import 'search_ideas.dart';
import 'title.dart';
import 'watch_now.dart';

typedef PreviewBuilder = Widget Function(Trailer trailer, ValueChanged<String> onEvent);
final homeRouteObserver = RouteObserver<ModalRoute<void>>();

/// The browser stays a separate route, so returning restores every home row.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({this.active = true, this.onAddSources, this.previewBuilder, super.key});
  final bool active;
  final VoidCallback? onAddSources;
  final PreviewBuilder? previewBuilder;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> with WidgetsBindingObserver, RouteAware {
  final _pages = <(String, String, String), Future<List<MetaPreview>>>{};
  final _featured = <(String, String, String), Future<List<MetaPreview>>>{};
  final _scroll = ScrollController();
  final _previewBounds = GlobalKey();
  final _viewportBounds = GlobalKey();
  bool _foreground = true, _covered = false, _visible = true;
  bool _visibilityQueued = false;
  String? _type;
  int _revision = 0;
  Object? _likedFor;
  Future<({String name, List<MetaPreview> items})?>? _liked;
  ModalRoute<void>? _route;
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Home search');
  final _searchAction = FocusNode(debugLabel: 'Home search action');
  Timer? _searchTimer;
  bool _searchOpen = false, _searchHover = false;

  /// The field has been used, not only revealed by the pointer passing over the button, so ideas may replace Home.
  bool _searchUsed = false;

  /// The featured titles are up, so their main button is where a remote starts when nothing is unfinished.
  bool _heroReady = false;
  void _featuredReady(FocusNode watch) {
    setState(() => _heroReady = true);
    // Only from the button the page opened on: a viewer who moved keeps their place. A pointer needs no focus.
    if (context.tv && !device.desktop && _searchAction.hasPrimaryFocus && ContinueWatching.shown(_type).isEmpty) { watch.requestFocus(); }
  }
  bool get _ideas => _searchOpen && _searchUsed && _search.text.trim().isEmpty && _query.isEmpty && SearchIdeas.available;
  String _query = '';

  void _openSearch({bool focus = true}) {
    if (!device.desktop) { _browsePage(null, search: true); return; }
    if (_searchOpen && !focus) return;
    setState(() => _searchOpen = true);
    if (focus) { WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchOpen) _searchFocus.requestFocus();
    }); }
  }

  void _typed(String text) {
    _searchTimer?.cancel();
    if (text.trim().isEmpty) { setState(() => _query = ''); return; }
    setState(() {}); // ideas give way at the first letter
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = text.trim());
    });
  }

  void _submitSearch(String text) {
    _searchTimer?.cancel();
    settings.rememberSearch(text);
    setState(() => _query = text.trim());
  }

  void _closeSearch() {
    _searchTimer?.cancel();
    _search.clear();
    setState(() { _searchOpen = _searchUsed = false; _query = ''; });
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _searchAction.requestFocus(); });
  }

  void _searchExit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchOpen && !_searchHover && !_searchFocus.hasFocus && _search.text.isEmpty && !_ideas) {
        setState(() => _searchOpen = _searchUsed = false);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of<void>(context);
    if (_route != route) {
      homeRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) homeRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() { if (mounted) setState(() => _covered = true); }
  @override
  void didPopNext() { if (mounted) setState(() => _covered = false); }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_visibility);
    addons.addListener(_sourcesChanged);
    _searchFocus.addListener(_searchExit);
    _searchFocus.addListener(() { if (mounted && _searchFocus.hasFocus && !_searchUsed) setState(() => _searchUsed = true); });
  }

  void _sourcesChanged() {
    _pages.clear();
    _featured.clear();
    _likedFor = null;
    _revision++;
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    final loaded = addons.catalogs.where((c) => _pages.containsKey((c.addon.scopeId, c.type, c.id))).toList();
    addons.forget();
    final pages = {for (final c in loaded) (c.addon.scopeId, c.type, c.id): addons.catalog(c).then((items) {
      final seen = <Object>{};
      return items.where((p) => seen.add(previewKey(p))).toList();
    })};
    await Future.wait(pages.values);
    if (!mounted) return;
    setState(() {
      _pages..clear()..addAll(pages);
      _featured.clear();
      _revision++;
    });
  }

  void _visibility() {
    if (_visibilityQueued) return;
    _visibilityQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityQueued = false;
      if (mounted) _measureVisibility();
    });
  }

  void _measureVisibility() {
    final box = _previewBounds.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final y = box.localToGlobal(Offset.zero).dy;
    final viewport = _viewportBounds.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    final top = viewport.localToGlobal(Offset.zero).dy;
    final visible = y + box.size.height > top && y < top + viewport.size.height;
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() => _foreground = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    homeRouteObserver.unsubscribe(this);
    addons.removeListener(_sourcesChanged);
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    _searchTimer?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _searchAction.dispose();
    super.dispose();
  }

  Future<List<MetaPreview>> _page(Catalog catalog) => _pages.putIfAbsent(
    (catalog.addon.scopeId, catalog.type, catalog.id), () => addons.catalog(catalog).then((items) {
      final seen = <Object>{};
      return items.where((p) => seen.add(previewKey(p))).toList();
    }));

  Future<void> _open(Widget page) async {
    setState(() => _covered = true);
    try {
      await (page is TitleScreen ? openTitlePage(context, page)
        : Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page)));
    } finally {
      if (mounted) setState(() => _covered = false);
    }
  }

  /// Poster taps: Quick Look first, then this page's own Watch Now / Title routes for the title the card ended on.
  Future<void> _peek(MetaPreview p) async {
    setState(() => _covered = true);
    QuickLookResult? result;
    try {
      result = await openQuickLook(context, p);
    } finally {
      if (mounted) setState(() => _covered = false);
    }
    if (result == null || !mounted) return;
    if (result.action == QuickLookAction.play) { await _watch(result.title); } else { await _open(TitleScreen(result.title)); }
  }

  Future<void> _watch(MetaPreview p) async {
    setState(() => _covered = true);
    try {
      await Navigator.push(context, EpisodeRoute<void>(next: true, crossfade: true, builder: (_) => WatchNowScreen(p)));
    } finally {
      // Still covered if Watch Now left the next episode's stream list above this page; didPopNext uncovers it.
      if (mounted) setState(() => _covered = ModalRoute.of(context)?.isCurrent != true);
    }
  }

  void _browse([Catalog? catalog]) => _browsePage(catalog);

  void _browsePage(Catalog? catalog, {String? genre, bool search = false, bool myList = false}) => _open(_BrowsePage(catalog: catalog, genre: genre, search: search, myList: myList,
    onAddSources: widget.onAddSources == null ? null : () {
      Navigator.of(context).pop();
      widget.onAddSources!();
    }));

  Future<void> _queue() async {
    if (context.tv) { return _open(const MovieQueueScreen()); }
    setState(() => _covered = true);
    try {
      await showPlaybackSidebar<void>(context, (_) => const MovieQueueScreen());
    } finally {
      if (mounted) setState(() => _covered = false);
    }
  }

  void _filter(String? type) {
    setState(() { _type = type; _visible = true; });
  }

  Widget _header(BuildContext context) {
    final pills = SingleChildScrollView(scrollDirection: Axis.horizontal,
      padding: context.tv ? const EdgeInsets.all(8) : const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        for (final (label, type) in <(String, String?)>[('Home', null), ('Movies', 'movie'), ('Shows', 'series')])
          Padding(padding: const EdgeInsets.only(right: 8), child: HomeAction(label, null,
            () => _filter(type), selected: _type == type, pill: true)),
      ]));
    final search = HomeAction('Browse / Search', Icons.search, _openSearch, compact: true, focusNode: _searchAction);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        // The rail carries the mark on TV and Windows, so their pills take its place.
        if (context.tv) ...[
          if (_query.isEmpty) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: pills),
          if (!_searchOpen) const Spacer(),
        ] else ...[
          const ExcludeSemantics(child: FlickMark(size: 32)), const SizedBox(width: 8),
          Expanded(child: Text('Flick', style: FlickText.pageTitle)),
        ],
        if (_searchOpen) Expanded(child: FlickSearchField(controller: _search, focusNode: _searchFocus,
          compact: context.tv, showClear: !context.tv,
          onChanged: _typed, onSubmitted: _submitSearch,
          trailing: FlickButton.icon(Icons.close, label: 'Close search', tooltip: 'Close search', onPressed: _closeSearch),
        )),
        if (!context.tv) const CompanionButton(),
        MouseRegion(onEnter: device.desktop ? (_) => _openSearch(focus: false) : null,
          // TV opens on the first unfinished title, else on Watch Now, and here until either is up.
          child: InitialFocus(enabled: ContinueWatching.shown(_type).isEmpty && !_heroReady, child: search)),
        const SizedBox(width: 8),
        HomeAction('Playback queue', Icons.playlist_play, _queue, compact: true),
      ]),
      if (!context.tv) pills,
      const SizedBox(height: 8),
    ]);
  }

  List<MetaPreview> _ofType(List<MetaPreview> items) => _type == null ? items : [for (final p in items) if (p.type == _type) p];

  /// Recommendations follow the newest likes, and are asked for again only when those or the sources change.
  Widget _likedRow() {
    final likes = saved.likesLatestFirst.take(3).toList();
    if (likes.isEmpty) return const SizedBox.shrink();
    final key = Object.hashAll(likes);
    if (key != _likedFor) {
      _likedFor = key;
      _liked = becauseYouLiked(saved, addons, history);
    }
    return FutureBuilder(future: _liked, builder: (context, snapshot) {
      // A new like keeps the last row up until its own answer is here.
      final liked = snapshot.data;
      if (liked == null) { return snapshot.connectionState == ConnectionState.done ? const SizedBox.shrink() : const _LoadingRow(null); }
      final items = _ofType(liked.items);
      return items.isEmpty ? const SizedBox.shrink() : HomeRow(label: 'Because you liked ${liked.name}', items: items, onOpen: _peek);
    });
  }

  Future<List<MetaPreview>> _feature(Catalog catalog) => _featured.putIfAbsent(
    (catalog.addon.scopeId, catalog.type, catalog.id), () => _page(catalog).then((items) {
      final picks = [...items]..shuffle(Random());
      return picks.take(5).toList();
    }));

  @override
  Widget build(BuildContext context) {
    final catalogs = addons.catalogs.where((c) => c.type == 'movie' || c.type == 'series').toList();
    Catalog? popular(String type) => catalogs.where((c) => c.addon.bundled && c.id == 'top' && c.type == type).firstOrNull;
    final movies = popular('movie'), series = popular('series');
    final featured = _type == 'series' ? series : movies;
    final rows = [?movies, ?series,
      ...catalogs.where((c) => c != movies && c != series)].where((c) => _type == null || c.type == _type).toList();
    final inset = EdgeInsets.fromLTRB(context.tv ? FlickTv.gridPad : FlickTokens.pageGutter,
      context.tv ? FlickTv.insetV : 8, context.tv ? FlickTv.insetH : FlickTokens.pageGutter, 0);
    return SafeArea(bottom: false, child: Actions(actions: {
      if (_searchOpen) DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) { _closeSearch(); return true; }),
    }, child: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: Column(children: [
        if (_searchOpen) MouseRegion(onEnter: (_) => _searchHover = true,
          onExit: (_) { _searchHover = false; _searchExit(); },
          // Where the scrolling header was, so the button that opened it stays under the pointer.
          child: Padding(padding: inset, child: _header(context))),
        Expanded(key: const ValueKey('home-content'), child: Stack(children: [
        Offstage(offstage: _searchOpen && _query.isNotEmpty || _ideas, child: FlickRefresh(onRefresh: _refresh,
        child: ListenableBuilder(listenable: Listenable.merge([saved, history]), builder: (context, _) => ListView.builder(
        key: _viewportBounds,
        controller: _scroll,
        // The phone's rows run to the screen's edges; what is not a row keeps the gutter itself.
        padding: inset.copyWith(left: context.tv ? null : 0, right: context.tv ? null : 0,
          top: _searchOpen ? 0 : null, bottom: FlickTokens.sectionGap),
        itemCount: 6 + rows.length,
        itemBuilder: (context, index) {
          if (index == 0) { return _searchOpen ? const SizedBox.shrink()
            : Padding(padding: EdgeInsets.symmetric(horizontal: context.tv ? 0 : FlickTokens.pageGutter), child: _header(context)); }
          if (index == 1) return ContinueWatching(home: true, type: _type);
          if (index == 2) { return Padding(padding: EdgeInsets.symmetric(horizontal: HomeRow.gutter(context)), child: featured == null
            ? FlickNotice(glyph: LedgerGlyph.empty, live: false,
                sentence: 'Add a ${_type == 'series' ? 'series' : 'movie'} catalog to discover featured titles.',
                actions: [FlickButton('Add a source', kind: FlickButtonKind.primary, notice: true,
                  onPressed: widget.onAddSources ?? () => Navigator.pushNamed(context, '/sources'))])
            : FeaturedTitles(key: ValueKey(_feature(featured)), candidates: _feature(featured),
                active: widget.active && _foreground && !_covered && !_searchOpen && _visible,
                autoplay: settings.autoplayPreviews && trailerPreviews, previewBuilder: widget.previewBuilder, previewKey: _previewBounds,
                onOpen: (p) => _open(TitleScreen(p, art: true)), onWatch: _watch, onRetry: _sourcesChanged, onReady: _featuredReady,
                first: ContinueWatching.shown(_type).isEmpty)); }
          if (index == 3) return WatchAgain(type: _type, onOpen: _open, onPeek: _peek);
          if (index == 4) {
            final myList = _ofType(saved.myList);
            if (myList.isEmpty) return const SizedBox.shrink();
            return HomeRow(label: 'My List', items: myList, onOpen: _peek, onAll: () => _browsePage(null, myList: true));
          }
          if (index == 5) return _likedRow();
          final c = rows[index - 6];
          return _CatalogRow(key: ValueKey((_revision, c.addon.scopeId, c.type, c.id)),
            label: c == movies ? 'Popular Movies' : c == series ? 'Popular Series' : '${c.name} · ${c.addon.name}',
            load: () => _page(c),
            retry: () { _pages.remove((c.addon.scopeId, c.type, c.id)); },
            onOpen: _peek,
            onAll: () => _browse(c));
        },
      )))),
      if (_ideas) SingleChildScrollView(
        padding: EdgeInsets.only(top: 12, right: FlickTv.insetH),
        child: SearchIdeas(field: _searchFocus, onChanged: () => setState(() {}),
          onSearch: (q) {
            _search.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
            _submitSearch(q);
            _searchFocus.requestFocus();
          },
          onGenre: (catalog, genre) { _closeSearch(); _browsePage(catalog, genre: genre); })),
      if (_searchOpen && _query.isNotEmpty) CatalogFeed.search(
          addons.catalogs.where((c) => c.searchable).toList(), query: _query,
          onClear: () { _search.clear(); _typed(''); }, onAddSources: widget.onAddSources,
          key: ValueKey((_query, Object.hashAll(addons.catalogs.where((c) => c.searchable)
            .map((c) => (c.addon.scopeId, c.type, c.id)))))),
      ])),
      ]),
    )));
  }
}

/// Completed titles use the same poster rail and navigation as the other personal rows.
class WatchAgain extends StatelessWidget {
  const WatchAgain({required this.onOpen, this.onPeek, this.type, super.key});
  final String? type;
  final ValueChanged<Widget> onOpen;
  /// Opens Quick Look for titles with a Title page; without it they open the Title page directly.
  final ValueChanged<MetaPreview>? onPeek;

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: history, builder: (context, _) {
    final titles = <Object, WatchedTitle>{};
    final items = <MetaPreview>[];
    for (final title in history.watchAgain) {
      if (type != null && (type == 'movie') != (title.type == 'movie')) continue;
      final parts = title.videoId.split(':');
      final id = title.scope?.titleId ?? (title.type == 'movie' ? title.videoId
        : parts.first == 'kitsu' || parts.first == 'anilist' ? parts.take(2).join(':') : parts.first);
      final MetaPreview preview = (id: id, type: title.type, name: title.title, poster: title.poster,
        scope: title.scope, releaseInfo: null);
      if (titles.containsKey(previewKey(preview))) continue;
      titles[previewKey(preview)] = title;
      items.add(preview);
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return HomeRow(label: 'Watch Again', items: items, onOpen: (preview) {
      final title = titles[previewKey(preview)]!;
      final anilist = preview.scope == null && preview.id.startsWith('anilist:');
      if (!anilist && onPeek != null) return onPeek!(preview);
      onOpen(anilist
        ? WatchSourcesScreen(WatchProgress(type: title.type, videoId: title.videoId, title: title.title,
            poster: title.poster, position: Duration.zero, duration: Duration.zero))
        : TitleScreen(preview));
    });
  });
}

class _BrowsePage extends StatefulWidget {
  const _BrowsePage({this.onAddSources, this.catalog, this.genre, this.search = false, this.myList = false});
  final bool search, myList;
  final String? genre;
  final VoidCallback? onAddSources;
  final Catalog? catalog;
  @override
  State<_BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<_BrowsePage> {
  final _scope = FocusScopeNode(debugLabel: 'Browse');
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && context.tv) enterScope(_scope); });
  }
  @override
  void dispose() { _scope.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !context.tv,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      final focus = primaryFocus?.context;
      if (focus == null || Actions.maybeInvoke(focus, const DismissIntent()) != true) Navigator.pop(context);
    },
    child: Scaffold(appBar: context.tv ? null : AppBar(title: const Text('Browse')),
      body: FocusScope(node: _scope, child: BrowseScreen(onAddSources: widget.onAddSources, initialCatalog: widget.catalog, initialGenre: widget.genre, initialSearch: widget.search, initialMyList: widget.myList))),
  );
}

class HomeAction extends StatelessWidget {
  const HomeAction(this.label, this.icon, this.onTap, {this.compact = false, this.selected = false, this.link = false, this.pill = false, this.primary = false, this.focusNode, this.spoken, super.key});
  final FocusNode? focusNode;
  final String label;

  /// What a screen reader says when [label] needs its surroundings to make sense.
  final String? spoken;
  final IconData? icon;
  final VoidCallback onTap;
  final bool compact;
  final bool selected, link, pill, primary;

  @override
  Widget build(BuildContext context) {
    final iconOnly = compact || (context.tv && icon != null && !primary && !pill);
    final colour = primary ? FlickTokens.onAccent : pill ? (selected ? FlickTokens.textPrimary : FlickTokens.textSecondary) : FlickTokens.textPrimary;
    final content = IconTheme(data: IconThemeData(color: colour, size: context.tv ? 20 : 24), child: iconOnly
      ? SizedBox.square(dimension: device.desktop ? 32 : FlickTokens.minTouchTarget, child: Icon(icon))
      : ConstrainedBox(constraints: BoxConstraints(minWidth: pill ? FlickTokens.minTouchTarget : 0,
          minHeight: pill ? 32 : FlickTokens.minTouchTarget),
        child: Padding(padding: EdgeInsets.symmetric(horizontal: link ? 8 : pill ? 10 : 12, vertical: pill ? 4 : 8),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (!link && icon != null) ...[Icon(icon), const SizedBox(width: 8)],
            // The slash's room is kept, so a pill never changes width; without it, the label sits in the middle.
            if (pill) if (selected) ...[const SlashMarker(), const SizedBox(width: 8)] else const HalfSlash(),
            Flexible(child: Text(label, style: (context.tv ? FlickTv.meta : pill ? FlickText.metadata : FlickText.button)
              
              .copyWith(color: colour))),
            if (pill && !selected) const HalfSlash(),
            if (link) ...[const SizedBox(width: 8), Icon(icon, size: 20, color: FlickTokens.accent)],
          ]))));
    final background = primary ? FlickTokens.accent : pill ? (selected ? FlickTokens.surface2 : FlickTokens.surface1) : link ? FlickTokens.background : iconOnly ? FlickTokens.surface1.withValues(alpha: 0) : FlickTokens.surface2;
    final radius = BorderRadius.circular(pill ? FlickTokens.modalRadius : primary ? FlickTokens.buttonRadius : FlickTokens.controlRadius);
    final surface = DecoratedBox(decoration: BoxDecoration(color: background, borderRadius: radius), child: content);
    final target = pill ? Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: surface)
      : device.desktop && iconOnly ? Padding(padding: const EdgeInsets.all(8), child: surface) : surface;
    final control = FlickTooltip(message: label, child: MergeSemantics(child: Semantics(selected: pill ? selected : selected ? true : null, child: context.tv || iconOnly ? RevealArea(
      child: FocusFrame.button(focusNode: focusNode, iconOnly: iconOnly, semanticLabel: spoken ?? label, onActivate: onTap, child: ExcludeSemantics(child: target)))  // stock:allow chip
      : Semantics(button: true, label: iconOnly || spoken != null ? spoken ?? label : null, onTap: iconOnly || spoken != null ? onTap : null,
          excludeSemantics: iconOnly || spoken != null, child: Material(color: pill ? background.withValues(alpha: 0) : background,
          borderRadius: radius,
          child: FocusFrame.button(compact: false, radius: pill ? FlickTokens.modalRadius : FlickTokens.controlRadius,  // stock:allow chip
              onActivate: onTap, child: pill ? target : content))))));
    return context.tv && iconOnly ? Align(alignment: AlignmentDirectional.centerStart,
      widthFactor: 1, heightFactor: 1, child: control) : control;
  }
}

class _CatalogRow extends StatefulWidget {
  const _CatalogRow({required this.label, required this.load, required this.retry,
    required this.onOpen, required this.onAll, super.key});
  final String label;
  final Future<List<MetaPreview>> Function() load;
  final VoidCallback retry, onAll;
  final ValueChanged<MetaPreview> onOpen;
  @override
  State<_CatalogRow> createState() => _CatalogRowState();
}

class _CatalogRowState extends State<_CatalogRow> {
  late Future<List<MetaPreview>> _items = widget.load();
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MetaPreview>>(future: _items, builder: (context, snapshot) {
      if (snapshot.hasData) { return HomeRow(label: widget.label, items: snapshot.data!.take(20).toList(),
        onOpen: widget.onOpen, onAll: widget.onAll); }
      return _LoadingRow(widget.label, error: snapshot.hasError ? FlickNotice(glyph: LedgerGlyph.source, layout: NoticeLayout.inline, live: false,
        sentence: "Couldn't load this row", actions: [FlickButton('Retry', notice: true, semanticsLabel: 'Retry ${widget.label}', onPressed: () {
          widget.retry(); setState(() { _items = widget.load(); });
        })]) : null);
    });
  }
}

/// A row's heading over posters still to come, or over what went wrong.
class _LoadingRow extends StatelessWidget {
  const _LoadingRow(this.label, {this.error});

  /// Null while even the heading is still to come.
  final String? label;
  final Widget? error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: HomeRow.section(context),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(constraints: const BoxConstraints(minHeight: HomeRow.headingHeight), alignment: AlignmentDirectional.centerStart,
        padding: EdgeInsets.symmetric(horizontal: HomeRow.gutter(context)),
        child: label == null ? const Skeleton(width: 180, height: 18, radius: FlickTokens.grid)
          : Semantics(header: true, child: Text(label!, style: context.tv ? FlickHome.heading : FlickText.railHeading))),
      // As wide as the featured titles' own notice above it.
      if (error != null) Padding(padding: EdgeInsets.symmetric(horizontal: HomeRow.gutter(context)),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600), child: error!))
      else SizedBox(height: HomeRow.height(context), child: ListView.separated(
        scrollDirection: Axis.horizontal, physics: const NeverScrollableScrollPhysics(),
        padding: HomeRow.inner(context),
        itemCount: 6, separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (context, _) => Align(alignment: Alignment.topLeft, child: Skeleton(
          width: HomeRow.tile(context), height: HomeRow.tile(context) * 1.5, radius: FlickTokens.artworkRadius)))),
    ]));
}

class HomeRow extends StatelessWidget {
  const HomeRow({required this.label, required this.items, required this.onOpen,
    this.onAll, super.key});
  final String label;
  final List<MetaPreview> items;
  final ValueChanged<MetaPreview> onOpen;
  final VoidCallback? onAll;

  /// Poster width and the row's height, shared with the loading row so nothing moves when titles arrive.
  static double tile(BuildContext context) => context.tv ? 156.0 : 100.0;
  /// TV's focus outline needs room at the row's ends; the phone's rows start at the page gutter and run off the screen.
  static double gutter(BuildContext context) => context.tv ? 8.0 : FlickTokens.pageGutter;
  /// Room around a whole row, and inside it around the posters. On the phone the two come to the section gap.
  static EdgeInsets section(BuildContext context) => EdgeInsets.symmetric(vertical: context.tv ? FlickTokens.sectionGap / 2 : 0);
  static EdgeInsets inner(BuildContext context) =>
    EdgeInsets.fromLTRB(gutter(context), context.tv ? 12 : 4, gutter(context), context.tv ? 12 : 16);
  /// The same with or without See all, so every row's posters start at one distance.
  static const headingHeight = FlickTokens.minTouchTarget;
  static TextStyle caption(BuildContext context) => context.tv ? FlickTv.meta : FlickText.metadata;
  static double height(BuildContext context, {int lines = 2}) {
    final style = caption(context);
    return tile(context) * 1.5 + 8 + inner(context).vertical +
      (MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height! * lines).ceilToDouble();
  }

  /// A second line is kept only for a row with a name that needs it.
  int _lines(BuildContext context) {
    final painter = TextPainter(textScaler: MediaQuery.textScalerOf(context), textDirection: Directionality.of(context), maxLines: 1);
    final style = DefaultTextStyle.of(context).style.merge(caption(context));
    final wraps = items.any((p) {
      painter..text = TextSpan(text: p.name, style: style)..layout(maxWidth: tile(context));
      return painter.didExceedMaxLines;
    });
    painter.dispose();
    return wraps ? 2 : 1;
  }

  @override
  Widget build(BuildContext context) {
    final width = tile(context);
    return Padding(padding: section(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ConstrainedBox(constraints: const BoxConstraints(minHeight: headingHeight), child: Row(children: [
          Expanded(child: Padding(padding: EdgeInsets.only(left: gutter(context)),
            child: Semantics(header: true, child: Text(label, style: context.tv ? FlickHome.heading : FlickText.railHeading)))),
          if (onAll != null) ...[const SizedBox(width: 8), HomeAction('See all', Icons.arrow_forward, onAll!, link: true, spoken: 'See all, $label'),
            // The link's own 8 is the rest of the gutter.
            if (!context.tv) const SizedBox(width: FlickTokens.pageGutter - 8)],
        ])),
        if (items.isEmpty) Padding(padding: EdgeInsets.symmetric(horizontal: gutter(context)),
          child: const FlickNotice(glyph: LedgerGlyph.empty, layout: NoticeLayout.inline, live: false, sentence: 'No titles listed yet.'))
        else SizedBox(height: height(context, lines: _lines(context)), child: ListView.builder(
          key: PageStorageKey(label), scrollDirection: Axis.horizontal,
          padding: inner(context),
          itemCount: items.length, itemExtent: width + 16,
          itemBuilder: (context, i) {
            final p = items[i];
            final content = SizedBox(width: width, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                child: SizedBox(width: width, height: width * 1.5,
                  child: p.poster == null ? const Skeleton() : NetImage(p.poster!))),
              const SizedBox(height: 8),
              Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: caption(context)),
            ]));
            return Align(alignment: Alignment.topLeft, child: context.tv ? RevealArea(child: FocusFrame.button(outline: true, compact: false, semanticLabel: p.name,  // stock:allow card
              onActivate: () => onOpen(p), child: content)) : Semantics(button: true,
                child: PosterPress(onTap: () => onOpen(p), onDown: () => prefetchTitle(p), child: content)));
          },
        )),
      ]));
  }
}

/// The featured title before it is known: a logo, two lines and the main button, where they will be.
class _HeroSkeleton extends StatelessWidget {
  const _HeroSkeleton(this.height);
  final double height;

  @override
  Widget build(BuildContext context) {
    Widget bar(double width, double height) => Container(width: width, height: height, decoration: BoxDecoration(
      color: FlickTokens.surface2, borderRadius: BorderRadius.circular(FlickTokens.grid)));
    return Container(height: height, alignment: Alignment.bottomLeft, padding: EdgeInsets.all(context.tv ? 24 : 16),
      decoration: BoxDecoration(color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.artworkRadius)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        bar(160, 32), const SizedBox(height: 12), bar(context.tv ? 420 : 264, 14), const SizedBox(height: 6),
        bar(context.tv ? 300 : 200, 14), const SizedBox(height: 12), bar(160, FlickTokens.minTouchTarget),
      ]));
  }
}

class FeaturedTitles extends StatefulWidget {
  const FeaturedTitles({required this.candidates, required this.active, required this.autoplay,
    required this.onOpen, required this.onWatch, required this.onRetry, this.onReady, this.first = false, this.previewBuilder, this.previewKey, super.key});
  final Future<List<MetaPreview>> candidates;
  final bool active, autoplay;
  final ValueChanged<MetaPreview> onOpen, onWatch;
  final VoidCallback onRetry;

  /// Told once there is a title to watch, with the main button's focus.
  final ValueChanged<FocusNode>? onReady;

  /// Nothing comes before this on the page, so a remote starts on its main button.
  final bool first;
  final PreviewBuilder? previewBuilder;
  final GlobalKey? previewKey;
  @override
  State<FeaturedTitles> createState() => _FeaturedTitlesState();
}

class _FeaturedTitlesState extends State<FeaturedTitles> with AutomaticKeepAliveClientMixin {
  List<MetaPreview>? _picks;
  final _details = <Object, Meta>{};
  Timer? _timer;
  int _index = 0;
  bool _failed = false, _previewFailed = false, _playing = false, _paused = false, _reduce = false, _reader = false;
  bool _focused = false, _hovered = false, _pressed = false;
  String? _notice;
  static const _phoneHero = 280.0;
  final _watch = FocusNode(debugLabel: 'Watch Now');
  Timer? _turn;
  // Never under a screen reader: the title would change while it is being read.
  bool get _running => widget.active && !_reduce && !_reader && !_paused && !_focused && !_hovered && !_pressed;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final seen = <Object>{};
      final list = (await widget.candidates).where((p) => seen.add(previewKey(p))).toList();
      if (!mounted) return;
      setState(() => _picks = list.take(5).toList());
      _schedule();
      if (_picks!.isNotEmpty) { WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) widget.onReady?.call(_watch); }); }
      for (final p in _picks!) {
        unawaited(_detail(p));
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _detail(MetaPreview p) async {
    try {
      final meta = await addons.scopedMeta(p.type, p.id, p.scope);
      if (mounted) {
        setState(() => _details[previewKey(p)] = meta);
        _warm(p);
      }
    } catch (_) { /* Artwork and title navigation remain available without metadata. */ }
  }

  void _schedule() {
    _timer?.cancel();
    if (!_running || (_picks?.length ?? 0) < 2 || _playing) return;
    _timer = Timer(const Duration(seconds: 10), () => _next(1));
  }

  /// A title's artwork and logo, decoded before its turn so the change is a crossfade and not a blank.
  List<CachedImage> _pictures(MetaPreview p) {
    final meta = _details[previewKey(p)];
    return [for (final url in [meta?.background ?? p.poster, meta?.logo]) if (url != null) CachedImage(url)];
  }

  final _warmed = <CachedImage>{};
  Future<void> _warm(MetaPreview p) => Future.wait([for (final image in _pictures(p))
    if (!_warmed.contains(image)) precacheImage(image, context, onError: (_, _) {}).then((_) { _warmed.add(image); })]);

  void _next(int direction) => _go(_wanted + direction);

  /// Where the last press asked to go, which may still be waiting for its picture.
  int? _pending;
  int get _wanted => _pending ?? _index;

  void _go(int index) {
    if ((_picks?.length ?? 0) < 2) return;
    index %= _picks!.length;
    _turn?.cancel();
    final p = _picks![index];
    if (_pictures(p).every(_warmed.contains)) return _show(index);
    _pending = index;
    // A slow picture holds the press this long at most, then fades in when it can.
    _turn = Timer(const Duration(milliseconds: 300), () => _show(index));
    _warm(p).then((_) { if (mounted && _pending == index) _show(index); });
  }

  void _show(int index) {
    _turn?.cancel();
    _pending = null;
    setState(() {
      _index = index;
      _previewFailed = false;
      _playing = false;
      _notice = null;
    });
    _schedule();
  }

  void _event(String event) {
    if (event == 'ended') {
      _playing = false;
      if (_running) _next(1);
    } else if (event == 'error' || event == 'blocked') {
      setState(() { _previewFailed = true; _playing = false; });
      _schedule();
    } else if (event == 'playing') {
      _playing = true;
      _timer?.cancel();
    } else if (event == 'paused') {
      _playing = false;
      setState(() => _paused = true);
      _timer?.cancel();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    _reader = MediaQuery.accessibleNavigationOf(context);
    _schedule();
  }

  @override
  void didUpdateWidget(covariant FeaturedTitles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active || !widget.autoplay) _playing = false;
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _turn?.cancel();
    _watch.dispose();
    super.dispose();
  }

  Future<void> _save(MetaPreview p) async {
    try {
      await saved.toggleMyList(p);
      if (!device.tv) saved.inMyList(p) ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
      if (mounted) setState(() => _notice = null);
    } catch (_) {
      if (mounted) setState(() => _notice = 'Could not save My List. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final height = context.tv ? FlickHome.heroHeight : _phoneHero;
    if (_failed) { return FlickNotice(glyph: LedgerGlyph.source, live: false, sentence: "Couldn't load featured titles",
      actions: [FlickButton('Retry', kind: FlickButtonKind.primary, notice: true, semanticsLabel: 'Retry featured titles',
        tooltip: 'Retry featured titles', onPressed: widget.onRetry)]); }
    // The carousel's own row included, so nothing below drops when the titles arrive.
    if (_picks == null) { return Padding(padding: const EdgeInsets.only(bottom: 8 + FlickTokens.minTouchTarget), child: _HeroSkeleton(height)); }
    if (_picks!.isEmpty) { return const FlickNotice(glyph: LedgerGlyph.empty, live: false, sentence: 'No featured titles listed yet.'); }
    final p = _picks![_index], meta = _details[previewKey(_picks![_index])];
    final trailer = meta?.trailers.firstOrNull;
    final videoLayout = trailer != null && widget.autoplay && !_reduce && !_previewFailed;
    final preview = videoLayout && widget.active;
    final artwork = meta?.background ?? p.poster;
    return Focus(onFocusChange: (focused) { _focused = focused; _schedule(); },
      child: MouseRegion(onEnter: (_) { _hovered = true; _schedule(); },
        onExit: (_) { _hovered = false; _schedule(); },
        child: Listener(onPointerDown: (_) { _pressed = true; _schedule(); },
          onPointerUp: (_) { _pressed = false; _schedule(); },
          onPointerCancel: (_) { _pressed = false; _schedule(); },
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (videoLayout) ...[
              LayoutBuilder(builder: (context, constraints) => SizedBox(key: widget.previewKey,
                height: max(200.0, min(360.0, constraints.maxWidth * 9 / 16)), width: double.infinity,
                child: preview ? KeyedSubtree(key: ValueKey((previewKey(p), trailer)),
                  child: (widget.previewBuilder ?? ((t, event) => TrailerPreview(t, onEvent: event)))(trailer, (event) {
                    if (mounted && widget.active && _picks![_index] == p) _event(event);
                  })) : artwork == null ? const Skeleton() : NetImage(artwork, icon: false))),
              const SizedBox(height: 12),
              _detailsPanel(p, meta),
            ] else GestureDetector(
              onHorizontalDragEnd: context.tv ? null : (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity.abs() > 100) _next(velocity < 0 ? 1 : -1);
              },
              child: ConstrainedBox(constraints: BoxConstraints(minHeight: height),
                child: Stack(key: widget.previewKey, alignment: Alignment.bottomLeft, children: [
                Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                  // One layer, so no hairline of artwork shows around the corners.
                  clipBehavior: Clip.antiAliasWithSaveLayer,
                  child: Stack(fit: StackFit.expand, children: [
                    TitleArt(p, child: AnimatedSwitcher(duration: _fade, layoutBuilder: _stacked, child: KeyedSubtree(key: ValueKey((previewKey(p), artwork)),
                      child: artwork == null ? const Skeleton() : NetImage(artwork, icon: false)))),
                    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                      begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [FlickTokens.background.withValues(alpha: 0.05), FlickTokens.background.withValues(alpha: 0.92), FlickTokens.background],
                      stops: const [0, 0.6, 1]))),
                    if (context.tv) DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                      colors: [FlickTokens.background.withValues(alpha: 0.8), FlickTokens.background.withValues(alpha: 0)],
                      stops: const [0, 1]))),
                  ]))),
                Padding(padding: EdgeInsets.all(context.tv ? 24 : 16), child: _detailsPanel(p, meta)),
              ]))),
            if (_picks!.length > 1) Padding(padding: const EdgeInsets.only(top: 8),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                // The phone swipes; its dots carry the same moves for a tap or a screen reader.
                Expanded(child: !context.tv ? const SizedBox.shrink() : Align(alignment: Alignment.centerLeft,
                  child: HomeAction('Previous', Icons.chevron_left, () => _next(-1), compact: true))),
                _position(),
                Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (context.tv) ...[
                    HomeAction('Next', Icons.chevron_right, () => _next(1), compact: true),
                    const SizedBox(width: 8),
                  ],
                  HomeAction(_paused ? 'Resume rotation' : 'Pause rotation', _paused ? Icons.play_arrow : Icons.pause, () {
                    setState(() => _paused = !_paused); _schedule();
                  }, compact: true),
                ])),
              ])),
            if (_notice != null) Text(_notice!, style: FlickText.body),
          ]),
        ),
      ),
    );
  }

  Duration get _fade => _reduce ? Duration.zero : FlickTokens.artworkFadeDuration;
  static Widget _stacked(Widget? current, List<Widget> previous) =>
    Stack(fit: StackFit.expand, children: [...previous, ?current]);

  Widget _position() => Semantics(container: true, label: 'Featured title', value: '${_picks![_index].name}, ${_index + 1} of ${_picks!.length}',
    customSemanticsActions: context.tv ? null : {
      const CustomSemanticsAction(label: 'Next title'): () => _next(1),
      const CustomSemanticsAction(label: 'Previous title'): () => _next(-1),
    },
    child: ExcludeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < _picks!.length; i++) GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _go(i),
        child: SizedBox(width: context.tv ? 24 : 36, height: FlickTokens.minTouchTarget, child: Center(
          child: i == _index ? const SlashMarker() : Container(width: 6, height: 6,
            decoration: const BoxDecoration(color: FlickTokens.textSecondary, shape: BoxShape.circle))))),
    ])));

  Widget _detailsPanel(MetaPreview p, Meta? meta) {
    final watch = HomeAction('Watch Now', Icons.play_arrow_rounded, () => widget.onWatch(p), primary: true, focusNode: _watch);
    return Align(alignment: Alignment.bottomLeft, child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: context.tv ? FlickHome.synopsisWidth : double.infinity),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // The buttons stay put, so the remote keeps its place while the title changes above them.
        // One title's words leave before the next one's arrive: two synopses on top of each other read as neither.
        AnimatedSwitcher(duration: _fade, switchInCurve: const Interval(.4, 1), switchOutCurve: const Interval(.6, 1),
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.bottomLeft, children: [
            for (final old in previous) ExcludeSemantics(child: old), ?current]),
          child: Column(key: ValueKey(previewKey(p)), crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (meta?.logo != null) ConstrainedBox(constraints: BoxConstraints(maxWidth: context.tv ? FlickHome.logoWidth : 220),
            child: Image(image: CachedImage(meta!.logo!), height: context.tv ? FlickHome.logoHeight : 40, fit: BoxFit.contain, alignment: Alignment.centerLeft,
              semanticLabel: p.name, errorBuilder: (_, _, _) => _title(p.name)))
          else _title(p.name),
          if (meta?.description != null) Padding(padding: const EdgeInsets.only(top: 8),
            child: Text(meta!.description!, style: context.tv ? FlickTv.body : FlickText.body,
              maxLines: 2, overflow: TextOverflow.ellipsis)),
        ])),
        const SizedBox(height: 12),
        Row(children: [
          if (context.tv) InitialFocus(enabled: widget.first && !device.desktop, child: watch) else Expanded(child: watch),
          const SizedBox(width: 8),
          ListenableBuilder(listenable: saved, builder: (_, _) => HomeAction(
            saved.inMyList(p) ? 'Remove from My List' : 'My List',
            saved.inMyList(p) ? Icons.check : Icons.add, () => _save(p), selected: saved.inMyList(p), compact: true)),
          const SizedBox(width: 8),
          HomeAction('More Info', Icons.info_outline, () => widget.onOpen(p), compact: true),
        ]),
      ])));
  }

  Widget _title(String name) => Text(name, style: context.tv ? FlickHome.hero : FlickText.heroTitle,
    maxLines: 2, overflow: TextOverflow.ellipsis);
}
