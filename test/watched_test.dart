import 'dart:convert';

import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/watch_now.dart';
import 'package:flick/state.dart' as app;
import 'package:flick/upnext.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _minute = Duration(minutes: 1);

WatchProgress _at(String id, {int minutes = 10, int of = 40, ContentScope? scope, String type = 'series'}) => WatchProgress(
  type: type, videoId: id, scope: scope, title: 'Show', position: _minute * minutes, duration: _minute * of);
WatchProgress _done(String id, {ContentScope? scope}) => _at(id, minutes: 40, scope: scope);
WatchProgress _next(String id) => WatchProgress(type: 'series', videoId: id, title: 'Show', subtitle: 'Next',
  position: Duration.zero, duration: Duration.zero, isNext: true);

Video _v(int season, int episode, {DateTime? released}) => (id: 'tt1:$season:$episode', title: 'E$episode', season: season,
    episode: episode, released: released, thumbnail: null, imdb: null);
Meta _meta(List<Video> videos, {String type = 'series'}) => (id: 'tt1', type: type, name: 'Show', poster: null, background: null,
    logo: null, description: null, scope: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null, genres: const <String>[],
    trailers: const <Trailer>[], videos: videos);

/// Counts writes, and fails them on request.
class _History extends ViewingHistory {
  final writes = <String>[];
  bool fail = false;
  @override
  Future<bool> store(String key, String value) async {
    writes.add(key);
    return fail ? false : super.store(key, value);
  }
}

Future<ViewingHistory> _reload() async {
  final restored = ViewingHistory();
  await restored.load();
  return restored;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('finishing a video', () {
    test('marks it, drops its checkpoint and survives a restart', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_at('tt1:1:1'));
      expect(h.isWatched('series', 'tt1:1:1'), isFalse);
      await h.save(_done('tt1:1:1'));
      expect(h.isWatched('series', 'tt1:1:1'), isTrue);
      expect(h.entries, isEmpty);
      expect((await _reload()).isWatched('series', 'tt1:1:1'), isTrue);
    });

    test('marks a video that was never checkpointed, as a short episode can be', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_done('tt1:1:1'));
      expect((await _reload()).isWatched('series', 'tt1:1:1'), isTrue);
    });

    test('an unfinished checkpoint marks nothing', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_at('tt1:1:1', minutes: 37)); // 92.5%
      expect(h.isWatched('series', 'tt1:1:1'), isFalse);
    });

    test('keeps the identity rules: type and custom scope separate marks', () async {
      const a = (provider: 'one', titleId: 'x'), b = (provider: 'two', titleId: 'x');
      final h = ViewingHistory();
      await h.load();
      await h.save(_done('custom:1', scope: a));
      expect(h.isWatched('series', 'custom:1', scope: a), isTrue);
      expect(h.isWatched('series', 'custom:1', scope: b), isFalse);
      expect(h.isWatched('movie', 'custom:1', scope: a), isFalse);
      expect((await _reload()).isWatched('series', 'custom:1', scope: a), isTrue);
    });

    test('the next episode becomes the newest entry, at no position, and survives a restart', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_at('tt9:1:1'));
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      expect(h.entries.map((e) => e.videoId), ['tt1:1:2', 'tt9:1:1']);
      expect(h.position('series', 'tt1:1:2'), Duration.zero);
      final restored = (await _reload()).entries.first;
      expect((restored.videoId, restored.isNext, restored.subtitle), ('tt1:1:2', true, 'Next'));
    });

    test('a next episode with a checkpoint keeps it and moves to the front', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_at('tt1:1:2', minutes: 7));
      await h.save(_at('tt9:1:1'));
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      expect(h.entries.first.videoId, 'tt1:1:2');
      expect(h.entries.first.isNext, isFalse);
      expect(h.position('series', 'tt1:1:2'), _minute * 7);
    });

    test('the old player closing late cannot wipe the next episode\'s checkpoint', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_at('tt1:1:2', minutes: 1));
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      expect(h.position('series', 'tt1:1:2'), _minute);
    });

    test('playing the next episode replaces its entry with a real checkpoint', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      await h.save(_at('tt1:1:2'));
      expect(h.entries.single.isNext, isFalse);
      expect(h.entries.single.position, _minute * 10);
    });

    test('later checkpoints past the end write nothing: each would rewrite every mark', () async {
      final h = _History();
      await h.load();
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      h.writes.clear();
      await h.save(_at('tt1:1:1', minutes: 39), next: _next('tt1:1:2'));
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      expect(h.writes, isEmpty);
    });

    test('an ordinary checkpoint does not rewrite the marks', () async {
      final h = _History();
      await h.load();
      await h.save(_done('tt1:1:1'));
      h.writes.clear();
      await h.save(_at('tt1:1:2'));
      expect(h.writes, contains('viewingHistory'));
      expect(h.writes, isNot(contains('watchedVideos')));
    });

    test('a failed write is retried by the next save', () async {
      final h = _History();
      await h.load();
      h.fail = true;
      await expectLater(h.save(_done('tt1:1:1')), throwsStateError);
      h.fail = false;
      await h.save(_done('tt1:1:1'));
      expect((await _reload()).isWatched('series', 'tt1:1:1'), isTrue);
    });
  });

  group('checkpointPosition', () {
    const position = Duration(minutes: 20), duration = Duration(minutes: 22);
    test('moving on from the Up Next card at 91% finishes the video', () {
      final saved = checkpointPosition(position, duration, handedOff: true);
      expect(WatchProgress(type: 'series', videoId: 'tt1:1:1', title: 'Show', position: saved, duration: duration).finished, isTrue);
    });
    test('anything else saves the real position', () {
      expect(checkpointPosition(position, duration, handedOff: false), position);
    });
    test('an unknown duration cannot finish anything', () {
      expect(checkpointPosition(position, Duration.zero, handedOff: true), position);
    });
  });

  group('loading', () {
    test('a zero position is only valid on a next episode', () async {
      SharedPreferences.setMockInitialValues({'viewingHistory': jsonEncode([
        {'type': 'series', 'videoId': 'tt1:1:1', 'title': 'Zero', 'position': 0, 'duration': 100},
        {'type': 'series', 'videoId': 'tt1:1:2', 'title': 'Next', 'position': 0, 'duration': 0, 'isNext': true},
      ])});
      expect((await _reload()).entries.map((e) => e.videoId), ['tt1:1:2']);
    });

    test('damaged marks are skipped, and a damaged list does not stop startup', () async {
      SharedPreferences.setMockInitialValues({'watchedVideos': jsonEncode([
        {'type': 'series', 'videoId': 'tt1:1:1'}, 'junk', {'type': 'series'},
        {'type': 'series', 'videoId': 'https://bad', 'scope': {'provider': 'a', 'titleId': 'b'}},
      ])});
      final h = await _reload();
      expect(h.isWatched('series', 'tt1:1:1'), isTrue);
      expect(h.watchedLatestFirst, hasLength(1));
      SharedPreferences.setMockInitialValues({'watchedVideos': 'not json'});
      expect((await _reload()).watchedLatestFirst, isEmpty);
    });

    test('a next episode never reads as finished or as a resume position', () {
      expect(_next('tt1:1:2').finished, isFalse);
      expect(jsonEncode(_at('tt1:1:1').toJson()), isNot(contains('isNext')));
    });
  });

  group('marking by hand', () {
    test('failed retention eviction restores Watch Again metadata with its watched mark', () async {
      SharedPreferences.setMockInitialValues({'watchedVideos': jsonEncode([
        for (var i = 1; i <= 5000; i++) {'type': 'movie', 'videoId': 'tt$i', 'title': 'Film $i'},
      ])});
      final h = _History();
      await h.load();
      h.fail = true;
      await expectLater(h.setWatched('movie', 'tt5001', true), throwsStateError);
      expect(h.isWatched('movie', 'tt1'), isTrue);
      expect(h.watchAgain.last.title, 'Film 1');
      expect(h.watchAgain, hasLength(5000));
    });

    test('marking drops the checkpoint and unmarking restores it', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_at('tt1:1:1', minutes: 12));
      await h.setWatched('series', 'tt1:1:1', true);
      expect(h.isWatched('series', 'tt1:1:1'), isTrue);
      expect(h.position('series', 'tt1:1:1'), Duration.zero);
      expect((await _reload()).position('series', 'tt1:1:1'), Duration.zero);
      await h.setWatched('series', 'tt1:1:1', false);
      expect(h.isWatched('series', 'tt1:1:1'), isFalse);
      expect(h.position('series', 'tt1:1:1'), _minute * 12);
      expect((await _reload()).position('series', 'tt1:1:1'), _minute * 12);
    });

    test('marking the next episode walks the card forward; marking another adds none', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      await h.setWatched('series', 'tt1:1:5', true, next: _next('tt1:1:6'));
      expect(h.entries.map((e) => e.videoId), ['tt1:1:2']);
      await h.setWatched('series', 'tt1:1:2', true, next: _next('tt1:1:3'));
      expect(h.entries.map((e) => e.videoId), ['tt1:1:3']);
      await h.setWatched('series', 'tt1:1:3', true);
      expect(h.entries, isEmpty);
    });

    test('a failed save leaves the previous state and raises', () async {
      final h = _History();
      await h.load();
      await h.save(_at('tt1:1:1', minutes: 12));
      h.fail = true;
      await expectLater(h.setWatched('series', 'tt1:1:1', true), throwsStateError);
      expect(h.isWatched('series', 'tt1:1:1'), isFalse);
      expect(h.position('series', 'tt1:1:1'), _minute * 12);
    });

    test('a failed change cannot undo a later one', () async {
      final h = _History();
      await h.load();
      h.fail = true;
      final first = h.setWatched('series', 'tt1:1:1', true);
      await expectLater(first, throwsStateError);
      h.fail = false;
      await h.setWatched('series', 'tt1:1:2', true);
      expect(h.isWatched('series', 'tt1:1:1'), isFalse);
      expect(h.isWatched('series', 'tt1:1:2'), isTrue);
      expect((await _reload()).isWatched('series', 'tt1:1:2'), isTrue);
    });

    test('rapid changes apply in order', () async {
      final h = ViewingHistory();
      await h.load();
      await Future.wait([
        h.setWatched('series', 'tt1:1:1', true),
        h.setWatched('series', 'tt1:1:1', false),
        h.setWatched('series', 'tt1:1:1', true),
      ]);
      expect((await _reload()).isWatched('series', 'tt1:1:1'), isTrue);
    });
  });

  group('removing and clearing', () {
    test('removing one entry keeps its show\'s marks', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      await h.remove('series', 'tt1:1:2');
      expect(h.entries, isEmpty);
      expect((await _reload()).isWatched('series', 'tt1:1:1'), isTrue);
    });

    test('clearing wipes checkpoints, next episodes and marks', () async {
      final h = ViewingHistory();
      await h.load();
      await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
      await h.clear();
      final restored = await _reload();
      expect(restored.entries, isEmpty);
      expect(restored.isWatched('series', 'tt1:1:1'), isFalse);
    });
  });

  group('nextUnwatched', () {
    final now = DateTime(2026, 11, 6);
    final show = [_v(1, 1), _v(1, 2), _v(2, 1), _v(2, 2)];
    Video? after(List<Video> videos, String id, [Set<String> seen = const {}]) =>
        nextUnwatched(videos, id, (v) => seen.contains(v.id), now: now);

    test('the following episode, across a season', () {
      expect(after(show, 'tt1:1:1')?.id, 'tt1:1:2');
      expect(after(show, 'tt1:1:2')?.id, 'tt1:2:1');
    });
    test('skips what is already watched', () {
      expect(after(show, 'tt1:1:1', {'tt1:1:2', 'tt1:2:1'})?.id, 'tt1:2:2');
    });
    test('nothing after the last, after everything watched, or for an unknown episode', () {
      expect(after(show, 'tt1:2:2'), isNull);
      expect(after(show, 'tt1:1:1', {'tt1:1:2', 'tt1:2:1', 'tt1:2:2'}), isNull);
      expect(after(show, 'tt1:9:9'), isNull);
    });
    test('an episode that has not aired does not qualify, one with no date does', () {
      final videos = [_v(1, 1), _v(1, 2, released: now.add(const Duration(days: 2)))];
      expect(after(videos, 'tt1:1:1'), isNull);
      expect(after([_v(1, 1), _v(1, 2, released: now.subtract(const Duration(days: 2)))], 'tt1:1:1')?.id, 'tt1:1:2');
      expect(after([_v(1, 1), _v(1, 2)], 'tt1:1:1')?.id, 'tt1:1:2');
    });
    test('never steps from a regular season into specials', () {
      expect(after([_v(0, 1), _v(1, 1)], 'tt1:1:1'), isNull);
      expect(after([_v(0, 1), _v(0, 2)], 'tt1:0:1')?.id, 'tt1:0:2');
    });
  });

  group('nextUpAfter', () {
    setUp(() async => app.history.load());
    tearDown(() async => app.history.clear());

    test('names the episode as the player would', () async {
      final up = nextUpAfter(_meta([_v(1, 1), _v(1, 2)]), 'tt1:1:1')!;
      expect((up.videoId, up.title, up.subtitle, up.isNext), ('tt1:1:2', 'Show', 'S1 E2 · E2', true));
      expect(up.position, Duration.zero);
    });

    test('skips an episode already marked', () async {
      await app.history.setWatched('series', 'tt1:1:2', true);
      expect(nextUpAfter(_meta([_v(1, 1), _v(1, 2), _v(1, 3)]), 'tt1:1:1')?.videoId, 'tt1:1:3');
    });

    test('a playback without meta has no next episode', () {
      const Playback p = (title: 'Show', subtitle: null, logo: null, poster: null, type: 'anime',
        videoId: 'anilist:1:1', season: null, episode: 1, scope: null, meta: null);
      expect(nextUpFor(p), isNull);
    });
  });

  group('videoToWatch', () {
    final meta = _meta([_v(1, 1), _v(1, 2), _v(1, 3), _v(1, 4), _v(1, 5), _v(1, 6)]);
    Future<Video?> pick(Future<void> Function(ViewingHistory) steps) async {
      final h = ViewingHistory();
      await h.load();
      await steps(h);
      return videoToWatch(meta, h.entries, watched: h.watchedLatestFirst);
    }

    test('after finishing E1, E2 rather than E1 again', () async {
      expect((await pick((h) => h.save(_done('tt1:1:1'), next: _next('tt1:1:2'))))?.id, 'tt1:1:2');
    });

    test('an abandoned early episode does not outrank later finished ones', () async {
      expect((await pick((h) async {
        await h.save(_at('tt1:1:2'));
        await h.save(_done('tt1:1:3'), next: _next('tt1:1:4'));
        await h.save(_done('tt1:1:4'), next: _next('tt1:1:5'));
      }))?.id, 'tt1:1:5');
    });

    test('rewatching an early episode outranks the later next episode', () async {
      expect((await pick((h) async {
        await h.save(_done('tt1:1:5'), next: _next('tt1:1:6'));
        await h.save(_at('tt1:1:2'));
      }))?.id, 'tt1:1:2');
    });

    test('with no entry, the first unwatched episode after the latest mark', () async {
      expect((await pick((h) async {
        await h.setWatched('series', 'tt1:1:5', true);
        await h.setWatched('series', 'tt1:1:3', true);
      }))?.id, 'tt1:1:4');
    });

    test('removing the next card still leaves Watch Now on the next episode', () async {
      expect((await pick((h) async {
        await h.save(_done('tt1:1:1'), next: _next('tt1:1:2'));
        await h.remove('series', 'tt1:1:2');
      }))?.id, 'tt1:1:2');
    });

    test('a show with everything watched has nothing to start', () async {
      expect(await pick((h) async {
        for (var e = 1; e <= 6; e++) { await h.setWatched('series', 'tt1:1:$e', true); }
      }), isNull);
    });

    test('marks on other shows and types are ignored', () async {
      expect((await pick((h) async {
        await h.setWatched('series', 'tt9:1:3', true);
        await h.setWatched('movie', 'tt1:1:3', true);
      }))?.id, 'tt1:1:1');
    });
  });
}
