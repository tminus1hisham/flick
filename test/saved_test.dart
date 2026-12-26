import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flick/addons.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/saved.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MetaPreview _kid = (id: 'tt0012349', type: 'movie', name: 'The Kid', poster: null, scope: null, releaseInfo: '1921');

class _FailLikes extends Saved {
  bool failing = false, throwing = false;
  Completer<bool>? pending;
  @override
  Future<bool> persistLikes(List<String> value) async {
    if (pending != null) return pending!.future;
    if (throwing) throw StateError('Storage unavailable');
    return failing ? false : super.persistLikes(value);
  }
}

class _FailMyList extends Saved {
  bool failing = true;
  @override
  Future<bool> persistMyList(List<MetaPreview> items) async => failing ? false : super.persistMyList(items);
}

class _Addons extends Addons {
  @override
  Future<Meta> meta(String type, String id) async => (
        id: id,
        type: type,
        name: 'The Kid',
        poster: null,
        background: null,
        logo: null,
        description: null,
        scope: null, releaseInfo: '1921',
        runtime: null,
        imdbRating: null, credits: null,
        genres: const <String>[],
        trailers: const <Trailer>[],
        videos: const <Video>[],
      );
  @override
  List<Addon> streamSources(String type, String videoId) => const [];
}

Future<void> _openTitle(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addons = _Addons();
  await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const TitleScreen(_kid)));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await saved.load();
  });

  test('My List and likes survive a reload', () async {
    await saved.toggleMyList(_kid);
    await saved.toggleLike(_kid.id);
    final again = Saved();
    await again.load();
    expect(again.myList, [_kid]);
    expect(again.isLiked(_kid.id), isTrue);

    await again.toggleMyList(_kid);
    await again.toggleLike(_kid.id);
    final third = Saved();
    await third.load();
    expect(third.myList, isEmpty);
    expect(third.isLiked(_kid.id), isFalse);
  });

  test('My List scopes custom titles, and survives reload/removal', () async {
    final a = (id: 'custom', type: 'movie', name: 'A', poster: null, releaseInfo: null,
      scope: (provider: 'a', titleId: 'custom'));
    final b = (id: 'custom', type: 'movie', name: 'B', poster: null, releaseInfo: null,
      scope: (provider: 'b', titleId: 'custom'));
    await saved.toggleMyList(a);
    expect(saved.inMyList(b), isFalse);
    await saved.toggleMyList(b);
    final again = Saved(); await again.load();
    expect(again.myList, [b, a]);
    await again.toggleMyList(a);
    final third = Saved(); await third.load();
    expect(third.myList, [b]);
  });

  group('older Favourites join My List', () {
    String row(String id, String name) => '{"id":"$id","type":"movie","name":"$name"}';
    void stored({required String myList, required String favourites}) =>
        SharedPreferences.setMockInitialValues({'myList': myList, 'favourites': favourites});
    Future<bool> kept() async => (await SharedPreferences.getInstance()).containsKey('favourites');

    test('after what is there, once each, and only once', () async {
      stored(myList: '[${row('tt1', 'One')}]', favourites: '[${row('tt2', 'Two')},${row('tt1', 'One')}]');
      final store = Saved(); await store.load();
      expect([for (final p in store.myList) p.id], ['tt1', 'tt2']);
      expect(await kept(), isFalse);
      await store.toggleMyList(store.myList.last);
      final again = Saved(); await again.load();
      expect([for (final p in again.myList) p.id], ['tt1']);
    });

    test('a failed save shows them, keeps both lists and tries again', () async {
      stored(myList: '[${row('tt1', 'One')}]', favourites: '[${row('tt2', 'Two')}]');
      final store = _FailMyList(); await store.load();
      expect([for (final p in store.myList) p.id], ['tt1', 'tt2']);
      expect(await kept(), isTrue);
      final again = Saved(); await again.load();
      expect([for (final p in again.myList) p.id], ['tt1', 'tt2']);
      expect(await kept(), isFalse);
    });

    test('a title removed after a failed save stays removed', () async {
      stored(myList: '[]', favourites: '[${row('tt1', 'One')},${row('tt2', 'Two')}]');
      final store = _FailMyList(); await store.load();
      store.failing = false;
      await store.toggleMyList(store.myList.first);
      final again = Saved(); await again.load();
      expect([for (final p in again.myList) p.id], ['tt2']);
    });
  });

  test('custom likes use content ownership and type, while canonical likes stay shared', () async {
    const a = (provider: 'catalog-a', titleId: 'custom');
    const b = (provider: 'catalog-b', titleId: 'custom');
    const otherTitle = (provider: 'catalog-a', titleId: 'other');
    await saved.toggleLike('custom', scope: a);
    expect(saved.isLiked('custom', scope: a), isTrue);
    expect(saved.isLiked('custom', scope: b), isFalse);
    expect(saved.isLiked('custom', scope: otherTitle), isFalse);
    expect(saved.isLiked('custom', scope: a, type: 'series'), isFalse);
    await saved.toggleLike('custom', scope: b);
    await saved.toggleLike('custom', scope: a);
    for (final id in [_kid.id, 'kitsu:123', 'anilist:123:1']) {
      await saved.toggleLike(id, scope: a);
      expect(saved.isLiked(id, scope: b), isTrue);
    }
    final restored = Saved(); await restored.load();
    expect(restored.isLiked('custom', scope: a), isFalse);
    expect(restored.isLiked('custom', scope: b), isTrue);
  });

  test('legacy custom likes remain unscoped after migration, removal and reload', () async {
    SharedPreferences.setMockInitialValues({'likes': ['custom', _kid.id]});
    final store = Saved(); await store.load();
    const owner = (provider: 'catalog', titleId: 'custom');
    expect(store.isLiked('custom'), isTrue);
    expect(store.isLiked('custom', scope: owner), isFalse);
    expect(store.isLiked(_kid.id, scope: owner), isTrue);
    await store.toggleLike('custom', scope: owner);
    await store.toggleLike(_kid.id);
    final restored = Saved(); await restored.load();
    expect(restored.isLiked('custom'), isTrue);
    expect(restored.isLiked('custom', scope: owner), isTrue);
    expect(restored.isLiked(_kid.id), isFalse);
    await restored.toggleLike('custom', scope: owner);
    await restored.toggleLike('custom');
    final empty = Saved(); await empty.load();
    expect(empty.isLiked('custom'), isFalse);
    expect(empty.isLiked('custom', scope: owner), isFalse);
    expect(empty.isLiked(_kid.id), isFalse);
  });

  test('failed like and unlike writes retain state, report errors and allow retry', () async {
    final store = _FailLikes(); await store.load();
    store.failing = true;
    await expectLater(store.toggleLike(_kid.id), throwsStateError);
    expect(store.isLiked(_kid.id), isFalse);
    store.failing = false;
    await store.toggleLike(_kid.id);
    store.throwing = true;
    await expectLater(store.toggleLike(_kid.id), throwsStateError);
    expect(store.isLiked(_kid.id), isTrue);
    final restored = Saved(); await restored.load();
    expect(restored.isLiked(_kid.id), isTrue);
    store.throwing = false;
    await store.toggleLike(_kid.id);
    await restored.load();
    expect(restored.isLiked(_kid.id), isFalse);
  });

  test('a pending failed like cannot leak into a later successful action', () async {
    final store = _FailLikes(); await store.load();
    final pending = store.pending = Completer<bool>();
    final first = expectLater(store.toggleLike('tt1'), throwsStateError);
    await Future<void>.delayed(Duration.zero);
    final second = store.toggleLike('tt2');
    store.pending = null;
    pending.complete(false);
    await first;
    await second;
    expect(store.isLiked('tt1'), isFalse);
    expect(store.isLiked('tt2'), isTrue);
    final restored = Saved(); await restored.load();
    expect(restored.isLiked('tt1'), isFalse);
    expect(restored.isLiked('tt2'), isTrue);
    await Future.wait([store.toggleLike('tt2'), store.toggleLike('tt2')]);
    expect(store.isLiked('tt2'), isTrue);
  });

  test('legacy custom favourites remain unscoped and canonical IDs stay shared', () async {
    SharedPreferences.setMockInitialValues({'favourites': '[{"id":"custom","type":"movie","name":"Legacy"}]'});
    final store = Saved(); await store.load();
    final MetaPreview legacy = store.myList.single;
    expect(legacy.scope, isNull);
    MetaPreview owned(MetaPreview p) => (id: p.id, type: p.type, name: p.name, poster: p.poster,
      scope: (provider: 'a', titleId: p.id), releaseInfo: p.releaseInfo);
    expect(store.inMyList(owned(legacy)), isFalse);
    await store.toggleMyList(_kid);
    expect(store.inMyList(owned(_kid)), isTrue);
  });

  test('autoplay next defaults on and persists', () async {
    final s = Settings();
    await s.load();
    expect(s.autoplayNext, isTrue);
    s.autoplayNext = false;
    final again = Settings();
    await again.load();
    expect(again.autoplayNext, isFalse);
  });

  testWidgets('My List and like toggle on a title with no account', (tester) async {
    await _openTitle(tester);
    await tester.tap(find.bySemanticsLabel('Add to My List'));
    await tester.tap(find.bySemanticsLabel('Like title'));
    await tester.pumpAndSettle();
    expect(saved.myList, [_kid]);
    expect(saved.isLiked(_kid.id), isTrue);
    expect(tester.getSemantics(find.bySemanticsLabel('Unlike title')).flagsCollection.isToggled, Tristate.isTrue);

    await tester.tap(find.bySemanticsLabel('Remove from My List'));
    await tester.tap(find.bySemanticsLabel('Unlike title'));
    await tester.pumpAndSettle();
    expect(saved.myList, isEmpty);
    expect(saved.isLiked(_kid.id), isFalse);
  });
}
