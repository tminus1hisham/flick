import 'dart:async';

import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/suggestions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Meta meta(String id, {List<String> genres = const ['Action']}) => (id: id, type: 'movie', name: id,
  scope: null, poster: null, background: null, logo: null, description: null, releaseInfo: null,
  runtime: null, imdbRating: null, genres: genres, trailers: [], videos: []);
MetaPreview preview(String id, {ContentScope? scope}) => (id: id, type: 'movie', name: id, scope: scope,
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

void main() {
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

  test('two genre requests, stable deduplication, excludes watched titles but retains watched successor', () async {
    final h = ViewingHistory(); await h.load();
    await h.setWatched('movie', 'tt1055369', true);
    await h.setWatched('movie', 'tt3', true);
    final a = Catalogs();
    final suggestions = await suggestTitles(meta('tt0418279'), a, h);
    expect(a.requests, ['0:Action', '1:Action']);
    expect(a.metaIds, ['tt1055369']);
    expect(suggestions.story?.id, 'tt1055369');
    expect(titleWatched(suggestions.story!, h), isTrue);
    expect(suggestions.others.map((p) => p.id), ['tt4', 'tt5', 'custom']);
  });

  test('metadata and one catalog failure still return other suggestions', () async {
    final h = ViewingHistory(); await h.load();
    final a = Catalogs()..failStory = true..failFirst = true;
    final suggestions = await suggestTitles(meta('tt0418279'), a, h);
    expect(suggestions.story, isNull);
    expect(suggestions.others, hasLength(3));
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
