import 'dart:math';

import 'package:flutter/material.dart';

import '../addons.dart';
import '../kit/focus.dart';
import '../kit/pressable.dart';
import '../state.dart';
import '../theme.dart';

/// The genres worth offering: those of the first movie and the first series catalog that can be filtered by one,
/// each with the catalog that opens it.
List<({String genre, Catalog catalog})> searchGenres(Iterable<Catalog> catalogs) {
  final found = <String, Catalog>{};
  for (final type in ['movie', 'series']) {
    final catalog = catalogs.where((c) => c.type == type && c.genres.isNotEmpty).firstOrNull;
    for (final genre in catalog?.genres ?? const <String>[]) { found.putIfAbsent(genre, () => catalog!); }
  }
  return [for (final MapEntry(:key, :value) in found.entries) (genre: key, catalog: value)];
}

/// What search offers before anything is typed: recent searches, then genres. Phone, TV and Windows share it.
/// Spec: design/live-search.md.
class SearchIdeas extends StatefulWidget {
  const SearchIdeas({required this.onSearch, required this.onGenre, required this.field, required this.onChanged, super.key});
  final ValueChanged<String> onSearch;
  final void Function(Catalog catalog, String genre) onGenre;

  /// Takes focus on TV when the last idea is removed.
  final FocusNode field;

  /// The recent searches changed; with nothing left to show, the caller stops showing this.
  final VoidCallback onChanged;

  static bool get available => settings.recentSearches.isNotEmpty || searchGenres(addons.catalogs).isNotEmpty;

  @override
  State<SearchIdeas> createState() => _SearchIdeasState();
}

class _SearchIdeasState extends State<SearchIdeas> {
  final _removeNodes = List.generate(Settings.recentSearchLimit, (i) => FocusNode(debugLabel: 'Remove search $i'));
  final _firstGenre = FocusNode(debugLabel: 'First genre');

  @override
  void dispose() {
    for (final node in [..._removeNodes, _firstGenre]) { node.dispose(); }
    super.dispose();
  }

  /// Focus would vanish with the removed item, so on TV and Windows it moves to what took its place.
  void _changed(int index) {
    setState(() {});
    widget.onChanged();
    if (!context.tv) return;
    final left = settings.recentSearches.length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) { return; }
      (left > 0 ? _removeNodes[min(index, left - 1)] : _firstGenre.context != null ? _firstGenre : widget.field).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final recent = settings.recentSearches, genres = searchGenres(addons.catalogs);
    final gap = context.tv ? 16.0 : 8.0;
    final inset = EdgeInsets.symmetric(horizontal: context.tv ? FlickTv.gridPad : FlickTokens.pageGutter);
    Widget heading(String text) => Semantics(header: true, container: true,
      child: Text(text, style: context.tv ? FlickTv.railHeading : FlickText.railHeading));
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth - inset.horizontal;
      double cell(double ideal, int least) {
        final columns = max(least, (width + gap) ~/ (ideal + gap));
        return ((width - gap * (columns - 1)) / columns).floorToDouble();
      }
      final recentWidth = context.tv ? cell(208, 2) : 224.0;
      final items = [for (final (i, query) in recent.indexed) SizedBox(width: recentWidth, child: DecoratedBox(
        decoration: BoxDecoration(color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
        child: Row(children: [
          Expanded(child: _Idea(query, label: 'Search again for $query', onTap: () => widget.onSearch(query))),
          FlickButton.icon(Icons.close, label: 'Remove $query from recent searches', focusNode: _removeNodes[i],
            onPressed: () { settings.forgetSearch(query); _changed(i); }),
        ]),
      ))];
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (recent.isNotEmpty) ...[
          Padding(padding: inset, child: Row(children: [
            Expanded(child: heading('Recent searches')),
            FlickButton('Clear all', kind: FlickButtonKind.quiet, semanticsLabel: 'Clear all recent searches',
              onPressed: () { settings.clearSearches(); _changed(0); }),
          ])),
          const SizedBox(height: 4),
          // One strip on the phone: eight searches take the height of one, and genres stay above the keyboard.
          if (context.tv) Padding(padding: inset, child: Wrap(spacing: gap, runSpacing: 8, children: items))
          else SingleChildScrollView(scrollDirection: Axis.horizontal, padding: inset,
            child: Row(spacing: 8, children: items)),
          const SizedBox(height: 12),
        ],
        if (genres.isNotEmpty) ...[
          Padding(padding: inset.copyWith(top: 8, bottom: 8), child: heading('Browse by genre')),
          Padding(padding: inset, child: Wrap(spacing: gap, runSpacing: 8, children: [
            for (final (i, (:genre, :catalog)) in genres.indexed) SizedBox(width: cell(144, 2), child: DecoratedBox(
              decoration: BoxDecoration(color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
              child: _Idea(genre, focusNode: i == 0 ? _firstGenre : null, onTap: () => widget.onGenre(catalog, genre)))),
          ])),
        ],
        const SizedBox(height: 24),
      ]);
    });
  }
}

class _Idea extends StatelessWidget {
  const _Idea(this.text, {required this.onTap, this.label, this.focusNode});
  final String text;
  final String? label;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => RevealArea(child: FocusFrame.button(  // stock:allow chip
    compact: false, focusNode: focusNode, semanticLabel: label ?? text, onActivate: onTap,
    child: ExcludeSemantics(child: Container(
      constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
      alignment: AlignmentDirectional.centerStart,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tv ? FlickTv.body : FlickText.body),
    )),
  ));
}
