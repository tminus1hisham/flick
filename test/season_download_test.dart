import 'dart:async';

import 'package:background_downloader/background_downloader.dart';
import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/playback.dart' show Playback;
import 'package:flick/season_download.dart';
import 'package:flick/state.dart';
import 'package:flick/stream_pick.dart';
import 'package:flick/torrent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

AddonStream _torrent(String hash, {String quality = '720p', int seeds = 90, int? fileIdx}) => (
  name: 'Source\n$quality', title: 'Show\n👤 $seeds', infoHash: hash, fileIdx: fileIdx, url: null, externalUrl: null,
  trackers: const [], filename: null, headers: const {}, subtitles: const [], videoSize: null, videoHash: null, bingeGroup: null,
);

AddonStream _direct(String url, {String quality = '720p'}) => (
  name: 'Source\n$quality', title: 'Show', infoHash: null, fileIdx: null, url: url, externalUrl: null,
  trackers: const [], filename: 'ep.mp4', headers: const {'X-Test': '1'}, subtitles: const [], videoSize: 99, videoHash: null, bingeGroup: null,
);

Video _ep(int n, {int season = 1}) =>
    (id: 'tt1:$season:$n', title: 'Ep $n', season: season, episode: n, released: null, thumbnail: null, imdb: null);

Meta _meta(List<Video> videos) => (scope: null, id: 'tt1', type: 'series', name: 'Show', poster: null, background: null,
    logo: null, description: null, releaseInfo: null, runtime: null, imdbRating: null, genres: const [], trailers: const [],
    videos: videos);

TorrentFile _f(int index, String name, [int size = 1000]) => (index: index, name: name, size: size);

class _Engine implements TorrentEngine {
  final added = <String>[], removed = <String>[];
  final ids = <int, String>{};
  final ready = <String>{}, errors = <String>{}, addFails = <String>{};
  final fileLists = <String, List<TorrentFile>>{};
  int next = 1;

  @override
  Future<int> add(String magnet, String dir, {bool downloadOnly = false}) async {
    expect(downloadOnly, isTrue);
    final hash = RegExp(r'btih:([^&]+)').firstMatch(magnet)![1]!.toLowerCase();
    added.add(hash);
    if (addFails.contains(hash)) throw StateError('add failed');
    for (final e in ids.entries) {
      if (e.value == hash) return e.key;
    }
    ids[next] = hash;
    return next++;
  }

  @override
  Future<TorrentStatus?> status(int id) async {
    final hash = ids[id];
    if (hash == null) return null;
    return (name: hash, peers: 1, rate: 0, hasMetadata: ready.contains(hash), error: errors.contains(hash) ? 'broken' : null);
  }

  @override
  Future<List<TorrentFile>> files(int id) async => fileLists[ids[id]] ?? [_f(0, 'Show.mkv')];

  @override
  Future<void> remove(int id, {bool unlessKept = false}) async {
    expect(unlessKept, isTrue);
    removed.add(ids.remove(id)!);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Lists what a real Downloads would list, without a downloader or an engine.
class _Downloads extends Downloads {
  final started = <String>[], enqueued = <String>[];
  Object? refuse;
  bool sawHaptic = false;

  @override
  Future<void> refreshEnvironment() async {}

  @override
  Future<void> start(String magnet, Playback playback, int file,
      {String? poster, List<Subtitle> subtitles = const [], bool quiet = false}) async {
    if (!quiet) sawHaptic = true;
    if (refuse != null) throw refuse!;
    final hash = RegExp(r'btih:([^&]+)').firstMatch(magnet)![1]!.toLowerCase();
    started.add('$hash:$file:${playback.videoId}');
    items.insert(0, Download(hash: hash, magnet: magnet, file: file, playback: playback));
  }

  @override
  Future<void> enqueueStream({required String url, Map<String, String> headers = const {}, required String title,
      String? poster, required Playback playback, List<Subtitle> subtitles = const []}) async {
    if (refuse != null) throw refuse!;
    enqueued.add('$url ${headers['X-Test']} ${playback.videoId}');
    records.add(_record(playback, TaskStatus.enqueued));
  }
}

TaskRecord _record(Playback p, TaskStatus status) => TaskRecord(
    DownloadTask(taskId: 'stream-${p.videoId}', url: 'https://x.test/a',
        metaData: StreamDownload(title: p.title, playback: p).toMetaData()),
    status, 0, 100);

Playback _playback(Video v) => (title: 'Show', subtitle: null, logo: null, poster: null, type: 'series', videoId: v.id,
    season: v.season, episode: v.episode, scope: null, meta: null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Engine engine;
  late _Downloads dl;
  late Downloads old;
  late Map<String, List<AddonStream>> answers;
  late List<String> asked;
  var online = true;

  SeasonDownload season(List<Video> eps, {Duration details = const Duration(milliseconds: 40)}) => SeasonDownload(
      _meta(eps), eps,
      engine: () async => engine, dir: (h) async => 'dl/$h', online: () async => online,
      poll: const Duration(milliseconds: 1), details: details,
      lookup: (p) async {
        asked.add(p.videoId);
        return [for (final s in answers[p.videoId] ?? const <AddonStream>[]) (stream: s, addon: null)];
      });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    engine = _Engine();
    old = downloads;
    downloads = dl = _Downloads();
    answers = {};
    asked = [];
    online = true;
  });
  tearDown(() {
    downloads = old;
    dl.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  test('the quality choice saves and defaults to balanced', () async {
    expect(settings.downloadQuality, DownloadQuality.balanced);
    await settings.saveDownloadQuality(DownloadQuality.best);
    expect(settings.downloadQuality, DownloadQuality.best);
    expect(DownloadQuality.smallest.label, 'Smallest · up to 480p');
  });

  test('a season pack found for one episode is reused for the next', () async {
    engine.ready.addAll(['pack', 'other']);
    engine.fileLists['pack'] = [_f(0, 'Show.S01E01.mkv'), _f(1, 'Show.S01E02.mkv')];
    engine.fileLists['other'] = [_f(0, 'Other.mkv')];
    answers['tt1:1:1'] = [_torrent('pack')];
    answers['tt1:1:2'] = [_torrent('other', seeds: 200), _torrent('pack', seeds: 50)];
    final s = season([_ep(1), _ep(2)]);
    await s.run();
    expect(dl.started, ['pack:0:tt1:1:1', 'pack:1:tt1:1:2']);
    expect(engine.added, isNot(contains('other')));
    expect(s.queued, 2);
    expect(s.done, 2);
    expect(s.total, 2);
    expect(s.missing, isEmpty);
    expect(dl.sawHaptic, isFalse, reason: 'a run gives its own haptic');
  });

  test('three candidates are tried, then the episode is not added and no torrent is left behind', () async {
    engine.addFails.add('a');
    engine.errors.add('b'); // c never gets details; d is never tried
    answers['tt1:1:1'] = [_torrent('a', seeds: 400), _torrent('b', seeds: 300), _torrent('c', seeds: 200), _torrent('d', seeds: 100)];
    final s = season([_ep(1)]);
    await s.run();
    expect(engine.added, ['a', 'b', 'c']);
    expect(engine.ids, isEmpty, reason: 'rejected torrents are removed');
    expect(s.queued, 0);
    expect(s.done, 1);
    expect(s.missing.length, 1);
    expect(s.reasons, contains('tt1:1:1'));
    expect(dl.started, isEmpty);
  });

  test('a direct link is enqueued with its headers and touches no torrent', () async {
    answers['tt1:1:1'] = [_direct('https://x.test/1'), _torrent('t')];
    final s = season([_ep(1)]);
    await s.run();
    expect(dl.enqueued, ['https://x.test/1 1 tt1:1:1']);
    expect(engine.added, isEmpty);
    expect(s.queued, 1);
  });

  test('off Android only direct links are candidates', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    answers['tt1:1:1'] = [_torrent('t', seeds: 500), _direct('https://x.test/1')];
    answers['tt1:1:2'] = [_torrent('t', seeds: 500)];
    final s = season([_ep(1), _ep(2)]);
    await s.run();
    expect(dl.enqueued, ['https://x.test/1 1 tt1:1:1']);
    expect(engine.added, isEmpty);
    expect(s.missing.map((v) => v.id), ['tt1:1:2']);
  });

  test('episodes downloaded or downloading are skipped, a failed one is not', () async {
    dl.items.add(Download(hash: 'h', magnet: 'm', file: 0, playback: _playback(_ep(1)), state: DownloadState.done));
    dl.records.add(_record(_playback(_ep(2)), TaskStatus.running));
    dl.items.add(Download(hash: 'h', magnet: 'm', file: 3, playback: _playback(_ep(4)), state: DownloadState.failed));
    dl.records.add(_record(_playback(_ep(5)), TaskStatus.failed));
    for (final n in [3, 4, 5]) {
      answers['tt1:1:$n'] = [_direct('https://x.test/$n')];
    }
    expect(episodeHeld(dl, 'tt1:1:1', null), isTrue);
    expect(episodeHeld(dl, 'tt1:1:2', null), isTrue);
    expect(episodeHeld(dl, 'tt1:1:4', null), isFalse);
    expect(episodeHeld(dl, 'tt1:1:5', null), isFalse);
    final s = season([_ep(1), _ep(2), _ep(3), _ep(4), _ep(5)]);
    await s.run();
    expect(asked, ['tt1:1:3', 'tt1:1:4', 'tt1:1:5']);
    expect(s.total, 3);
  });

  test('stop ends the run after the current step and queues nothing more', () async {
    final gate = Completer<void>();
    final eps = [_ep(1), _ep(2)];
    final s = SeasonDownload(_meta(eps), eps, engine: () async => engine, online: () async => true,
        lookup: (p) async {
          asked.add(p.videoId);
          await gate.future;
          return [(stream: _direct('https://x.test/1'), addon: null)];
        });
    final run = s.run();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    s.stop();
    gate.complete();
    await run;
    expect(asked, ['tt1:1:1'], reason: 'the second episode is never looked up');
    expect(s.running, isFalse);
  });

  test('stop during details removes the torrent it added', () async {
    answers['tt1:1:1'] = [_torrent('slow')];
    final s = season([_ep(1)], details: const Duration(seconds: 30));
    final run = s.run();
    while (engine.added.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    s.stop();
    await run;
    expect(engine.ids, isEmpty);
    expect(engine.removed, ['slow']);
    expect(s.missing, isEmpty, reason: 'stopped is not failed');
  });

  test('retry runs only the episodes still eligible', () async {
    answers['tt1:1:1'] = [_direct('https://x.test/1')];
    final s = season([_ep(1), _ep(2)]);
    await s.run();
    expect(s.queued, 1);
    expect(s.missing.map((v) => v.id), ['tt1:1:2']);
    answers['tt1:1:2'] = [_direct('https://x.test/2')];
    asked.clear();
    await s.retry();
    expect(asked, ['tt1:1:2']);
    expect(s.queued, 2);
    expect(s.done, 2);
    expect(s.total, 2);
    expect(s.missing, isEmpty);
  });

  test('offline waits before any lookup and counts nothing as failed', () async {
    online = false;
    answers['tt1:1:1'] = [_direct('https://x.test/1')];
    final s = season([_ep(1)]);
    final run = s.run();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.waiting, true);
    expect(asked, isEmpty);
    online = true;
    await run;
    expect(s.waiting, false);
    expect(s.queued, 1);
    expect(s.missing, isEmpty);
  });

  test('a connection lost during the request starts the same episode again', () async {
    final eps = [_ep(1)];
    var calls = 0;
    final s = SeasonDownload(_meta(eps), eps, engine: () async => engine, online: () async => online,
        poll: const Duration(milliseconds: 1),
        lookup: (p) async {
          if (++calls == 1) {
            online = false;
            Timer(const Duration(milliseconds: 20), () => online = true);
            return const [];
          }
          return [(stream: _direct('https://x.test/1'), addon: null)];
        });
    await s.run();
    expect(calls, 2);
    expect(s.queued, 1);
    expect(s.missing, isEmpty);
  });

  test('a candidate that fails while offline is not counted against its episode', () async {
    answers['tt1:1:1'] = [_torrent('x')];
    final s = season([_ep(1)], details: const Duration(milliseconds: 10));
    final run = s.run();
    while (engine.added.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    online = false; // the only candidate runs out of time offline
    await Future<void>.delayed(const Duration(milliseconds: 30));
    engine.ready.add('x');
    online = true;
    await run;
    expect(s.queued, 1);
    expect(s.missing, isEmpty);
    expect(engine.added.length, greaterThan(1), reason: 'the same candidate was tried again');
  });

  test('the quality cap, and a release with no readable resolution', () async {
    Future<List<String>> pick(DownloadQuality q) async {
      await settings.saveDownloadQuality(q);
      dl.enqueued.clear();
      dl.records.clear();
      answers['tt1:1:1'] = [
        _direct('https://x.test/2160', quality: '2160p'), _direct('https://x.test/1080', quality: '1080p'),
        _direct('https://x.test/720', quality: '720p'), _direct('https://x.test/480', quality: '480p'),
        _direct('https://x.test/unknown', quality: ''),
      ];
      await season([_ep(1)]).run();
      return dl.enqueued;
    }

    expect(await pick(DownloadQuality.balanced), ['https://x.test/720 1 tt1:1:1']);
    expect(await pick(DownloadQuality.smallest), ['https://x.test/480 1 tt1:1:1']);
    expect(await pick(DownloadQuality.best), ['https://x.test/1080 1 tt1:1:1']);
    answers['tt1:1:1'] = [_direct('https://x.test/unknown', quality: '')];
    dl.records.clear();
    final s = season([_ep(1)]);
    await s.run();
    expect(s.missing.length, 1, reason: 'unknown resolution is not a candidate');
  });

  group('the right file', () {
    Future<SeasonDownload> one(AddonStream stream, List<TorrentFile> files, {Video? ep}) async {
      engine.ready.add('t');
      engine.fileLists['t'] = files;
      final v = ep ?? _ep(2);
      answers[v.id] = [stream];
      final s = season([v]);
      await s.run();
      return s;
    }

    test('a fileIdx the names surely contradict is rejected', () async {
      final s = await one(_torrent('t', fileIdx: 0), [_f(0, 'Show.S01E01.mkv'), _f(1, 'Show.S01E02.mkv')]);
      expect(dl.started, isEmpty);
      expect(s.missing.length, 1);
    });

    test('a fileIdx the names agree with, or cannot judge, is trusted', () async {
      var s = await one(_torrent('t', fileIdx: 1), [_f(0, 'Show.S01E01.mkv'), _f(1, 'Show.S01E02.mkv')]);
      expect(dl.started, ['t:1:tt1:1:2']);
      expect(s.queued, 1);
      engine.ids.clear();
      dl.started.clear();
      dl.items.clear();
      s = await one(_torrent('t', fileIdx: 1), [_f(0, 'a.mkv'), _f(1, 'b.mkv')]);
      expect(dl.started, ['t:1:tt1:1:2']);
      expect(s.queued, 1);
    });

    test('a fileIdx that is not a video is rejected', () async {
      final s = await one(_torrent('t', fileIdx: 1), [_f(0, 'Show.mkv'), _f(1, 'Show.nfo')]);
      expect(s.missing.length, 1);
    });

    test('with no fileIdx, an unsure guess is no download', () async {
      final s = await one(_torrent('t'), [_f(0, 'a.mkv'), _f(1, 'b.mkv', 2000)]);
      expect(dl.started, isEmpty);
      expect(s.missing.length, 1);
      expect(engine.ids, isEmpty);
    });

    test('with no fileIdx, a unique match or the only video is sure', () async {
      var s = await one(_torrent('t'), [_f(0, 'Show.S01E01.mkv'), _f(1, 'Show.S01E02.mkv')]);
      expect(dl.started, ['t:1:tt1:1:2']);
      dl.items.clear();
      dl.started.clear();
      s = await one(_torrent('t'), [_f(0, 'whatever.mkv')]);
      expect(dl.started, ['t:0:tt1:1:2']);
      expect(s.queued, 1);
    });

    test('a special is matched as season 0', () async {
      final s = await one(_torrent('t'), [_f(0, 'Show.S00E01.mkv'), _f(1, 'Show.S01E01.mkv')], ep: _ep(1, season: 0));
      expect(dl.started, ['t:0:tt1:0:1']);
      expect(s.queued, 1);
    });

    test('a file holding two episodes serves only the first', () async {
      engine.ready.add('t');
      engine.fileLists['t'] = [_f(0, 'Show.S01E01E02.mkv')];
      answers['tt1:1:1'] = [_torrent('t')];
      answers['tt1:1:2'] = [_torrent('t')];
      final s = season([_ep(1), _ep(2)]);
      await s.run();
      expect(dl.started, ['t:0:tt1:1:1']);
      expect(s.missing.map((v) => v.id), ['tt1:1:2']);
    });
  });

  test('storage full ends the run and later episodes are not tried', () async {
    engine.ready.add('t');
    engine.fileLists['t'] = [_f(0, 'Show.S01E01.mkv', 1000), _f(1, 'Show.S01E02.mkv', 1000)];
    dl.freeBytes = 500;
    answers['tt1:1:1'] = [_torrent('t')];
    answers['tt1:1:2'] = [_torrent('t')];
    final s = season([_ep(1), _ep(2)]);
    await s.run();
    expect(s.storageFull, true);
    expect(asked, ['tt1:1:1']);
    expect(dl.started, isEmpty);
    expect(s.missing, isEmpty);
    expect(engine.ids, isEmpty);
  });

  test('a storage error from the downloader ends the run too', () async {
    dl.refuse = StateError('No space left on device');
    answers['tt1:1:1'] = [_direct('https://x.test/1')];
    answers['tt1:1:2'] = [_direct('https://x.test/2')];
    final s = season([_ep(1), _ep(2)]);
    await s.run();
    expect(s.storageFull, true);
    expect(asked, ['tt1:1:1']);
  });

  test('a second run while one is going does nothing', () async {
    answers['tt1:1:1'] = [_direct('https://x.test/1')];
    final s = season([_ep(1)]);
    await Future.wait([s.run(), s.run()]);
    expect(asked, ['tt1:1:1']);
    expect(dl.enqueued.length, 1);
    expect(s.queued, 1);
  });
}
