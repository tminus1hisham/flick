import 'package:flutter_test/flutter_test.dart';
import 'package:flick/companion.dart';
import 'package:flick/companion_playback.dart';

void main() {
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
