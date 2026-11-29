import 'dart:async';

import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/resume_source.dart';
import 'package:flick/moviepire.dart';
import 'package:flick/playback.dart' show Playback;
import 'package:flick/state.dart';
import 'package:flick/stream_memory.dart';
import 'package:flick/stream_pick.dart';
import 'package:flick/stream_start.dart';
import 'package:flick/torrent.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

AddonStream _torrent(String hash, {String quality = '1080p', int seeds = 90, int? fileIdx, String? group, String? size}) => (
  name: 'Source\n$quality', title: 'Film\n👤 $seeds${size == null ? '' : ' 💾 $size'}', infoHash: hash, fileIdx: fileIdx, url: null, externalUrl: null,
  trackers: const [], filename: null, headers: const {}, subtitles: const [], videoSize: null, videoHash: null, bingeGroup: group,
);

AddonStream _direct(String url, {String quality = '720p'}) => (
  name: 'Source\n$quality', title: 'Film', infoHash: null, fileIdx: null, url: url, externalUrl: null,
  trackers: const [], filename: 'film.mp4', headers: const {'X-Test': '1'}, subtitles: const [], videoSize: 99, videoHash: 'h', bingeGroup: null,
);

final _addon = Addon({'id': 'org.test', 'name': 'Test', 'resources': const []}, 'https://example.invalid');

class _Addons extends Addons {
  _Addons(this.found);
  final List<AddonStream> found;
  int lookups = 0;
  @override
  List<Addon> streamSources(String type, String videoId) => found.isEmpty ? const [] : [_addon];
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async {
    lookups++;
    return found;
  }
}

class _ResumeAddons extends _Addons {
  _ResumeAddons(super.found);
  bool enabled = true;
  @override
  List<Addon> get active => enabled ? [_addon] : [];
}

final _moviepire = Addon({'id': moviepireId, 'name': 'Moviepire', 'resources': const []}, 'https://moviepire.sc', bundled: true);

class _MoviepireAddons extends _Addons {
  _MoviepireAddons(super.found, {this.fresh = const []});
  final List<AddonStream> fresh;
  final asked = <Addon>[];
  int resolved = 0;
  bool enabled = true;
  @override
  bool isEnabled(Addon a) => enabled;
  @override
  List<Addon> streamSources(String type, String videoId) => [_moviepire, _addon];
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) {
    asked.add(a);
    return super.streams(a, type, videoId);
  }
  @override
  Future<List<AddonStream>> moviepireStreams(String type, String videoId, {required Object owner}) async {
    resolved++;
    return fresh;
  }
}

/// A torrent engine scripted per info-hash: how it answers status and what files it has.
class _Engine implements TorrentEngine {
  final added = <String>[], removed = <String>[], released = <String>[], stopped = <String>[], streamed = <String>[];
  final ids = <int, String>{};
  final ready = <String>{}, failing = <String>{}, errors = <String>{}, empty = <String>{}, finished = <String>{};
  // Has its metadata but no peer yet: alive, still slow.
  final known = <String>{};
  // Released without ever streaming: a race loser or a warmed torrent, kept 60 s by the real engine.
  final parked = <String>[];
  final _streamedIds = <int>{};
  var videoFiles = <TorrentFile>[(index: 0, name: 'film.mp4', size: 1000)];
  int next = 1;
  int maxLive = 0;
  int get live => ids.length;

  String _hash(String magnet) => RegExp(r'btih:([^&]+)').firstMatch(magnet)![1]!;

  @override
  Future<int> add(String magnet, String dir, {bool downloadOnly = false}) async {
    final hash = _hash(magnet).toLowerCase();
    added.add(hash);
    if (failing.contains(hash)) throw StateError('add failed');
    // Like the native engine: a live torrent comes back under the same id.
    for (final e in ids.entries) {
      if (e.value == hash) return e.key;
    }
    final id = next++;
    ids[id] = hash;
    if (live > maxLive) maxLive = live;
    return id;
  }

  @override
  Future<TorrentStatus?> status(int id) async {
    final hash = ids[id];
    if (hash == null) return null;
    return (name: hash, peers: ready.contains(hash) ? 5 : 0, rate: 0, hasMetadata: ready.contains(hash) || finished.contains(hash) || known.contains(hash),
        error: errors.contains(hash) ? 'broken' : null);
  }

  @override
  Future<List<TorrentFile>> files(int id) async => empty.contains(ids[id]) ? const [] : videoFiles;

  @override
  Future<String> stream(int id, int file) async {
    streamed.add('${ids[id]}:$file');
    _streamedIds.add(id);
    return 'http://127.0.0.1/$id/$file';
  }

  @override
  Future<void> remove(int id, {bool unlessKept = false}) async {
    expect(unlessKept, isTrue, reason: 'a race must never delete a kept download');
    removed.add(ids.remove(id)!);
  }

  @override
  Future<TorrentProgress?> downloadStatus(int id) async =>
      finished.contains(ids[id]) ? const TorrentProgress(downloaded: 1, total: 1, done: true, path: '/film.mp4') : null;

  @override
  Future<void> stopStream(int id) async => stopped.add(ids[id]!);

  @override
  Future<void> release(int id) async => (_streamedIds.contains(id) ? released : parked).add(ids.remove(id)!);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const Playback _movie = (title: 'Film', subtitle: null, logo: null, poster: null, type: 'movie', videoId: 'tt1',
    season: null, episode: null, scope: null, meta: null);
const Playback _episode = (title: 'Show', subtitle: 'S1 E2', logo: null, poster: null, type: 'series', videoId: 'tt1:1:2',
    season: 1, episode: 2, scope: null, meta: null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Engine engine;

  var clock = DateTime(2026);
  StreamStarter starter({Playback playback = _movie, AddonStream? first, Duration window = const Duration(milliseconds: 15)}) =>
      StreamStarter(playback, first: first, addon: first == null ? null : _addon, engine: () async => engine,
          dir: () async => (path: 'dir', delete: () async {}), window: window, poll: const Duration(milliseconds: 1),
          now: () => clock);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    device.tv = false;
    engine = _Engine();
  });
  tearDown(() => addons = Addons());

  test('exact resume refreshes its provider and Retry stays on that server', () async {
    final fake = _ResumeAddons([_direct('https://fresh.test/token')]);
    addons = fake;
    final source = addonResumeSource(_direct('https://expired.test/token'), _addon)!;
    final s = StreamStarter(_movie, resume: source);
    expect((await s.start())!.url, 'https://fresh.test/token');
    expect(s.checkpointSource, source);
    expect(await s.start(), isNull);
    s.reset();
    expect((await s.start())!.url, 'https://fresh.test/token');
    expect(fake.lookups, 2);
    await s.close();
  });

  test('removed provider and ambiguous server fail without automatic fallback', () async {
    final fake = _ResumeAddons([_direct('https://fresh.test/1'), _direct('https://fresh.test/2')]);
    addons = fake;
    final source = addonResumeSource(_direct('https://expired.test/token'), _addon)!;
    final s = StreamStarter(_movie, resume: source);
    await expectLater(s.start(), throwsStateError);
    expect(fake.lookups, 1);
    fake.enabled = false;
    s.reset();
    await expectLater(s.start(), throwsStateError);
    expect(fake.lookups, 1);
    await s.close();
  });

  test('exact torrent resume uses the recorded file and never guesses another one', () async {
    addons = _ResumeAddons([_torrent('abc')]);
    engine.ready.add('abc');
    engine.videoFiles = [(index: 0, name: 'wrong.mp4', size: 2000), (index: 7, name: 'right.mp4', size: 1000)];
    final s = StreamStarter(_movie, resume: ResumeSource('torrent', 'abc', provider: _addon.scopeId, file: 7),
      engine: () async => engine, dir: () async => (path: 'dir', delete: () async {}),
      window: const Duration(seconds: 1), poll: const Duration(milliseconds: 1));
    expect((await s.start())!.fileIndex, 7);
    expect(engine.streamed, ['abc:7']);
    expect(s.checkpointSource!.file, 7);
    await s.close();
    final missing = StreamStarter(_movie, resume: ResumeSource('torrent', 'abc', provider: _addon.scopeId, file: 9),
      engine: () async => engine, dir: () async => (path: 'dir', delete: () async {}),
      window: const Duration(seconds: 1), poll: const Duration(milliseconds: 1));
    expect(await missing.start(), isNull);
    expect(engine.streamed, ['abc:7']);
    await missing.close();
  });

  test('a direct link starts at once, with its headers, and asks nothing about torrents', () async {
    addons = _Addons([_direct('https://x.test/a'), _torrent('t1')]);
    final s = starter()..confirmTorrents = () async => fail('direct links need no notice');
    final started = await s.start();
    expect(started!.url, 'https://x.test/a');
    expect(started.headers, {'X-Test': '1'});
    expect(started.filename, 'film.mp4');
    expect(started.size, 99);
    expect(started.torrent, isNull);
    expect(engine.added, isEmpty);
  });

  test('the first torrent with details and a peer wins; the others are released, not deleted', () async {
    addons = _Addons([_torrent('a', seeds: 300), _torrent('b', seeds: 200), _torrent('c', seeds: 100), _torrent('d', seeds: 50)]);
    engine.ready.add('b');
    // A real clock: on a loaded machine a tiny window can close before the first poll, starting a second round.
    final s = starter(window: const Duration(seconds: 5));
    final started = await s.start();
    expect(engine.added, ['a', 'b', 'c'], reason: 'at most $raceSize race at once');
    expect(engine.streamed, ['b:0']);
    expect(engine.parked..sort(), ['a', 'c']);
    expect(engine.removed, isEmpty, reason: 'beaten is not broken: a later round or Retry finds them warm');
    expect(started!.url, startsWith('http://127.0.0.1/'));
    expect(started.torrent!.id, 2);
    expect(started.addon, _addon);
    expect(s.current, same(started));
    expect(engine.live, 1);
  });

  test('a slow round gives way to the next three torrents', () async {
    addons = _Addons([for (final (i, h) in ['a', 'b', 'c', 'd', 'e'].indexed) _torrent(h, seeds: 500 - i)]);
    engine.ready.add('e');
    final started = await starter().start();
    expect(engine.added, ['a', 'b', 'c', 'd', 'e']);
    expect(engine.streamed, ['e:0']);
    expect(started, isNotNull);
    expect(engine.live, 1);
  });

  test('nothing works: null, with every torrent cleaned up', () async {
    addons = _Addons([for (final h in ['a', 'b', 'c', 'd']) _torrent(h)]);
    final s = starter();
    expect(await s.start(), isNull);
    expect(s.current, isNull);
    expect(engine.live, 0);
    expect(engine.added.length, 4);
    expect(engine.removed, isEmpty, reason: 'slow torrents are released for 60 s, so Retry is not a cold start');
    expect(engine.parked.length, 4);
  });

  test('a tapped release that shows life keeps its turn past the usual window', () async {
    addons = _Addons([_torrent('other')]);
    engine.ready.add('other');
    engine.known.add('slow');
    final s = starter(first: _torrent('slow'), window: const Duration(milliseconds: 80));
    final pending = s.start();
    // Past the usual window, inside the patient one.
    await Future<void>.delayed(const Duration(milliseconds: 120));
    engine.ready.add('slow');
    final started = await pending;
    expect(started!.stream.infoHash, 'slow');
    expect(engine.added, ['slow'], reason: 'no lookup while it was still coming');
  });

  test('a tapped release with nothing at all still moves on after the usual window', () async {
    addons = _Addons([_torrent('other')]);
    engine.ready.add('other');
    final started = await starter(first: _torrent('dead')).start();
    expect(started!.stream.infoHash, 'other');
    expect(engine.parked, ['dead']);
  });

  group('warming the next episode', () {
    test('adds its torrent without streaming it, and releases it on close', () async {
      addons = _Addons([_torrent('now')]);
      engine.ready.add('now');
      final s = starter(playback: _episode);
      await s.start();
      await s.warm(_torrent('next'));
      expect(engine.added, ['now', 'next']);
      expect(engine.streamed, ['now:0'], reason: 'only added: metadata and peers, no pieces');
      await s.close();
      expect(engine.released, ['now']);
      expect(engine.parked, ['next'], reason: 'the next start re-adds it, which cancels the 60 s removal');
      expect(engine.removed, isEmpty);
    });

    test('a season pack already playing is not added twice or released early', () async {
      addons = _Addons([_torrent('pack')]);
      engine.ready.add('pack');
      final s = starter(playback: _episode);
      await s.start();
      await s.warm(_torrent('PACK'));
      await s.close();
      expect(engine.released, ['pack'], reason: 'released once, as the playing torrent');
      expect(engine.parked, isEmpty);
    });

    test('nothing is warmed before a torrent plays (the notice may not be answered) or after closing', () async {
      addons = _Addons([_direct('https://cdn.test/a.mp4')]);
      final s = starter(playback: _episode);
      await s.start();
      await s.warm(_torrent('next'));
      expect(engine.added, isEmpty);
      await s.close();
      await s.warm(_torrent('next'));
      expect(engine.added, isEmpty);
    });
  });

  test('a torrent that fails to add, reports an error or has no video drops out of the race', () async {
    addons = _Addons([_torrent('add', seeds: 400), _torrent('err', seeds: 300), _torrent('none', seeds: 200), _torrent('ok', seeds: 100)]);
    engine.failing.add('add');
    engine.errors.add('err');
    engine.ready.addAll(['err', 'none', 'ok']);
    engine.empty.add('none');
    final started = await starter().start();
    expect(engine.streamed, ['ok:0']);
    expect(started, isNotNull);
    expect(engine.live, 1);
  });

  group('the release that worked', () {
    const next = (title: 'Show', subtitle: 'S1 E3', logo: null, poster: null, type: 'series', videoId: 'tt1:1:3',
        season: 1, episode: 3, scope: null, meta: null);

    test('held for two minutes, it goes alone first on the next episode of the show', () async {
      addons = _Addons([_torrent('a', seeds: 300), _torrent('pack', seeds: 100, fileIdx: 1)]);
      engine.ready.add('pack');
      final first = starter(playback: _episode, window: const Duration(seconds: 5));
      expect((await first.start())!.stream.infoHash, 'pack');
      clock = clock.add(rememberAfter);
      await first.close();

      engine = _Engine()..ready.addAll(['a', 'pack']);
      addons = _Addons([_torrent('a', seeds: 300), _torrent('b', seeds: 200), _torrent('pack', seeds: 100, fileIdx: 2)]);
      final started = await starter(playback: next, window: const Duration(seconds: 5)).start();
      expect(engine.added, ['pack'], reason: 'no race');
      expect(started!.stream.fileIdx, 2);
    });

    test('a stream left sooner is not remembered', () async {
      addons = _Addons([_torrent('a', seeds: 300), _torrent('pack', seeds: 100)]);
      engine.ready.add('pack');
      final first = starter(playback: _episode, window: const Duration(seconds: 5));
      await first.start();
      clock = clock.add(rememberAfter - const Duration(seconds: 1));
      await first.close();
      expect(settings.streamMark(titleKey(_episode)), isNull);
    });

    test('the same release group from the same source is recognised under a new torrent', () async {
      await settings.saveStreamMark(titleKey(next), markOf(_torrent('e2', group: 'g|1080p|NTb'), _addon));
      addons = _Addons([_torrent('a', seeds: 300), _torrent('e3', seeds: 20, group: 'g|1080p|NTb')]);
      engine.ready.addAll(['a', 'e3']);
      await starter(playback: next, window: const Duration(seconds: 5)).start();
      expect(engine.added, ['e3']);
    });

    test('when it fails it is forgotten, and the full race still runs', () async {
      await settings.saveStreamMark(titleKey(_movie), (hash: 'dead', group: null, source: null));
      addons = _Addons([for (final h in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i']) _torrent(h), _torrent('dead', seeds: 20)]);
      engine.ready.add('i');
      final started = await starter().start();
      expect(engine.added.first, 'dead');
      expect(started!.stream.infoHash, 'i', reason: 'three rounds of three after the remembered one');
      expect(settings.streamMark(titleKey(_movie)), isNull);
    });

    test('above the Maximum quality it is not promoted', () async {
      await settings.saveStreamMark(titleKey(_movie), (hash: 'big', group: null, source: null));
      await settings.saveMaxQuality('720p');
      addons = _Addons([_torrent('big'), _torrent('small', quality: '720p')]);
      engine.ready.addAll(['big', 'small']);
      final started = await starter(window: const Duration(seconds: 5)).start();
      expect(started!.stream.infoHash, 'small');
    });

    test('titleKey gives every episode its show, and keeps providers apart', () {
      expect(titleKey(_episode), titleKey(next));
      expect(titleKey(_episode), isNot(titleKey(_movie)));
      const kitsu = (title: 'A', subtitle: null, logo: null, poster: null, type: 'series', videoId: 'kitsu:12:4',
          season: null, episode: 4, scope: null, meta: null);
      expect(titleKey(kitsu), '|series|kitsu:12');
    });
  });

  test('a tapped stream goes alone first, without any lookup', () async {
    final fake = _Addons([_torrent('other')]);
    addons = fake;
    engine.ready.add('tapped');
    final started = await starter(first: _torrent('tapped')).start();
    expect(engine.added, ['tapped']);
    expect(fake.lookups, 0);
    expect(started!.stream.infoHash, 'tapped');
  });

  test('a tapped stream that fails falls back to the ranked list, without trying it twice', () async {
    final tapped = _torrent('tapped');
    addons = _Addons([tapped, _torrent('other')]);
    engine.ready.add('other');
    final started = await starter(first: tapped).start();
    expect(engine.added, ['tapped', 'other']);
    expect(started!.stream.infoHash, 'other');
  });

  test('declining the notice connects nothing and stops', () async {
    addons = _Addons([_torrent('a')]);
    engine.ready.add('a');
    final s = starter()..confirmTorrents = () async => false;
    expect(await s.start(), isNull);
    expect(s.declined, isTrue);
    expect(engine.added, isEmpty);
  });

  test('the notice is answered before the first add', () async {
    addons = _Addons([_torrent('a')]);
    engine.ready.add('a');
    final s = starter()..confirmTorrents = () async {
      expect(engine.added, isEmpty);
      return true;
    };
    expect(await s.start(), isNotNull);
  });

  test('closing mid-race cancels it and removes every torrent', () async {
    addons = _Addons([_torrent('a'), _torrent('b')]);
    final s = starter(window: const Duration(seconds: 30));
    final pending = s.start();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(engine.live, 2);
    await s.close();
    expect(await pending.timeout(const Duration(seconds: 2)), isNull);
    expect(engine.live, 0);
    expect(s.current, isNull);
  });

  test('a late winner after closing never counts', () async {
    addons = _Addons([_torrent('a')]);
    final s = starter(window: const Duration(seconds: 30));
    final pending = s.start();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await s.close();
    engine.ready.add('a');
    expect(await pending.timeout(const Duration(seconds: 2)), isNull);
    expect(engine.streamed, isEmpty);
  });

  test('a switch keeps the old torrent until retired, and never steps up in quality', () async {
    addons = _Addons([_torrent('hd', quality: '1080p'), _torrent('uhd', quality: '4k'), _torrent('sd', quality: '720p')]);
    engine.ready.addAll(['hd', 'sd', 'uhd']);
    final s = starter();
    final first = await s.start();
    expect(first!.stream.infoHash, 'hd');
    final second = await s.start(maxQuality: qualityRank('1080p'));
    expect(second!.stream.infoHash, 'sd', reason: '4K is above what was playing');
    expect(engine.released, isEmpty, reason: 'the old stream plays until the player moves');
    await s.retirePrevious();
    expect(engine.released, ['hd']);
    expect(engine.stopped, ['hd']);
    await s.close();
    expect(engine.released, ['hd', 'sd']);
    await s.close();
    expect(engine.released, ['hd', 'sd'], reason: 'closing twice is safe');
  });

  group('the viewer choosing a quality', () {
    test('lists each quality once, highest first, without Unknown', () async {
      addons = _Addons([_torrent('a', quality: '720p'), _torrent('b', quality: '1080p'), _torrent('c', quality: '720p'),
        _torrent('d', quality: 'Unknown'), _direct('https://d.test/x', quality: '480p')]);
      expect(await starter().qualities(), ['1080p', '720p', '480p']);
    });

    test('loads the best stream at that quality while the old one plays, and nothing else', () async {
      addons = _Addons([_torrent('hd', quality: '1080p'), _torrent('big', quality: '720p', seeds: 90, size: '4 GB'),
        _torrent('small', quality: '720p', seeds: 60, size: '1 GB'), _torrent('sd', quality: '480p')]);
      engine.ready.addAll(['hd', 'big', 'small', 'sd']);
      final s = starter();
      expect((await s.start())!.stream.infoHash, 'hd');
      engine.added.clear();
      final picked = await s.start(quality: '720p');
      expect(picked!.stream.infoHash, 'small', reason: 'more seeders per GB');
      expect(engine.added.toSet(), {'small', 'big'}, reason: 'only 720p races');
      expect(engine.released, isEmpty, reason: 'the old stream plays until the player moves');
      await s.retirePrevious();
      expect(engine.released, ['hd']);
      await s.close();
    });

    test('null once every stream at that quality has been tried', () async {
      addons = _Addons([_torrent('hd', quality: '1080p'), _torrent('sd', quality: '720p')]);
      engine.ready.add('hd');
      engine.failing.add('sd');
      final s = starter();
      await s.start();
      expect(await s.start(quality: '720p'), isNull);
      expect(s.current!.stream.infoHash, 'hd', reason: 'what was playing stays');
      await s.close();
    });

    test('a quality may go past the automatic limit: the viewer chose it', () async {
      addons = _Addons([_torrent('hd', quality: '1080p'), _torrent('uhd', quality: '4k')]);
      engine.ready.addAll(['hd', 'uhd']);
      final s = starter();
      await s.start();
      expect((await s.start(quality: '4K'))!.stream.infoHash, 'uhd');
      await s.close();
    });

    test("works after an exact resume, playing the new torrent's own file", () async {
      addons = _ResumeAddons([_torrent('abc', quality: '1080p'), _torrent('sd', quality: '720p', fileIdx: 0)]);
      engine.ready.addAll(['abc', 'sd']);
      engine.videoFiles = [(index: 0, name: 'film.mp4', size: 1000), (index: 7, name: 'old.mp4', size: 900)];
      final s = StreamStarter(_movie, resume: ResumeSource('torrent', 'abc', provider: _addon.scopeId, file: 7),
        engine: () async => engine, dir: () async => (path: 'dir', delete: () async {}),
        window: const Duration(seconds: 1), poll: const Duration(milliseconds: 1));
      expect((await s.start())!.fileIndex, 7);
      final switched = await s.start(quality: '720p');
      expect(switched!.stream.infoHash, 'sd');
      expect(switched.fileIndex, 0);
      await s.close();
    });
  });

  test('Retry winning with the torrent already playing must not stop its own stream', () async {
    addons = _Addons([_torrent('a')]);
    engine.ready.add('a');
    final s = starter();
    final first = await s.start();
    s.reset();
    final again = await s.start();
    expect(again!.torrent!.id, first!.torrent!.id);
    await s.retirePrevious();
    expect(engine.stopped, isEmpty);
    expect(engine.released, isEmpty);
    expect(engine.removed, isEmpty);
    await s.close();
    expect(engine.released, ['a'], reason: 'released once, on the way out');
  });

  test('a race never deletes the torrent that is playing, whatever case its hash arrives in', () async {
    addons = _Addons([_torrent('abc', seeds: 300), _torrent('ABC', seeds: 200), _torrent('new', seeds: 100)]);
    engine.ready.addAll(['abc', 'new']);
    final s = starter();
    expect((await s.start())!.stream.infoHash, 'abc');
    expect((await s.start())!.stream.infoHash, 'new');
    expect(engine.removed, isNot(contains('abc')));
  });

  test('keepPrevious stays on the recovered stream and releases the replacement', () async {
    addons = _Addons([_torrent('a', seeds: 300), _torrent('b', seeds: 200)]);
    engine.ready.add('a');
    final s = starter();
    final first = await s.start();
    engine.ready.add('b');
    await s.start();
    await s.keepPrevious();
    expect(s.current, same(first));
    expect(engine.released, ['b']);
    await s.retirePrevious();
    expect(engine.released, ['b'], reason: 'nothing left to retire');
    expect((await s.start())!.stream.infoHash, 'b', reason: 'b just proved it works');
  });

  test('a finished download plays with no peers', () async {
    addons = _Addons([_torrent('kept')]);
    engine.finished.add('kept');
    expect(await starter().start(), isNotNull);
    expect(engine.streamed, ['kept:0']);
  });

  test('a winner that arrives after closing is released, never adopted', () async {
    addons = _Addons([_torrent('a')]);
    engine.ready.add('a');
    final s = starter();
    final pending = s.start();
    await s.close();
    expect(await pending, isNull);
    expect(s.current, isNull);
    expect(engine.live, 0);
  });

  test('race losers stay available: they were beaten, not broken', () async {
    addons = _Addons([_torrent('a', seeds: 300), _torrent('b', seeds: 200), _torrent('broken', seeds: 100)]);
    engine.ready.addAll(['a', 'b', 'broken']);
    engine.empty.add('broken');
    final s = starter();
    expect((await s.start())!.stream.infoHash, 'a');
    expect((await s.start())!.stream.infoHash, 'b');
    expect(engine.added, ['a', 'b', 'broken', 'b', 'broken'],
        reason: 'b and broken lost the first race, so both get another turn');
  });

  test('an already tried release is never picked again, and Retry starts over', () async {
    addons = _Addons([_torrent('a')]);
    engine.ready.add('a');
    final s = starter();
    expect(await s.start(), isNotNull);
    expect(await s.start(), isNull);
    s.reset();
    expect(await s.start(), isNotNull);
  });

  test('a named file wins; a season pack with no fileIdx plays its episode', () async {
    addons = _Addons([_torrent('named', fileIdx: 2)]);
    engine.ready.add('named');
    engine.videoFiles = [(index: 0, name: 'S01E01.mkv', size: 5), (index: 2, name: 'S01E02.mkv', size: 5), (index: 3, name: 'notes.txt', size: 5)];
    await starter(playback: _episode).start();
    expect(engine.streamed, ['named:2']);

    engine = _Engine()..ready.add('pack')..videoFiles = [(index: 0, name: 'S01E01.mkv', size: 5), (index: 2, name: 'S01E02.mkv', size: 5)];
    addons = _Addons([_torrent('pack')]);
    final started = await starter(playback: _episode).start();
    expect(engine.streamed, ['pack:2']);
    expect(started!.filename, 'S01E02.mkv');
    expect(started.size, 5);
  });

  test('the saved speed steers the choice', () async {
    await settings.saveSpeed(100, metered: false);
    expect(settings.savedSpeed(metered: false), 100);
    expect(settings.savedSpeed(metered: true), isNull);
  });

  group('Moviepire', () {
    StreamStarter tapped() => StreamStarter(_movie, first: _direct('https://old.test/a'), addon: _moviepire,
        engine: () async => engine, dir: () async => (path: 'dir', delete: () async {}));

    test('an automatic lookup never asks it, because that could open a verification page', () async {
      final fake = _MoviepireAddons([_direct('https://x.test/a')]);
      addons = fake;
      expect((await starter().start())!.url, 'https://x.test/a');
      expect(fake.asked, [_addon]);
      expect(fake.resolved, 0);
    });

    test('a tapped stream opens as given; Retry resolves a new link', () async {
      final fake = _MoviepireAddons(const [], fresh: [_direct('https://new.test/a')]);
      addons = fake;
      final s = tapped();
      expect((await s.start())!.url, 'https://old.test/a');
      expect(fake.resolved, 0);
      s.reset();
      final retried = await s.start();
      expect(retried!.url, 'https://new.test/a');
      expect(retried.addon, _moviepire);
      expect(fake.resolved, 1);
    });

    test('a failed Retry reports it instead of moving to another stream', () async {
      final fake = _MoviepireAddons([_direct('https://x.test/a')]);
      addons = fake;
      final s = tapped();
      await s.start();
      s.reset();
      await expectLater(s.start(), throwsA(predicate((e) => '$e'.contains('No Moviepire source found'))));
      fake.enabled = false;
      s.reset();
      await expectLater(s.start(), throwsA(predicate((e) => '$e'.contains('Moviepire is disabled'))));
      expect(fake.asked, isEmpty);
    });

    test('leaving cancels an open lookup', () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(Moviepire.channel, null));
      final native = Completer<Map<String, dynamic>>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(Moviepire.channel, (call) async {
        calls.add(call.method);
        if (call.method == 'resolve') return native.future;
        if (!native.isCompleted) native.completeError(PlatformException(code: 'cancelled'));
        return null;
      });
      addons = Addons(client: MockClient((r) async => http.Response('{"movie_results":[{"id":155}]}', 200)));
      final s = tapped();
      await s.start();
      s.reset();
      final retried = expectLater(s.start(), throwsA(isA<MoviepireException>()));
      while (!calls.contains('resolve')) {
        await Future<void>.delayed(Duration.zero);
      }
      await s.close();
      await retried;
      expect(calls, contains('cancel'));
    });
  });
}
