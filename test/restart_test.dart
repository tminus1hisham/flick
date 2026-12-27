import 'dart:convert';

import 'package:flick/addons.dart';
import 'package:flick/backup.dart';
import 'package:flick/history.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/watch_now.dart';
import 'package:flick/state.dart' as app;
import 'package:flick/upnext.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Video episode(int n, {DateTime? released}) => (id: 'tt1:1:$n', title: 'Episode $n', season: 1,
  episode: n, released: released, thumbnail: null, imdb: null);
Meta show(List<Video> episodes) => (id: 'tt1', type: 'series', name: 'Show', poster: null,
  background: null, logo: null, description: null, scope: null, releaseInfo: null, runtime: null,
  imdbRating: null, credits: null, genres: [], trailers: [], videos: episodes);
WatchProgress checkpoint(String id, {bool finished = false, ContentScope? scope}) => WatchProgress(
  type: 'series', videoId: id, scope: scope, title: 'Show', position: Duration(seconds: finished ? 100 : 10),
  duration: const Duration(seconds: 100));
WatchProgress cursor(String id, {ContentScope? scope}) => WatchProgress(type: 'series', videoId: id,
  scope: scope, title: 'Show', position: Duration.zero, duration: Duration.zero, isNext: true);

class FailingHistory extends ViewingHistory {
  bool fail = false;
  @override
  Future<bool> store(String key, String value) => fail ? Future.value(false) : super.store(key, value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app.history = ViewingHistory();
    await app.history.load();
  });

  test('restart retains marks and other titles, resumes after relaunch and advances through seen episodes', () async {
    final h = app.history;
    final meta = show([episode(1), episode(2), episode(3)]);
    for (final v in meta.videos) { await h.setWatched('series', v.id, true); }
    await h.save(checkpoint('tt2:1:1'));
    await h.startRestart(meta.id, cursor('tt1:1:1'), meta.videos.map((v) => v.id));
    expect(h.isWatched('series', 'tt1:1:1'), isTrue);
    expect(h.entry('series', 'tt2:1:1'), isNotNull);
    expect(nextUpAfter(meta, 'tt1:1:1')?.videoId, 'tt1:1:2');
    await h.save(checkpoint('tt1:1:1', finished: true), next: nextUpAfter(meta, 'tt1:1:1'), restartTitleId: meta.id);
    await h.load();
    expect(h.restartCursor('series', 'tt1')?.videoId, 'tt1:1:2');
    expect(videoToWatch(meta, h.entries, watched: h.watchedLatestFirst)?.id, 'tt1:1:2');
    await h.save(checkpoint('tt1:1:2', finished: true), next: nextUpAfter(meta, 'tt1:1:2'), restartTitleId: meta.id);
    await h.save(checkpoint('tt1:1:3', finished: true), next: nextUpAfter(meta, 'tt1:1:3'), restartTitleId: meta.id);
    await h.load();
    expect(h.restartCursor('series', meta.id), isNull);
    expect(h.entries.where((p) => p.videoId.startsWith('tt1:')), isEmpty);
    expect(h.isWatched('series', 'tt1:1:2'), isTrue);
  });

  test('manual episode choice replaces the restart cursor without removing watched marks', () async {
    final h = app.history;
    await h.setWatched('series', 'tt1:1:2', true);
    await h.startRestart('tt1', cursor('tt1:1:1'), ['tt1:1:1', 'tt1:1:2']);
    await h.startRestart('tt1', cursor('tt1:1:2'), ['tt1:1:1', 'tt1:1:2']);
    expect(h.restartCursor('series', 'tt1')?.videoId, 'tt1:1:2');
    expect(h.entry('series', 'tt1:1:1'), isNull);
    expect(h.isWatched('series', 'tt1:1:2'), isTrue);
  });

  test('failed restart write restores cursor and existing checkpoint', () async {
    final h = FailingHistory(); await h.load();
    await h.save(checkpoint('tt1:1:2'));
    h.fail = true;
    await expectLater(h.startRestart('tt1', cursor('tt1:1:1'), ['tt1:1:1', 'tt1:1:2']), throwsStateError);
    expect(h.restartCursor('series', 'tt1'), isNull);
    expect(h.position('series', 'tt1:1:2'), const Duration(seconds: 10));
  });

  test('custom episode IDs and cursors remain scoped to their provider', () async {
    const a = (provider: 'a', titleId: 'show'), b = (provider: 'b', titleId: 'show');
    final h = app.history;
    await h.save(checkpoint('episode', scope: b));
    await h.startRestart('show', cursor('episode', scope: a), ['episode']);
    await h.load();
    expect(h.restartCursor('series', 'show', scope: a)?.scope, a);
    expect(h.restartCursor('series', 'show', scope: b), isNull);
    expect(h.position('series', 'episode', scope: b), const Duration(seconds: 10));
  });

  test('restart cursors participate in backup, older restore and clear history', () async {
    final h = app.history;
    await h.startRestart('tt1', cursor('tt1:1:1'), ['tt1:1:1']);
    final prefs = await SharedPreferences.getInstance();
    final backup = captureBackup(prefs);
    expect(backup['seriesRestarts'], isA<String>());
    await h.clear();
    await applyBackup(backup);
    expect(h.restartCursor('series', 'tt1'), isNotNull);
    await applyBackup({});
    expect(h.restartCursor('series', 'tt1'), isNull);
    prefs.setString('seriesRestarts', jsonEncode([{'titleId': 'tt1', 'progress': {}}, 'broken']));
    await h.load();
    expect(h.restartCursor('series', 'tt1'), isNull);
  });

  test('a custom series keeps its parent scope when its episode has a canonical identity', () async {
    const owner = (provider: 'custom-addon', titleId: 'custom-show');
    final h = app.history;
    await h.startRestart('custom-show', cursor('tt1:1:1'), ['tt1:1:1'], titleScope: owner);
    await h.load();
    expect(h.restartCursor('series', 'custom-show', scope: owner)?.videoId, 'tt1:1:1');
    expect(h.restartCursor('series', 'custom-show'), isNull);
    await h.save(checkpoint('tt1:1:1'), restartTitleId: 'custom-show', restartScope: owner);
    await h.load();
    expect(h.restartCursor('series', 'custom-show', scope: owner)?.position, const Duration(seconds: 10));
  });

  test('beginning ignores specials and unreleased episodes, next stops before future episodes', () {
    final future = DateTime.now().add(const Duration(days: 5));
    final special = (id: 'tt1:0:1', title: 'Special', season: 0, episode: 1, released: null, thumbnail: null, imdb: null);
    expect(firstReleasedVideo([special, episode(2, released: future), episode(1)])?.id, 'tt1:1:1');
    expect(nextReleasedVideo([episode(1), episode(2, released: future)], 'tt1:1:1'), isNull);
  });
}
