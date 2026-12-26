import 'dart:async';

import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/saved.dart';
import 'package:flick/suggestions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Meta meta(String id, {List<String> genres = const ['Action'], String type = 'movie'}) => (id: id, type: type, name: id,
  scope: null, poster: null, background: null, logo: null, description: null, releaseInfo: null,
  runtime: null, imdbRating: null, credits: null, genres: genres, trailers: [], videos: []);
MetaPreview preview(String id, {ContentScope? scope, String type = 'movie'}) => (id: id, type: type, name: id, scope: scope,
  poster: null, releaseInfo: null);

class Catalogs extends Addons {
  bool failStory = false, failFirst = false;
  Completer<void>? hold;
  final requests = <String>[];
  final metaIds = <String>[];
  final addon = Addon({'id': 'fake', 'name': 'Fake', 'resources': [], 'catalogs': []}, 'https://catalog.test');
  @override
  List<Catalog> get catalogs => [for (var n = 0; n < 4; n++) (addon: addon, type: 'movie', id: '$n',
    name: '$n', searchable: false, genres: ['Action'])];
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async {
    metaIds.add(id);
    if (failStory) throw StateError('offline');
    return meta(id);
  }
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async {
    requests.add('${c.id}:$genre');
    if (hold != null) await hold!.future;
    if (failFirst && c.id == '0') throw StateError('offline');
    return [preview('tt0418279'), preview('tt1055369'), preview('tt3'), preview('tt4'), preview('tt4'),
      preview('tt5'), preview('custom', scope: (provider: 'a', titleId: 'custom')),
      preview('custom', scope: (provider: 'b', titleId: 'custom'))];
  }
}

class RankedCatalogs extends Addons {
  final requests = <String>[];
  final lookups = <String>[];
  final held = Completer<Meta>();
  bool block = false, failMovie = false;
  int activeLookups = 0, peak = 0;
  final addon = Addon({'id': 'ranked', 'name': 'Ranked', 'resources': [], 'catalogs': []}, 'https://ranked.test');
  @override
  List<Catalog> get catalogs => [for (final type in ['movie', 'series'])
    (addon: addon, type: type, id: type, name: type, searchable: false, genres: ['Action', 'Fantasy', 'Drama', 'Comedy'])];
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async {
    requests.add('${c.type}:$genre');
    if (failMovie && c.type == 'movie') throw StateError('unavailable');
    return [for (var i = 0; i < 24; i++) preview('${c.type}$i', type: c.type)];
  }
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async {
    lookups.add(id);
    activeLookups++;
    if (activeLookups > peak) peak = activeLookups;
    try {
      if (block && id != 'series0') return await held.future;
      await Future<void>.value();
      final number = int.parse(id.replaceAll(RegExp('[^0-9]'), ''));
      if (number == 15) throw StateError('missing metadata');
      return meta(id, type: type, genres: number.isEven ? ['Action', 'Fantasy'] : ['Drama', 'Fantasy']);
    } finally { activeLookups--; }
  }
}

void main() {
  test('because you liked: the newest like that finds something, never what is already liked', () async {
    SharedPreferences.setMockInitialValues({});
    final history = ViewingHistory(), saved = Saved();
    await history.load(); await saved.load();
    final fake = RankedCatalogs();
    expect(await becauseYouLiked(saved, fake, history), isNull);
    await saved.toggleLike('movie1', type: 'movie');
    await saved.toggleLike('movie0', type: 'movie');
    final row = await becauseYouLiked(saved, fake, history);
    expect(row?.name, 'movie0');
    expect(row!.items, isNotEmpty);
    expect([for (final p in row.items) p.id], isNot(anyOf(contains('movie0'), contains('movie1'))));
    fake.failMovie = true;
    await saved.toggleLike('movie15', type: 'movie');
    expect((await becauseYouLiked(saved, fake, history))?.name, 'movie0', reason: 'movie15 has no details to match on');
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('exact franchise orders preserve continuities, theatrical crossover and terminal entries', () {
    expect(nextStoryId('tt0418279'), 'tt1055369');
    expect(nextStoryId('tt0145487'), 'tt0316654');
    expect(nextStoryId('tt0948470'), 'tt1872181');
    expect(nextStoryId('tt2250912'), 'tt6320628');
    expect(nextStoryId('tt10872600'), 'tt22084616');
    expect(nextStoryId('tt0451279'), 'tt0974015');
    expect(nextStoryId('tt4701182'), 'tt5090568');
    for (final id in ['tt3371366', 'tt0413300', 'tt1872181', 'tt22084616', 'tt5090568', 'tt0974015', 'Transformers']) {
      expect(nextStoryId(id), isNull, reason: id);
    }
  });

  test('one catalog per genre/format, scoped deduplication, watched exclusions and watched successor', () async {
    final h = ViewingHistory(); await h.load();
    await h.setWatched('movie', 'tt1055369', true);
    await h.setWatched('movie', 'tt3', true);
    final a = Catalogs();
    final suggestions = await suggestTitles(meta('tt0418279'), a, h);
    expect(a.requests, ['0:Action']);
    expect(a.metaIds.first, 'tt1055369');
    expect(suggestions.story?.id, 'tt1055369');
    expect(titleWatched(suggestions.story!, h), isTrue);
    expect(suggestions.others.map(previewKey).toSet(), {
      previewKey(preview('tt4')), previewKey(preview('tt5')),
      previewKey(preview('custom', scope: (provider: 'a', titleId: 'custom'))),
      previewKey(preview('custom', scope: (provider: 'b', titleId: 'custom'))),
    });
  });

  test('all catalog failures and unavailable successor return no suggestions', () async {
    final h = ViewingHistory(); await h.load();
    final a = Catalogs()..failStory = true..failFirst = true;
    final suggestions = await suggestTitles(meta('tt0418279'), a, h);
    expect(suggestions.story, isNull);
    expect(suggestions.others, isEmpty);
  });

  test('Doctor Strange and WandaVision rank a mixed pool by the finished title rather than catalog order', () async {
    final history = ViewingHistory(); await history.load();
    final a = RankedCatalogs();
    final strange = await suggestTitles(meta('tt1211837', genres: ['Action', 'Fantasy']), a, history);
    final wanda = await suggestTitles(meta('tt9140560', type: 'series', genres: ['Drama', 'Fantasy']), a, history);
    expect(strange.others, hasLength(13));
    expect(wanda.others, hasLength(13));
    expect(strange.others.map((p) => p.type).toSet(), {'movie', 'series'});
    expect(wanda.others.map((p) => p.type).toSet(), {'movie', 'series'});
    expect(strange.others.every((p) => int.parse(p.id.replaceAll(RegExp('[^0-9]'), '')).isEven), isTrue);
    expect(wanda.others.every((p) => int.parse(p.id.replaceAll(RegExp('[^0-9]'), '')).isOdd), isTrue);
    expect(strange.others.map((p) => p.id), isNot(wanda.others.map((p) => p.id)));
    expect(a.peak, lessThanOrEqualTo(4));
    expect(a.lookups.length, 64);
    expect(a.requests.take(4), ['movie:Action', 'series:Action', 'movie:Fantasy', 'series:Fantasy']);
    final repeated = await suggestTitles(meta('tt1211837', genres: ['Action', 'Fantasy']), RankedCatalogs(), history);
    expect(repeated.others, strange.others);
    final differentTitle = await suggestTitles(meta('tt111', genres: ['Action', 'Fantasy']), RankedCatalogs(), history);
    expect(differentTitle.others.map((p) => p.id), isNot(strange.others.map((p) => p.id)));
  });

  test('genre normalization, six request cap and partial failures preserve ranked matches', () async {
    final history = ViewingHistory(); await history.load();
    final a = RankedCatalogs()..failMovie = true;
    final result = await suggestTitles(meta('tt999', genres: [' action ', 'Action', 'Fantasy', 'Drama', 'Comedy']), a, history);
    expect(a.requests, ['movie:Action', 'series:Action', 'movie:Fantasy', 'series:Fantasy', 'movie:Drama', 'series:Drama']);
    expect(result.others, hasLength(13));
    expect(result.others.every((p) => p.type == 'series'), isTrue);
    expect(result.others.any((p) => p.id == 'series15'), isFalse);
  });

  testWidgets('eight second enrichment deadline returns completed matches and stops scheduling late lookups', (tester) async {
    final history = ViewingHistory(); await history.load();
    final a = RankedCatalogs()..block = true;
    TitleSuggestions? result;
    unawaited(suggestTitles(meta('tt999', genres: ['Action', 'Fantasy']), a, history).then((value) => result = value));
    await tester.pump();
    expect(a.peak, 4);
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 8));
    expect(result!.others.map((p) => p.id), ['series0']);
    final count = a.lookups.length;
    a.held.complete(meta('late'));
    await tester.pump();
    expect(a.lookups.length, count);
    expect(result!.others.map((p) => p.id), ['series0']);
  });

  test('missing genres makes no catalog request; unsupported franchise makes no metadata request', () async {
    final h = ViewingHistory(); await h.load();
    final a = Catalogs();
    final suggestions = await suggestTitles(meta('tt999', genres: []), a, h);
    expect(suggestions.story, isNull);
    expect(suggestions.others, isEmpty);
    expect(a.requests, isEmpty);
    expect(a.metaIds, isEmpty);
  });
}
