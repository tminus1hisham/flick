import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/hover_icon.dart';
import '../addons.dart';
import '../history.dart';
import '../kit/focus.dart';
import '../kit/choice.dart';
import '../kit/refresh.dart';
import '../kit/route.dart';
import '../kit/sidebar.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'title.dart';
import 'history.dart';
import 'movie_queue.dart';
import 'continue_watching.dart';
import 'quick_look.dart';
import 'watch_now.dart' show WatchNowScreen;
export 'home.dart' show DiscoverScreen;

(String, String, String) _key(Catalog c) => (c.addon.base, c.type, c.id);
const _favourites = ('', '', 'favourites');

/// D1: addon catalogs as a poster wall, with all-title search by default.
class BrowseScreen extends StatefulWidget {
  const BrowseScreen({this.onAddSources, this.initialCatalog, this.initialSearch = false, super.key});
  final Catalog? initialCatalog;
  final bool initialSearch;

  /// The shell can select its Sources destination without opening another route.
  /// Otherwise the app's named Sources route is used.
  final VoidCallback? onAddSources;

  @override
  State<BrowseScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<BrowseScreen> {
  final _search = TextEditingController();
  final _typeSwitchFocus = FocusNode(debugLabel: 'Discover Movies');
  final _searchActionFocus = FocusNode(debugLabel: 'Discover Search');
  // A one-line field keeps Down and Right for its caret; on TV, Down leaves it towards the results, and Right
  // at the end of the text reaches Close.
  late final _searchFieldFocus = FocusNode(
    debugLabel: 'Discover search field',
    onKeyEvent: (node, event) {
      if (event is KeyUpEvent) return KeyEventResult.ignored;
      final at = _search.selection;
      final atEnd = !at.isValid || at.isCollapsed && at.baseOffset == _search.text.length;
      final direction = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowDown => TraversalDirection.down,
        LogicalKeyboardKey.arrowRight when atEnd => TraversalDirection.right,
        _ => null,
      };
      if (direction == null) return KeyEventResult.ignored;
      node.focusInDirection(direction);
      return KeyEventResult.handled;
    },
  );

  // EditableText owns focus while editing. Its non-focusable ancestor paints
  // the same quiet tint as other controls, including descendant focus.
  final _searchFrameFocus = FocusNode(
    debugLabel: 'Discover search focus',
    canRequestFocus: false,
    skipTraversal: true,
  );
  // The TV header moves between feeds (catalog, search, favourites) without a remount, so the control just
  // used keeps focus.
  final _header = GlobalKey(debugLabel: 'Discover header');
  bool _searchOpen = false;
  String _type = 'movie', _query = '';
  String? _searchType;
  (String, String, String)? _selected;

  @override
  void initState() {
    super.initState();
    if (widget.initialSearch) {
      _searchOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFieldFocus.requestFocus();
      });
    }
    final catalog = widget.initialCatalog;
    if (catalog != null) {
      _type = catalog.type;
      _selected = _key(catalog);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _typeSwitchFocus.dispose();
    _searchActionFocus.dispose();
    _searchFieldFocus.dispose();
    _searchFrameFocus.dispose();
    super.dispose();
  }

  Timer? _debounce;

  /// Typing searches after a pause; an emptied field restores the catalog at once. The feed is keyed by
  /// query, so a superseded search is dropped with its feed.
  void _typed(String v) {
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty) {
      _clear();
    } else {
      setState(() {}); // the clear button
      _debounce = Timer(const Duration(milliseconds: 300), () { if (mounted) setState(() => _query = q); });
    }
  }

  void _submit(String q) {
    _debounce?.cancel();
    setState(() {
      _query = q.trim();
      if (_query.isEmpty) _searchType = null;
    });
  }

  void _clear() {
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _query = '';
      _searchType = null;
    });
  }

  void _pick(VoidCallback change) {
    HapticFeedback.selectionClick();
    setState(change);
  }

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchOpen) _searchFieldFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _debounce?.cancel();
    _searchFieldFocus.unfocus();
    _search.clear();
    setState(() {
      _query = '';
      _searchType = null;
      _searchOpen = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_searchOpen) _searchActionFocus.requestFocus();
    });
  }

  void _addSources() {
    final onAddSources = widget.onAddSources;
    if (onAddSources != null) {
      onAddSources();
    } else {
      Navigator.of(context).pushNamed('/sources');
    }
  }

  void _queue() {
    if (context.tv) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const MovieQueueScreen()));
    } else {
      showPlaybackSidebar<void>(context, (_) => const MovieQueueScreen());
    }
  }

  void _history() => Navigator.push(context, MaterialPageRoute(builder: (_) => HistoryScreen(history)));

  Widget _tvHeader(
    List<Catalog> catalogs,
    Catalog? selected,
    bool hasFavourites,
    bool showFavourites,
  ) => Padding(
        padding: const EdgeInsets.only(top: FlickTv.insetV),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Header rows sit [FlickTv.gridPad] in, like the chips and the grid: lined up, and no ring is clipped.
          // One height open or closed: the 48 dp field replaces the Search action without moving anything below.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad),
            child: SizedBox(height: FlickTokens.minTouchTarget, child: Row(children: [
            Text('Discover', style: FlickTv.page),
            const SizedBox(width: FlickTv.contentGap),
            if (_searchOpen) ...[
              Expanded(
                child: FocusFrame(
                  focusNode: _searchFrameFocus,
                  radius: FlickTokens.controlRadius,
                  onActivate: () {
                    _searchFieldFocus.requestFocus();
                    SystemChannels.textInput.invokeMethod<void>('TextInput.show');
                  },
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFieldFocus,
                    style: FlickTv.body,
                    textInputAction: TextInputAction.search,
                    onChanged: _typed,
                    // Focus stays in the field after a search; Down enters the results.
                    onEditingComplete: () {},
                    onSubmitted: _submit,
                    decoration: InputDecoration(
                      hintText: 'Search titles',
                      hintStyle: FlickTv.body.copyWith(color: FlickTokens.textSecondary),
                      prefixIcon: const Icon(Icons.search),
                      constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      focusedBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(FlickTokens.controlRadius)),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: FlickTv.gridGap),
              // Keyed with the Search action below, so neither frame's element (and state) is reused for the other.
              FocusFrame.button(iconOnly: true,
                key: const ValueKey('search-close'),
                semanticLabel: 'Close search',
                onActivate: _closeSearch,
                child: const SizedBox(
                  width: FlickTokens.minTouchTarget,
                  height: FlickTokens.minTouchTarget,
                  child: Icon(Icons.close),
                ),
              ),
            ] else ...[
              const Spacer(),
              FocusFrame.button(iconOnly: true,
                key: const ValueKey('history-open'),
                semanticLabel: 'Viewing history',
                onActivate: _history,
                child: const SizedBox(width: FlickTokens.minTouchTarget, height: FlickTokens.minTouchTarget,
                  child: Icon(Icons.history)),
              ),
              const SizedBox(width: 8),
              FocusFrame.button(
                key: const ValueKey('search-open'),
                focusNode: _searchActionFocus,
                semanticLabel: 'Search titles',
                onActivate: _openSearch,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.search, size: 22),
                    const SizedBox(width: 8),
                    Text('Search', style: FlickTv.body),
                  ]),
                ),
              ),
              FocusFrame.button(iconOnly: true,
                key: const ValueKey('queue-open'),
                semanticLabel: 'Playback queue',
                onActivate: _queue,
                child: const SizedBox(width: FlickTokens.minTouchTarget, height: FlickTokens.minTouchTarget,
                  child: Icon(Icons.playlist_play)),
              ),
            ],
          ]))),
          // 6: the field's ring clears the switch's track.
          const SizedBox(height: 6),
          // The tab's initial target: entering Discover with nothing remembered lands on Movies.
          // A segmented track, unlike the bare filter chips below: the switch changes what the whole page lists.
          InitialFocus(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: FlickTokens.surface1,
                borderRadius: BorderRadius.circular(FlickTv.segmentRadius),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (type, label) in [if (_query.isNotEmpty) (null, 'All'), ('movie', 'Movies'), ('series', 'Series')])
              TvChoice(
                label,
                key: ValueKey(type),
                segment: true,
                selected: (_query.isNotEmpty ? _searchType : _type) == type,
                focusNode: type == 'movie' ? _typeSwitchFocus : null,
                onActivate: () {
                  if ((_query.isNotEmpty ? _searchType : _type) != type) {
                    _pick(() {
                      if (_query.isNotEmpty) {
                        _searchType = type;
                      } else {
                        _type = type!;
                        _selected = null;
                      }
                    });
                  }
                },
              ),
          ])))),
          const SizedBox(height: 2),
          // A non-lazy row keeps every catalog reachable by directional focus.
          // Its padding leaves room for the outer ring at the viewport edges.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad, vertical: 6),
            child: Row(children: [
              if (hasFavourites) ...[
                TvChoice(
                  'Favourites',
                  icon: Icons.favorite_border,
                  selected: showFavourites,
                  onActivate: () {
                    if (!showFavourites) _pick(() => _selected = _favourites);
                  },
                ),
                const SizedBox(width: 8),
              ],
              for (final c in catalogs) ...[
                if (c != catalogs.first) const SizedBox(width: 8),
                TvChoice(
                  c.name,
                  selected: !showFavourites && c == selected,
                  onActivate: () {
                    if (showFavourites || c != selected) _pick(() => _selected = _key(c));
                  },
                ),
              ],
            ]),
          ),
          if (_query.isEmpty && !showFavourites) const ContinueWatching(),
        ]),
      );

  Widget _buildTv(
    List<Catalog> catalogs,
    Catalog? selected,
    bool hasFavourites,
    bool showFavourites,
    List<MetaPreview> favourites,
    List<Catalog> searchable,
    bool searching,
    bool heroes,
  ) {
    final header = KeyedSubtree(key: _header, child: _tvHeader(catalogs, selected, hasFavourites, showFavourites));
    final Widget body;
    if (searching && searchable.isEmpty) {
      body = TvDiscoverScroll(
        header: header,
        slivers: [
          SliverToBoxAdapter(
            child: TvNotice(
              Icons.search,
              "Your sources can't search these titles.",
              action: 'Clear search',
              onAction: _clear,
            ),
          ),
        ],
      );
    } else if (searching) {
      body = CatalogFeed.search(
        searchable,
        query: _query,
        onClear: _clear,
        tvHeader: header,
        onAddSources: _addSources,
        key: ValueKey(('tv-search', Object.hashAll(searchable.map(_key)), _query)),
      );
    } else if (showFavourites) {
      body = CatalogFeed.saved(
        favourites,
        tvHeader: header,
        onAddSources: _addSources,
        key: ValueKey(('tv-saved', favourites.map((f) => f.id).join(','))),
      );
    } else if (selected == null) {
      body = TvDiscoverScroll(
        header: header,
        slivers: [
          SliverToBoxAdapter(
            child: TvNotice(
              Icons.video_library_outlined,
              'No catalogs for this type yet.',
              action: 'Add sources',
              onAction: _addSources,
            ),
          ),
        ],
      );
    } else {
      body = CatalogFeed(
        selected,
        tvHeader: header,
        onAddSources: _addSources,
        key: ValueKey(('tv-catalog', _key(selected))),
      );
    }

    // Back with search open closes it before the shell's Back contract: the shell invokes DismissIntent first.
    return Actions(
      actions: {
        if (_searchOpen)
          DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) {
            _closeSearch();
            return true;
          }),
      },
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
        child: HeroMode(enabled: heroes, child: body),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([addons, saved]),
        builder: (context, _) {
          final catalogs = addons.catalogs.where((c) => c.type == _type).toList();
          final selected = catalogs.where((c) => _key(c) == _selected).firstOrNull ?? catalogs.firstOrNull;
          final favourites = [for (final f in saved.favourites) if (f.type == _type) f];
          final showFavourites = _selected == _favourites && favourites.isNotEmpty;
          final searchable = addons.catalogs.where((c) => c.searchable &&
              (_searchType == null || c.type == _searchType)).toList();
          final searching = _query.isNotEmpty;
          final heroes = !MediaQuery.disableAnimationsOf(context);
          if (context.tv) {
            return _buildTv(catalogs, selected, favourites.isNotEmpty, showFavourites,
                favourites, searchable, searching, heroes);
          }
          return SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      focusNode: _searchFieldFocus,
                      style: FlickText.body,
                      textInputAction: TextInputAction.search,
                      // Rebuilds for the clear button; an emptied field restores the catalog.
                      onChanged: _typed,
                      onSubmitted: _submit,
                      decoration: InputDecoration(
                        hintText: 'Search titles',
                        prefixIcon: const Icon(Icons.search),
                        constraints: const BoxConstraints(minHeight: 56),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : HoverIcon(child: IconButton(tooltip: 'Clear search', onPressed: _clear, icon: const Icon(Icons.close))),
                      ),
                    ),
                  ),
                  HoverIcon(child: IconButton(tooltip: 'Playback queue', onPressed: _queue, icon: const Icon(Icons.playlist_play))),
                  HoverIcon(child: IconButton(tooltip: 'Viewing history', onPressed: _history, icon: const Icon(Icons.history))),
                ]),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                child: Row(children: [
                  for (final (type, label) in [if (searching) (null, 'All'), ('movie', 'Movies'), ('series', 'Series')])
                    Expanded(
                      key: ValueKey(type),
                      child: _Segment(
                        label,
                        selected: (searching ? _searchType : _type) == type,
                        onTap: () => _pick(() {
                          if (searching) {
                            _searchType = type;
                          } else {
                            _type = type!;
                            _selected = null;
                          }
                        }),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                child: Row(children: [
                  if (favourites.isNotEmpty) ...[
                    FlickChoice(
                      avatar: const Icon(Icons.favorite_rounded),
                      label: const Text('Favourites'),
                      selected: showFavourites,

                      onSelected: (_) {
                        if (!showFavourites) _pick(() => _selected = _favourites);
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final c in catalogs) ...[
                    if (c != catalogs.first) const SizedBox(width: 8),
                    FlickChoice(
                      label: Text(c.name),
                      selected: !showFavourites && c == selected,

                      onSelected: (_) {
                        if (showFavourites || c != selected) _pick(() => _selected = _key(c));
                      },
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 8),
              // The catalog stays mounted under search results so clearing returns to its scroll position.
              if (!searching && !showFavourites) const ContinueWatching(),
              Expanded(
                key: const ValueKey('discover-results'),
                child: IndexedStack(index: searching ? 1 : 0, children: [
                  HeroMode(
                    enabled: heroes && !searching,
                    child: showFavourites
                        // Keyed by the list so unfavouriting on Title shows here on return.
                        ? CatalogFeed.saved(favourites, key: ValueKey(favourites.map((f) => f.id).join(',')))
                        : selected == null
                            ? FlickRefresh(onRefresh: () async { setState(() {}); },
                                child: const CatalogNotice(Icons.video_library_outlined, 'No catalogs for this type yet.'))
                            : CatalogFeed(selected, key: ValueKey(_key(selected))),
                  ),
                  HeroMode(
                    enabled: heroes && searching,
                    child: !searching
                        ? const SizedBox.shrink()
                        : searchable.isEmpty
                            ? FlickRefresh(onRefresh: () async { setState(() {}); },
                                child: CatalogNotice(Icons.search, "Your sources can't search these titles.",
                                  action: 'Clear search', onAction: _clear))
                            : CatalogFeed.search(searchable,
                                query: _query, onClear: _clear,
                                key: ValueKey((Object.hashAll(searchable.map(_key)), _query))),
                  ),
                ]),
              ),
            ]),
          );
        },
      );
}

/// Movies / Series: selected is surface2 with the active-marker underline.
class _Segment extends StatelessWidget {
  const _Segment(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: selected ? FlickTokens.surface2 : FlickTokens.background,
          borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: selected ? null : onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                      width: 3, color: selected ? FlickTokens.activeMarker : FlickTokens.background),
                ),
              ),
              child: Text(label, style: FlickText.button),
            ),
          ),
        ),
      );
}

/// Selection stays distinct from focus: the slash marks selection; the frame
/// supplies the only focus owner, activation action and ring.
class TvChoice extends StatelessWidget {
  const TvChoice(this.label, {
    super.key,
    required this.selected,
    required this.onActivate,
    this.icon,
    this.focusNode,
    this.segment = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onActivate;
  final IconData? icon;
  final FocusNode? focusNode;

  /// A Movies / Series segment: the phone's segmented look, the selected one filled surface2 on the track.
  final bool segment;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: FocusFrame.button(
          focusNode: focusNode,
          onActivate: onActivate,
          radius: segment ? FlickTv.segmentRadius : FlickTokens.controlRadius,
          child: Padding(padding: EdgeInsets.all(device.desktop ? 8 : 0), child: Container(
            constraints: BoxConstraints(minHeight: device.desktop ? 32 : 40),
            decoration: BoxDecoration(
              color: segment && selected ? FlickTokens.surface2 : null,
              // Catalog chips are outlined (the mockup); segments sit on their track instead.
              border: segment ? null : Border.all(color: FlickTokens.outline),
              borderRadius: BorderRadius.circular(FlickTv.segmentRadius),
            ),
            child: Padding(
              padding: device.desktop ? const EdgeInsets.all(6) : const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (selected) ...[
                  const SlashMarker(),
                  const SizedBox(width: 8),
                ],
                if (icon != null) ...[
                  Icon(icon, size: 20, color: FlickTokens.textSecondary),
                  const SizedBox(width: 8),
                ],
                Text(label, style: (device.desktop ? FlickText.button : FlickTv.body).copyWith(
                  color: selected ? FlickTokens.textPrimary : FlickTokens.textSecondary,
                )),
              ]),
            ),
          )),
        ),
      );
}

/// One viewport for header, filters, results and feedback. The shell already
/// places the content's left edge at x 144; only the right inset is added here.
class TvDiscoverScroll extends StatelessWidget {
  const TvDiscoverScroll({
    super.key,
    this.header,
    this.controller,
    required this.slivers,
  });

  final Widget? header;
  final ScrollController? controller;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: FlickTv.insetH),
        child: CustomScrollView(
          controller: controller,
          cacheExtent: MediaQuery.sizeOf(context).height,
          slivers: [
            if (header != null) SliverToBoxAdapter(child: header),
            ...slivers,
            const SliverToBoxAdapter(child: SizedBox(height: FlickTv.insetV)),
          ],
        ),
      );
}

/// One catalog (or one search) paged in as the viewer nears the end.
class CatalogFeed extends StatefulWidget {
  const CatalogFeed(Catalog this.catalog, {
    this.query,
    this.onClear,
    this.tvHeader,
    this.onAddSources,
    super.key,
  }) : saved = null, searchCatalogs = null;

  const CatalogFeed.search(List<Catalog> this.searchCatalogs, {
    required String this.query,
    this.onClear,
    this.tvHeader,
    this.onAddSources,
    super.key,
  }) : catalog = null, saved = null;

  /// The device favourites: one fixed page, no paging.
  const CatalogFeed.saved(List<MetaPreview> this.saved, {
    this.tvHeader,
    this.onAddSources,
    super.key,
  })  : catalog = null,
        searchCatalogs = null,
        query = null,
        onClear = null;
  final Catalog? catalog;
  final List<Catalog>? searchCatalogs;
  final List<MetaPreview>? saved;
  final String? query;
  final VoidCallback? onClear;
  final Widget? tvHeader;
  final VoidCallback? onAddSources;

  @override
  State<CatalogFeed> createState() => _CatalogFeedState();
}

class _CatalogFeedState extends State<CatalogFeed> {
  String _errorMessage(String fallback) => _error is AddonException ? friendlyError(_error!) : fallback;
  final _items = <MetaPreview>[];
  final _ids = <(String, String, ContentScope?)>{};
  final _searchOffsets = <Catalog, int>{};
  final _searchSeen = <Catalog, Set<(String, String, ContentScope?)>>{};
  final _searchDone = <Catalog>{};
  final _searchFailures = <Catalog, Object>{};
  String? _genre;
  int _generation = 0;
  bool _loading = false, _done = false;
  Object? _error;

  Widget _genres() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: context.tv ? FlickTv.gridPad : FlickTokens.pageGutter,
          vertical: 6,
        ),
        child: Row(children: [
          for (final genre in <String?>[null, ...widget.catalog!.genres]) ...[
            if (genre != null) const SizedBox(width: 8),
            if (context.tv)
              TvChoice(
                genre ?? 'All genres',
                selected: _genre == genre,
                onActivate: () => _pickGenre(genre),
              )
            else
              FlickChoice(
                label: Text(genre ?? 'All genres'),
                selected: _genre == genre,

                onSelected: (_) => _pickGenre(genre),
              ),
          ],
        ]),
      );

  void _pickGenre(String? genre) {
    if (_genre == genre) return;
    HapticFeedback.selectionClick();
    setState(() {
      _genre = genre;
      _generation++;
      _items.clear();
      _ids.clear();
      _loading = _done = false;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _more();
  }

  // TV: one focus node per title, so a move can focus an index that was not built yet.
  final _scroll = ScrollController();
  final _focus = <Object, FocusNode>{};
  double _row = 0;

  @override
  void dispose() {
    _scroll.dispose();
    for (final n in _focus.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// Keep vertical moves in the grid; materialize the target row before focusing an unbuilt poster.
  Object? _move(DirectionalFocusIntent intent) {
    final from = primaryFocus;
    if (from == null) return null;
    final down = intent.direction == TraversalDirection.down;
    final index = _items.indexWhere((m) => _focus[previewKey(m)] == from);
    if (index < 0 || !_scroll.hasClients ||
        (!down && intent.direction != TraversalDirection.up) || (!down && index < FlickTv.columns)) {
      from.focusInDirection(intent.direction);
      return null;
    }
    final target = (index + (down ? FlickTv.columns : -FlickTv.columns)).clamp(0, _items.length - 1);
    final rows = target ~/ FlickTv.columns - index ~/ FlickTv.columns;
    if (rows == 0) {
      if (_error != null) from.focusInDirection(intent.direction);
      return null;
    }
    final built = _focus[previewKey(_items[target])];
    if (built?.context != null) {
      tvReveal(built!);
      return null;
    }
    final p = _scroll.position;
    p.jumpTo((p.pixels + rows * (_row + FlickTv.gridGap)).clamp(p.minScrollExtent, p.maxScrollExtent));
    final id = previewKey(_items[target]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = _focus[id];
      if (mounted && node?.context != null) tvReveal(node!);
    });
    return null;
  }

  @override
  void initState() {
    super.initState();
    if (widget.saved case final saved?) {
      _items.addAll(saved);
      _done = true;
    }
    _more();
  }

  Future<void> _more({bool replace = false}) async {
    if (_loading || _done) return;
    if (widget.searchCatalogs != null) return _searchMore(replace: replace);
    final generation = _generation;
    final catalog = widget.catalog!;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await addons.catalog(catalog, search: widget.query, genre: _genre, skip: replace ? 0 : _items.length);
      if (!mounted || generation != _generation) return;
      if (replace) { _items.clear(); _ids.clear(); }
      // Pages can overlap; a page with nothing new ends the feed, and Hero tags stay unique.
      final fresh = page.where((m) => _ids.add((m.type, m.id, m.scope))).toList();
      _items.addAll(fresh);
      _done = fresh.isEmpty;
    } catch (e) {
      if (!mounted || generation != _generation) return;
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _refresh() async {
    addons.forget();
    setState(() {
      _generation++;
      _searchOffsets.clear();
      _searchSeen.clear();
      _searchDone.clear();
      _searchFailures.clear();
      _loading = _done = false;
      _error = null;
      if (widget.saved case final saved?) {
        _items.clear();
        _items.addAll(saved);
        _done = true;
      }
    });
    await _more(replace: true);
  }

  Future<void> _searchMore({bool replace = false}) async {
    final generation = _generation;
    final pending = widget.searchCatalogs!.where((c) => !_searchDone.contains(c) &&
        (_searchFailures.isEmpty || _searchFailures.containsKey(c))).toList().iterator;
    setState(() { _loading = true; _error = null; });
    Future<void> worker() async {
      while (mounted && generation == _generation && pending.moveNext()) {
        final catalog = pending.current;
        try {
          final skip = _searchOffsets[catalog] ?? 0;
          final page = await addons.catalog(catalog, search: widget.query, skip: skip);
          if (!mounted || generation != _generation) return;
          final seen = _searchSeen.putIfAbsent(catalog, () => <(String, String, ContentScope?)>{});
          final fresh = page.where((m) => seen.add((m.type, m.id, m.scope))).toList();
          setState(() {
            if (replace) { _items.clear(); _ids.clear(); replace = false; }
            _searchOffsets[catalog] = skip + page.length;
            if (fresh.isEmpty) _searchDone.add(catalog);
            _searchFailures.remove(catalog);
            _items.addAll(fresh.where((m) => _ids.add((m.type, m.id, m.scope))));
          });
        } catch (e) {
          if (!mounted || generation != _generation) return;
          _searchFailures[catalog] = e;
        }
      }
    }
    // Each source keeps its own offset; slow sources cannot hold back visible results.
    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      _error = _searchFailures.values.firstOrNull;
      _done = _searchDone.length == widget.searchCatalogs!.length;
    });
  }

  // Keep builders indexable so directional traversal can later materialize an
  // unbuilt target index without changing the artwork or caption widgets.
  Widget _buildTvItem(BuildContext context, int index) => _TvPoster(
        _items[index],
        focusNode: _focus.putIfAbsent(previewKey(_items[index]), () => FocusNode(debugLabel: 'poster $index')),
        key: ValueKey(previewKey(_items[index])),
      );

  Widget _buildTvSkeleton(BuildContext context, int index) => const _TvPosterSkeleton();

  Widget _buildTv(BuildContext context, BoxConstraints box) {
    final width = (box.maxWidth - FlickTv.insetH - FlickTv.gridPad * 2 -
        FlickTv.gridGap * (FlickTv.columns - 1)) / FlickTv.columns;
    final scaler = MediaQuery.textScalerOf(context);
    final caption = (scaler.scale(FlickTv.card.fontSize!) * FlickTv.card.height!).ceilToDouble() +
        (scaler.scale(FlickTv.meta.fontSize!) * FlickTv.meta.height!).ceilToDouble();
    final grid = SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: FlickTv.columns,
      crossAxisSpacing: FlickTv.gridGap,
      mainAxisSpacing: FlickTv.gridGap,
      mainAxisExtent: _row = width / FlickTv.posterAspect + FlickTv.captionGap + caption,
    );
    final slivers = <Widget>[];

    if (_items.isEmpty && _error != null) {
      slivers.add(SliverToBoxAdapter(
        child: TvNotice(
          Icons.report_outlined,
          _errorMessage("Couldn't load these titles."),
          action: 'Retry',
          onAction: _more,
        ),
      ));
    } else if (_items.isEmpty && _done) {
      slivers.add(SliverToBoxAdapter(
        child: TvNotice(
          widget.query == null ? Icons.video_library_outlined : Icons.search,
          widget.query == null ? 'No titles in this catalog yet.' : 'Nothing found for “${widget.query}”',
          action: widget.query == null ? 'Add sources' : 'Clear search',
          onAction: widget.query == null ? widget.onAddSources : widget.onClear,
        ),
      ));
    } else {
      // 4 on top: with the chip row's 6 below its chips, the first row's ring and lift (about 9 dp) still clear them.
      slivers.add(SliverPadding(
        padding: const EdgeInsets.fromLTRB(FlickTv.gridPad, 4, FlickTv.gridPad, FlickTv.gridPad),
        sliver: SliverGrid.builder(
          gridDelegate: grid,
          itemCount: _items.isEmpty ? FlickTv.columns * 2 : _items.length,
          itemBuilder: _items.isEmpty ? _buildTvSkeleton : _buildTvItem,
        ),
      ));
      if (_items.isNotEmpty && _loading) {
        slivers.add(SliverPadding(
          padding: const EdgeInsets.all(FlickTv.gridPad),
          sliver: SliverGrid.builder(
            gridDelegate: grid,
            itemCount: FlickTv.columns,
            itemBuilder: _buildTvSkeleton,
          ),
        ));
      }
      if (_items.isNotEmpty && _error != null) {
        slivers.add(SliverToBoxAdapter(
          child: TvNotice(
            Icons.report_outlined,
            widget.searchCatalogs != null ? "Some sources couldn't be searched. ${_errorMessage('Try again.')}" :
                _errorMessage("Couldn't load more titles."),
            action: 'Retry',
            onAction: _more,
          ),
        ));
      }
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.metrics.axis == Axis.vertical &&
            _error == null && n.metrics.extentAfter < MediaQuery.sizeOf(context).height) {
          _more();
        }
        return false;
      },
      child: Actions(
        actions: {DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: _move)},
        child: TvDiscoverScroll(header: widget.tvHeader, controller: _scroll, slivers: [
          if (widget.query == null && (widget.catalog?.genres.isNotEmpty ?? false))
            SliverToBoxAdapter(child: _genres()),
          ...slivers,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feed = FlickRefresh(onRefresh: _refresh, child: _feed());
    if (context.tv || widget.query != null || (widget.catalog?.genres.isEmpty ?? true)) return feed;
    return Column(children: [_genres(), Expanded(child: feed)]);
  }

  Widget _feed() => LayoutBuilder(builder: (context, box) {
        if (context.tv) return _buildTv(context, box);
        // Three columns: 98.7×148 art + two caption lines = 188dp cells at 360dp and 1× text.
        final caption = MediaQuery.textScalerOf(context).scale(16) * 2;
        final width = (box.maxWidth - FlickTokens.pageGutter * 2 - FlickTokens.railGap * 2) / 3;
        final grid = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: FlickTokens.railGap,
          mainAxisSpacing: FlickTokens.railGap,
          mainAxisExtent: width * 3 / 2 + 8 + caption,
        );
        const gutters = EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter);

        if (_items.isEmpty) {
          if (_error != null) {
            return CatalogNotice(Icons.report_outlined, _errorMessage("Couldn't load these titles"),
                action: 'Try again', onAction: _more);
          }
          if (!_done) return GridSkeleton(padding: gutters, delegate: grid);
          return widget.query == null
              ? const CatalogNotice(Icons.video_library_outlined, 'No titles in this catalog yet.')
              : CatalogNotice(Icons.search, 'Nothing found for “${widget.query}”',
                  action: 'Clear search', onAction: widget.onClear);
        }
        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (_error == null && n.metrics.extentAfter < 600) _more();
            return false;
          },
          child: CustomScrollView(slivers: [
            SliverPadding(
              padding: gutters,
              sliver: SliverGrid.builder(
                gridDelegate: grid,
                itemCount: _items.length,
                itemBuilder: (_, i) => _Poster(_items[i], caption: caption),
              ),
            ),
            if (_loading)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: FlickTokens.railGap + grid.mainAxisExtent!,
                  child: GridSkeleton(padding: gutters.copyWith(top: FlickTokens.railGap), delegate: grid),
                ),
              ),
            if (_error != null)
              SliverToBoxAdapter(
                child: Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 12, FlickTokens.pageGutter, 0),
                    child: Row(children: [
                      const Icon(Icons.report_outlined, color: FlickTokens.textSecondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(widget.searchCatalogs != null ? "Some sources couldn't be searched. ${_errorMessage('Try again.')}" :
                            _errorMessage("Couldn't load more titles"),
                            style: FlickText.body),
                      ),
                      const SizedBox(width: 8),
                      TextButton(onPressed: _more, child: const Text('Retry')),
                    ]),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        );
      });
}

/// Poster taps open Quick Look; Play goes to Watch Now and Details to the Title page, for the title the card ended on.
void _openTitle(BuildContext context, MetaPreview m) => quickLook(context, m,
  onPlay: (p) => Navigator.push(context, EpisodeRoute<void>(next: true, crossfade: true, builder: (_) => WatchNowScreen(p))),
  onDetails: (p) => _openDetails(context, p));

/// Phone and TV share the existing Hero tag, preview and fade route.
void _openDetails(BuildContext context, MetaPreview m) {
  final d = MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.sheetDuration;
  final preview = (
    id: m.id,
    type: m.type == 'anime' ? 'series' : m.type,
    name: m.name,
    poster: m.poster,
    scope: m.scope, releaseInfo: m.releaseInfo,
  );
  Navigator.push(
    context,
    PageRouteBuilder<void>(
      transitionDuration: d,
      reverseTransitionDuration: d,
      pageBuilder: (_, _, _) => TitleScreen(preview),
      transitionsBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a.drive(CurveTween(curve: FlickTokens.curveIn)), child: child),
    ),
  );
}

class _TvPoster extends StatelessWidget {
  const _TvPoster(this.preview, {required this.focusNode, super.key});
  final MetaPreview preview;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final m = preview;
    final year = RegExp(r'\d{4}').firstMatch(m.releaseInfo ?? '')?.group(0);
    void open() => _openTitle(context, m);

    return RevealArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FocusFrame(
        outline: true,
        focusNode: focusNode,
        lift: true,
        semanticLabel: year == null ? m.name : '${m.name}, $year',
        onActivate: open,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            canRequestFocus: false,
            excludeFromSemantics: true,
            borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
            onTap: open,
            child: AspectRatio(
              aspectRatio: FlickTv.posterAspect,
              child: Hero(
                tag: previewKey(m),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                  // A poster still loading reads as a card, not a hole.
                  child: ColoredBox(color: FlickTokens.surface1, child: NetImage(m.poster ?? '')),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: FlickTv.captionGap),
      ExcludeSemantics(
        child: Text(m.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FlickTv.card.copyWith(color: FlickTokens.textPrimary)),
      ),
      ExcludeSemantics(
        child: Text(year ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FlickTv.meta.copyWith(color: FlickTokens.textSecondary)),
      ),
    ]));
  }
}

/// The same art, title and year geometry as a real TV cell; loading never
/// requests focus or transfers it away from the switch.
class _TvPosterSkeleton extends StatelessWidget {
  const _TvPosterSkeleton();

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final titleHeight = (scaler.scale(FlickTv.card.fontSize!) * FlickTv.card.height!).ceilToDouble();
    final yearHeight = (scaler.scale(FlickTv.meta.fontSize!) * FlickTv.meta.height!).ceilToDouble();
    return ExcludeSemantics(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const AspectRatio(
          aspectRatio: FlickTv.posterAspect,
          child: Skeleton(radius: FlickTokens.artworkRadius),
        ),
        const SizedBox(height: FlickTv.captionGap),
        SizedBox(
          height: titleHeight,
          child: const Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.8,
              child: Skeleton(height: 14, radius: FlickTokens.grid),
            ),
          ),
        ),
        SizedBox(
          height: yearHeight,
          child: const Align(
            alignment: Alignment.centerLeft,
            child: Skeleton(width: 40, height: 10, radius: FlickTokens.grid),
          ),
        ),
      ]),
    );
  }
}

class _Poster extends StatefulWidget {
  const _Poster(this.preview, {required this.caption});
  final MetaPreview preview;
  final double caption;

  @override
  State<_Poster> createState() => _PosterState();
}

class _PosterState extends State<_Poster> {
  bool _pressed = false;

  void _press(bool down) {
    if (_pressed != down) setState(() => _pressed = down);
  }

  void _open() => _openTitle(context, widget.preview);

  @override
  Widget build(BuildContext context) {
    final m = widget.preview;
    final still = MediaQuery.disableAnimationsOf(context);
    final year = RegExp(r'\d{4}').firstMatch(m.releaseInfo ?? '')?.group(0);
    return Semantics(
      button: true,
      label: year == null ? m.name : '${m.name}, $year',
      onTap: _open,
      excludeSemantics: true,
      child: Listener(
        onPointerDown: (_) => _press(true),
        onPointerUp: (_) => _press(false),
        onPointerCancel: (_) => _press(false),
        child: AnimatedScale(
          scale: !still && _pressed ? 0.97 : 1,
          duration: still ? Duration.zero : FlickTokens.stateDuration,
          curve: FlickTokens.curveIn,
          child: InkWell(
            borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
            onTap: _open,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AspectRatio(
                aspectRatio: 2 / 3,
                child: Hero(
                  tag: previewKey(m),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                    child: NetImage(m.poster ?? ''),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: widget.caption,
                child: Text(m.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FlickText.metadata.copyWith(color: FlickTokens.textPrimary)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// TV feedback is a sliver child, so it scrolls with the header and grid.
class TvNotice extends StatelessWidget {
  const TvNotice(this.icon, this.text, {this.action, this.onAction, super.key});
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(FlickTv.gridPad, 16, FlickTv.gridPad, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: device.desktop ? 24 : 32, color: FlickTokens.textSecondary),
            const SizedBox(height: 12),
            Text(text, style: FlickTv.body),
            if (action != null && onAction != null) ...[
              const SizedBox(height: 12),
              // Becomes the target only when focus was lost: autofocus never takes it from a focused item.
              FocusFrame.button(
                autofocus: true,
                onActivate: onAction,
                child: Container(
                  constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                  decoration: BoxDecoration(
                    border: Border.all(color: FlickTokens.outline),
                    borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
                  ),
                  child: Text(action!, style: FlickTv.body),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// A state that starts in the grid area: icon, sentence, optional action.
class CatalogNotice extends StatelessWidget {
  const CatalogNotice(this.icon, this.text, {this.action, this.onAction, super.key});
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 16, FlickTokens.pageGutter, 24),
        child: Semantics(
          liveRegion: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: device.desktop ? 24 : 32, color: FlickTokens.textSecondary),
            const SizedBox(height: 12),
            Text(text, style: FlickText.body),
            if (action != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onAction, child: Text(action!)),
            ],
          ]),
        ),
      );
}
