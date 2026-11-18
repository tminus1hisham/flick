import 'addons.dart';
import 'history.dart';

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
  for (final genre in meta.genres) {
    for (final catalog in addons.catalogs) {
      if (catalog.type == meta.type && catalog.genres.contains(genre) &&
          !requests.any((r) => r.catalog == catalog && r.genre == genre)) {
        requests.add((catalog: catalog, genre: genre));
        if (requests.length == 2) break;
      }
    }
    if (requests.length == 2) break;
  }
  Future<List<MetaPreview>> catalog(({Catalog catalog, String genre}) request) async {
    try { return await addons.catalog(request.catalog, genre: request.genre); }
    catch (_) { return []; }
  }
  final next = story();
  final rows = await Future.wait(requests.map(catalog));
  final successor = await next;
  final seen = <Object>{previewKey(metaPreview(meta)), if (successor != null) previewKey(successor)};
  final others = <MetaPreview>[];
  for (final row in rows) {
    for (final title in row) {
      if (title.type != meta.type || title.name.isEmpty || !seen.add(previewKey(title)) || titleWatched(title, history)) continue;
      others.add(title);
      if (others.length == 3) return (story: successor, others: others);
    }
  }
  return (story: successor, others: others);
}
