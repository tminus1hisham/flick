import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flick/addons.dart';
import 'package:flick/companion.dart';
import 'package:flick/companion_playback.dart';
import 'package:flick/state.dart';

class _LoadingTitle extends Addons {
  final details = Completer<Meta>();
  final requested = <String>[];
  @override
  Future<Meta> meta(String type, String id) => details.future;
  @override
  List<Addon> streamSources(String type, String videoId) => [
    Addon({'id': 'test', 'name': 'Test'}, 'https://example.test'),
  ];
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async { requested.add(videoId); return []; }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('receiver overlaps stream lookup with metadata and validates before any lookup', () async {
    final original = addons;
    final loading = _LoadingTitle();
    addons = loading;
    addTearDown(() => addons = original);
    final navigator = GlobalKey<NavigatorState>();
    await expectLater(startCompanionPlayback({'args': {'type': 'movie', 'videoId': 'file:///private', 'position': 0}}, navigator),
      throwsA(isA<CompanionException>()));
    expect(loading.requested, isEmpty);
    final start = startCompanionPlayback({'session': null, 'request': 'one',
      'args': {'type': 'movie', 'videoId': 'tt0012349', 'position': 0}}, navigator);
    final result = expectLater(start, throwsA(isA<CompanionException>()));
    await Future<void>.delayed(Duration.zero);
    final warmed = List.of(loading.requested);
    loading.details.complete((id: 'tt0012349', type: 'movie', name: 'The Kid', poster: null, background: null,
      logo: null, scope: null, description: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null,
      genres: <String>[], trailers: <Trailer>[], videos: <Video>[]));
    await result;
    expect(warmed, ['tt0012349']);
  });
  test('old player disposal cannot detach its replacement', () {
    final host = CompanionPlayback();
    final old = Object(), next = Object();
    host.attach(old, () => {'title': 'Old'}, (_) async => {});
    final oldSession = host.session;
    host.attach(next, () => {'title': 'Next'}, (_) async => {});
    host.detach(old);
    expect(host.snapshot['title'], 'Next');
    expect(host.session, isNot(oldSession));
    host.detach(next);
    expect(host.snapshot['session'], isNull);
  });

  test('stale command is rejected and pause reaches active player once', () async {
    final host = CompanionPlayback();
    final owner = Object();
    var calls = 0;
    host.attach(owner, () => {'title': 'Film'}, (_) async { calls++; return {}; });
    await expectLater(host.handle({'session': 'old', 'action': 'pause', 'args': {}}), throwsA(isA<CompanionException>()));
    expect(calls, 0);
    await host.handle({'session': host.session, 'action': 'pause', 'args': {}});
    expect(calls, 1);
    host.detach(owner);
  });

  test('only canonical movies and episodes transfer; position is bounded', () {
    expect(companionTitle({'type': 'movie', 'videoId': 'tt0012349', 'position': 0}), isTrue);
    expect(companionTitle({'type': 'series', 'videoId': 'tt1234567:1:2', 'position': 7000}), isTrue);
    for (final id in ['http://localhost/file', '/file', 'kitsu:1:2', 'tt1234567:bad']) {
      expect(companionTitle({'type': 'movie', 'videoId': id, 'position': 0}), isFalse);
    }
    expect(companionTitle({'type': 'movie', 'videoId': 'tt0012349', 'position': -1}), isFalse);
  });

  test('a start reserves the receiver until a player attaches', () async {
    final host = CompanionPlayback();
    host.onStart = (_) async => {'request': 'one'};
    await host.handle({'session': null, 'action': 'start', 'args': {}});
    await expectLater(host.handle({'session': null, 'action': 'start', 'args': {}}), throwsA(isA<CompanionException>()));
    final owner = Object();
    host.attach(owner, () => {'title': 'First'}, (_) async => {});
    await host.handle({'session': host.session, 'action': 'start', 'args': {}});
    host.detach(owner);
  });
}
