import 'dart:async';

import 'addons.dart';
import 'history.dart';
import 'saved.dart';

// Verified 2026-11-18. Release order within each continuity; sources in design/completion.md.
const viewingOrders = [
  ['tt0418279', 'tt1055369', 'tt1399103', 'tt2109248', 'tt3371366'], // Michael Bay's Transformers
  ['tt4701182', 'tt5090568'], // Bumblebee / Rise of the Beasts
  ['tt0145487', 'tt0316654', 'tt0413300'], // Tobey Maguire
  ['tt0948470', 'tt1872181'], // Andrew Garfield
  ['tt2250912', 'tt6320628', 'tt10872600', 'tt22084616'], // Tom Holland
];

// Explicit theatrical crossover links, not a claim that every DC film is a direct sequel.
const storyLinks = {'tt0770828': 'tt2975590', 'tt2975590': 'tt0451279', 'tt0451279': 'tt0974015'};

String? nextStoryId(String id) {
  if (storyLinks[id] case final next?) return next;
  for (final order in viewingOrders) {
    final index = order.indexOf(id);
    if (index >= 0 && index + 1 < order.length) return order[index + 1];
  }
  return null;
}

typedef TitleSuggestions = ({MetaPreview? story, List<MetaPreview> others});
const TitleSuggestions noSuggestions = (story: null, others: []);
MetaPreview metaPreview(Meta meta) => (id: meta.id, type: meta.type, name: meta.name,
  poster: meta.poster, releaseInfo: meta.releaseInfo, scope: meta.scope);

/// Home's "Because you liked X": the newest like that still opens and has something like it. Null without one.
Future<({String name, List<MetaPreview> items})?> becauseYouLiked(Saved saved, Addons addons, ViewingHistory history) async {
  for (final like in saved.likesLatestFirst.take(3)) {
    // A shared id doesn't say whether it is a film or a show; asking for the wrong one answers with nothing.
    for (final type in like.type != null ? [like.type!] : like.id.startsWith('tt') ? ['movie', 'series'] : ['series', 'movie']) {
      final Meta meta;
      try {
        meta = await addons.scopedMeta(type, like.id, like.scope);
      } catch (_) {
        continue;
      }
      if (meta.name.isEmpty) continue;
      final items = [
        for (final p in (await suggestTitles(meta, addons, history)).others)
          if (!saved.isLiked(p.id, scope: p.scope, type: p.type)) p,
      ];
      if (items.isNotEmpty) return (name: meta.name, items: items);
      break;
    }
  }
  return null;
}

bool titleWatched(MetaPreview title, ViewingHistory history) => history.watchedLatestFirst.any((key) {
  if (key.$1 != title.type || key.$3 != videoScope(title.id, title.scope)) return false;
  return key.$2 == title.id || title.type == 'series' &&
    (key.$2.startsWith('${title.id}:') || key.$3 != null && key.$3!.titleId == title.id);
});

/// Metadata/catalogs only: selecting Play is the first point where a stream may be requested.
Future<TitleSuggestions> suggestTitles(Meta meta, Addons addons, ViewingHistory history) async {
  Future<MetaPreview?> story() async {
    final id = meta.type == 'movie' ? nextStoryId(meta.id) : null;
    if (id == null) return null;
    try { return metaPreview(await addons.scopedMeta('movie', id, null)); }
    catch (_) { return null; }
  }
  final requests = <({Catalog catalog, String genre})>[];
  final genres = meta.genres.map((g) => g.trim().toLowerCase()).where((g) => g.isNotEmpty).toSet();
  for (final genre in genres.take(3)) {
    for (final type in ['movie', 'series']) {
      for (final catalog in addons.catalogs.where((c) => c.type == type)) {
        final supported = catalog.genres.where((g) => g.trim().toLowerCase() == genre).firstOrNull;
        if (supported == null) continue;
        requests.add((catalog: catalog, genre: supported));
        break;
      }
    }
  }
  Future<List<MetaPreview>> catalog(({Catalog catalog, String genre}) request) async {
    try { return await addons.catalog(request.catalog, genre: request.genre); }
    catch (_) { return []; }
  }
  final next = story();
  final rows = await Future.wait(requests.map(catalog));
  final successor = await next;
  final seen = <Object>{previewKey(metaPreview(meta)), if (successor != null) previewKey(successor)};
  final candidates = <MetaPreview>[];
  final longest = rows.fold<int>(0, (length, row) => row.length > length ? row.length : length);
  for (var index = 0; index < longest && candidates.length < 32; index++) {
    for (final row in rows) {
      if (index >= row.length) continue;
      final title = row[index];
      if (!{'movie', 'series'}.contains(title.type) || title.name.trim().isEmpty ||
          !seen.add(previewKey(title)) || titleWatched(title, history)) { continue; }
      candidates.add(title);
      if (candidates.length == 32) break;
    }
  }
  final ranked = <({MetaPreview title, double overlap, int shared, int tie})>[];
  var index = 0;
  var expired = false;
  // Stable across launches; the finished title only breaks equally relevant matches.
  int tie(MetaPreview title) {
    var hash = 0x811c9dc5;
    for (final unit in '${previewKey(metaPreview(meta))}|${previewKey(title)}'.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
  Future<void> enrich() async {
    while (!expired && index < candidates.length) {
      final title = candidates[index++];
      try {
        final details = await addons.scopedMeta(title.type, title.id, title.scope);
        if (expired) return;
        final otherGenres = details.genres.map((g) => g.trim().toLowerCase()).where((g) => g.isNotEmpty).toSet();
        final shared = genres.intersection(otherGenres).length;
        if (shared == 0) continue;
        ranked.add((title: title, overlap: shared / genres.union(otherGenres).length, shared: shared, tie: tie(title)));
      } catch (_) { /* A failed title must not discard the other matches. */ }
    }
  }
  await Future.wait(List.generate(4, (_) => enrich())).timeout(const Duration(seconds: 8), onTimeout: () {
    expired = true;
    return <void>[];
  });
  ranked.sort((a, b) {
    final overlap = b.overlap.compareTo(a.overlap);
    if (overlap != 0) return overlap;
    final shared = b.shared.compareTo(a.shared);
    return shared != 0 ? shared : a.tie.compareTo(b.tie);
  });
  return (story: successor, others: ranked.take(13).map((r) => r.title).toList());
}
