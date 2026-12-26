import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flick/addons.dart';
import 'package:flick/playback.dart' show Playback;
import 'package:flick/state.dart' show addons, device;
import 'package:flick/stream_start.dart';
import 'package:flick/torrent.dart';
import 'package:flick/torrent_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _mib = 1 << 20;
const _magnet = 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567';
const _videoSize = 16 * _mib - 100;
const _padSize = 100;
const _textSize = 1000;
const _total = _videoSize + _padSize + _textSize; // 17 pieces of 1 MiB, the last short

/// The torrent's bytes as one stream: video, pad (zeros), text.
final _content = Uint8List.fromList([
  for (var i = 0; i < _videoSize; i++) (i * 7 + (i >> 12)) & 0xff,
  ...Uint8List(_padSize),
  for (var i = 0; i < _textSize; i++) i & 0xff,
]);
final _sep = Platform.pathSeparator;

/// The native bridge of design/windows-torrents.md over real files in [dir] and a mutable have-bitfield.
class _Bridge {
  _Bridge(this.dir);
  final String dir;
  final have = Uint8List(17);
  final calls = <MethodCall>[];

  /// Status polls still to answer with no peers connected.
  int noPeerPolls = 0;
  String? badPath;

  List<Map<Object?, Object?>> get deadlines =>
      [for (final c in calls) if (c.method == 'deadlines') c.arguments as Map<Object?, Object?>];

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'add':
        return 7;
      case 'metadata':
        return {
          'name': 'Show', 'pieceLength': _mib, 'numPieces': 17, 'totalSize': _total, 'v1': true,
          'hashes': Uint8List.fromList([
            for (var p = 0; p < 17; p++)
              ...sha1.convert(_content.sublist(p * _mib, p == 16 ? _total : (p + 1) * _mib)).bytes,
          ]),
          'files': [
            {'index': 0, 'path': badPath ?? 'Show${_sep}a.mkv', 'offset': 0, 'size': _videoSize, 'pad': false},
            {'index': 1, 'path': '.pad${_sep}100', 'offset': _videoSize, 'size': _padSize, 'pad': true},
            {'index': 2, 'path': 'Show${_sep}b.txt', 'offset': _videoSize + _padSize, 'size': _textSize, 'pad': false},
          ],
        };
      case 'status':
        return {'peers': noPeerPolls-- > 0 ? 0 : 3, 'rate': 2048, 'hasMetadata': true, 'error': null};
      case 'pieces':
        return Uint8List.fromList(have);
      default:
        return null;
    }
  }

  /// Writes piece [p] of the video to disk (or garbage when [corrupt]) and marks it had.
  void land(int p, {bool corrupt = false}) {
    final f = File('$dir${_sep}Show${_sep}a.mkv');
    final raf = f.openSync(mode: FileMode.append);
    try {
      final end = (p + 1) * _mib > _videoSize ? _videoSize : (p + 1) * _mib;
      raf.setPositionSync(p * _mib);
      raf.writeFromSync(corrupt ? Uint8List(end - p * _mib) : _content.sublist(p * _mib, end));
    } finally {
      raf.closeSync();
    }
    have[p] = 1;
  }
}

/// A raw HTTP/1.1 exchange (flutter_test stubs HttpClient): status, headers and body.
Future<({int status, Map<String, String> headers, Uint8List body})> _get(String url,
    {String method = 'GET', String? range}) async {
  final u = Uri.parse(url);
  final s = await Socket.connect(u.host, u.port);
  s.write('$method ${u.path} HTTP/1.1\r\nHost: x\r\n${range == null ? '' : 'Range: $range\r\n'}\r\n');
  final b = BytesBuilder();
  await s.forEach(b.add);
  s.destroy();
  final all = b.toBytes();
  var end = 0;
  while (!(all[end] == 13 && all[end + 1] == 10 && all[end + 2] == 13 && all[end + 3] == 10)) {
    end++;
  }
  final lines = latin1.decode(all.sublist(0, end)).split('\r\n');
  return (
    status: int.parse(lines.first.split(' ')[1]),
    headers: {for (final l in lines.skip(1)) l.substring(0, l.indexOf(':')).toLowerCase(): l.substring(l.indexOf(':') + 1).trim()},
    body: all.sublist(end + 4),
  );
}

/// No fallback sources, so a dropped torrent ends the start instead of asking the network.
class _NoSources extends Addons {
  @override
  List<Addon> autoSources(String type, String videoId) => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flick/libtorrent');
  late Directory dir;
  late _Bridge bridge;
  late LibtorrentEngine engine;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('engine');
    Directory('${dir.path}${_sep}Show').createSync();
    File('${dir.path}${_sep}Show${_sep}a.mkv').createSync();
    bridge = _Bridge(dir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, bridge.handle);
    engine = LibtorrentEngine(releaseDelay: const Duration(milliseconds: 200));
  });

  tearDown(() async {
    await engine.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await dir.delete(recursive: true);
  });

  Future<String> open() async => engine.stream(await engine.add(_magnet, dir.path), 0);

  test('torrent file paths cannot escape the data directory or name an NTFS alternate stream', () async {
    for (final path in ['../outside.mkv', r'..\outside.mkv', r'C:\outside.mkv', '/outside.mkv', 'Show/a.mkv:secret']) {
      bridge.badPath = path;
      final id = await engine.add(_magnet, dir.path);
      await expectLater(engine.download(id, 0), throwsA(isA<PlatformException>()));
    }
  });

  test('status takes the name from metadata; files skip pads and use forward slashes', () async {
    final id = await engine.add(_magnet, dir.path);
    final s = await engine.status(id);
    expect(s, (name: 'Show', peers: 3, rate: 2048, hasMetadata: true, error: null));
    expect(await engine.files(id), [(index: 0, name: 'Show/a.mkv', size: _videoSize), (index: 2, name: 'Show/b.txt', size: _textSize)]);
  });

  test('a range request is 206 with the bytes once its piece is had and verifies', () async {
    final url = await open();
    expect(url, matches(RegExp(r'^http://127\.0\.0\.1:\d+/7/0$')));
    bridge.land(1);
    final r = await _get(url, range: 'bytes=${_mib + 10}-${_mib + 99}');
    expect(r.status, 206);
    expect(r.headers['content-range'], 'bytes ${_mib + 10}-${_mib + 99}/$_videoSize');
    expect(r.headers['content-type'], 'video/x-matroska');
    expect(r.body, _content.sublist(_mib + 10, _mib + 100));
  });

  test('a request for a missing piece waits, gets a deadline, then completes when the piece arrives', () async {
    final url = await open();
    var done = false;
    final r = _get(url, range: 'bytes=${3 * _mib}-${3 * _mib + 9}').whenComplete(() => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(done, isFalse);
    expect(bridge.deadlines.any((d) => (d['set'] as List).any((s) => (s as List)[0] == 3)), isTrue);
    bridge.land(3);
    expect((await r).body, _content.sublist(3 * _mib, 3 * _mib + 10));
  });

  test('a corrupt piece on disk is not served until it verifies', () async {
    final url = await open();
    bridge.land(2, corrupt: true);
    var done = false;
    final r = _get(url, range: 'bytes=${2 * _mib}-${2 * _mib + 9}').whenComplete(() => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(done, isFalse);
    bridge.land(2);
    final got = await r;
    expect(got.status, 206);
    expect(got.body, _content.sublist(2 * _mib, 2 * _mib + 10));
  });

  test('HEAD sends the headers only; other files 404; past the end is 416', () async {
    final url = await open();
    final head = await _get(url, method: 'HEAD');
    expect(head.status, 200);
    expect(head.headers['content-length'], '$_videoSize');
    expect(head.headers['accept-ranges'], 'bytes');
    expect(head.body, isEmpty);
    expect((await _get(url.replaceFirst(RegExp(r'/0$'), '/2'))).status, 404);
    expect((await _get(url.replaceFirst('/7/', '/8/'))).status, 404);
    final bad = await _get(url, range: 'bytes=$_videoSize-');
    expect(bad.status, 416);
    expect(bad.headers['content-range'], 'bytes */$_videoSize');
  });

  test('bitrate floor: deadlines come at 256 KiB/s for a tiny reported bitrate', () async {
    final id = await engine.add(_magnet, dir.path);
    final url = await engine.stream(id, 0);
    await engine.bitrate(id, 1);
    bridge.land(12);
    bridge.calls.clear();
    // A seek to piece 12 reschedules from there at the current rate: piece 13 is due 4 s later (1 MiB at 256 KiB/s).
    await _get(url, range: 'bytes=${12 * _mib}-${12 * _mib + 9}');
    final set = [for (final d in bridge.deadlines) ...d['set'] as List];
    expect(set, anyElement(equals([13, 4000])));
  });

  test('a seek clears deadlines and moves the reader; a tail probe does not', () async {
    final id = await engine.add(_magnet, dir.path);
    final url = await engine.stream(id, 0);
    await engine.bitrate(id, 256 << 10); // window of 8 pieces
    bridge.land(12);
    bridge.land(15);
    bridge.calls.clear();
    await _get(url, range: 'bytes=${15 * _mib}-${15 * _mib + 9}'); // tail probe
    expect(bridge.deadlines.where((d) => d['clear'] == true), isEmpty);
    expect(bridge.calls.where((c) => c.method == 'deadlines'), isEmpty); // reader stayed at 0, nothing new to set
    await _get(url, range: 'bytes=${12 * _mib}-${12 * _mib + 9}'); // seek
    expect(bridge.deadlines.first['clear'], isTrue);
    final set = [for (final d in bridge.deadlines) ...d['set'] as List];
    expect(set, containsAll([[13, 4000], [14, 8000]])); // scheduled from piece 12
    expect(set.any((s) => (s as List)[0] as int < 12), isFalse);
  });

  test('release removes with deleteFiles after the delay; a re-add before then keeps the torrent', () async {
    final id = await engine.add(_magnet, dir.path);
    await engine.stream(id, 0);
    await engine.release(id);
    final again = await engine.add(_magnet, dir.path);
    expect(again, id);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(bridge.calls.where((c) => c.method == 'remove'), isEmpty);
    expect(bridge.calls.where((c) => c.method == 'add'), hasLength(1));
    await engine.release(id);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(bridge.calls.where((c) => c.method == 'remove').single.arguments, {'id': id, 'deleteFiles': true});
    expect(await engine.status(id), isNull);
  });

  test('an add while release is still stopping keeps the torrent', () async {
    final id = await engine.add(_magnet, dir.path);
    await engine.stream(id, 0);
    final releasing = engine.release(id);
    expect(await engine.add(_magnet, dir.path), id);
    await releasing;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(bridge.calls.where((c) => c.method == 'remove'), isEmpty);
  });

  test('a bad file fails and rolls back; an unpinned stream has no download status', () async {
    final id = await engine.add(_magnet, dir.path);
    expect(engine.stream(id, 1), throwsA(isA<PlatformException>().having((e) => e.message, 'message', 'no file 1')));
    await Future<void>.delayed(Duration.zero);
    expect(engine.stream(id, 9), throwsA(isA<PlatformException>()));
    await Future<void>.delayed(Duration.zero);
    expect(bridge.calls.where((c) => c.method == 'prioritize').every((c) => (c.arguments as Map)['ranges'].isEmpty), isTrue);
    // The stream race asks this of a torrent with details and no peers yet; a throw there dropped the torrent.
    expect(await engine.downloadStatus(id), isNull);
    await engine.setPlaybackPriority(true, [id]);
  });

  test('Windows exposes torrent downloads; iOS does not', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      expect(device.torrentDownloads, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(device.torrentDownloads, isFalse);
    } finally { debugDefaultTargetPlatformOverride = null; }
  });

  test('pinning a playing torrent reuses it and survives release and failed-open cleanup', () async {
    final id = await engine.add(_magnet, dir.path);
    await engine.stream(id, 0);
    expect(await engine.add(_magnet, dir.path, downloadOnly: true), id);
    await engine.download(id, 0);
    await engine.remove(id, unlessKept: true);
    await engine.release(id);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(await engine.status(id), isNotNull);
    expect(bridge.calls.where((c) => c.method == 'add'), hasLength(1));
    expect(bridge.calls.where((c) => c.method == 'remove'), isEmpty);
    expect((bridge.calls.lastWhere((c) => c.method == 'prioritize').arguments as Map)['ranges'], [[0, 15]]);
  });

  test('download progress counts only the selected file and waits for flushed data', () async {
    final id = await engine.add(_magnet, dir.path, downloadOnly: true);
    await engine.download(id, 0);
    bridge.have.fillRange(0, bridge.have.length, 1);
    expect((await engine.progress(id, 0))!.state, 'downloading', reason: 'the file is still empty');
    final f = File('${dir.path}${_sep}Show${_sep}a.mkv');
    final opened = await f.open(mode: FileMode.write);
    await opened.truncate(_videoSize);
    await opened.close();
    final progress = (await engine.progress(id, 0))!;
    expect(progress.bytes, _videoSize);
    expect(progress.total, _videoSize);
    expect(progress.state, 'done');
    expect(progress.path, f.path);
    expect((await engine.downloadStatus(id))!.done, isTrue);
  });

  test('pause and playback priority stop pins while preserving a streaming file', () async {
    final id = await engine.add(_magnet, dir.path, downloadOnly: true);
    await engine.download(id, 0);
    await engine.pause(id);
    expect((await engine.progress(id, 0))!.state, 'paused');
    expect((bridge.calls.lastWhere((c) => c.method == 'prioritize').arguments as Map)['ranges'], isEmpty);
    await engine.resume(id);
    await engine.setPlaybackPriority(true, []);
    expect((await engine.progress(id, 0))!.state, 'playback');
    await engine.stream(id, 0);
    await engine.setPlaybackPriority(true, [id]);
    expect((await engine.progress(id, 0))!.state, 'downloading');
    await engine.setPlaybackPriority(false, []);
    expect((bridge.calls.lastWhere((c) => c.method == 'prioritize').arguments as Map)['ranges'], [[0, 15]]);
  });

  test('deleting one pack file retains the other pin and rechecks shared pieces', () async {
    final id = await engine.add(_magnet, dir.path, downloadOnly: true);
    await engine.download(id, 0);
    await engine.download(id, 2);
    final first = File('${dir.path}${_sep}Show${_sep}a.mkv');
    final second = File('${dir.path}${_sep}Show${_sep}b.txt')..writeAsStringSync('keep me');
    expect(await engine.deleteFile(id, 0), isFalse);
    expect(await first.exists(), isFalse);
    expect(await second.readAsString(), 'keep me');
    expect(bridge.calls.where((c) => c.method == 'recheck'), hasLength(1));
    expect(await engine.progress(id, 0), isNull);
    expect(await engine.progress(id, 2), isNotNull);
    expect((bridge.calls.lastWhere((c) => c.method == 'prioritize').arguments as Map)['ranges'], [[16, 16]]);
    expect(await engine.deleteFile(id, 2), isTrue);
    expect(await engine.status(id), isNull);
  });

  test('deleting a completed unpinned sibling never removes the remaining download', () async {
    final id = await engine.add(_magnet, dir.path, downloadOnly: true);
    await engine.download(id, 2);
    expect(await engine.deleteFile(id, 0), isFalse);
    expect(await engine.status(id), isNotNull);
    expect(await engine.progress(id, 2), isNotNull);
    expect(bridge.calls.where((c) => c.method == 'remove'), isEmpty);
  });

  test('deleting the last active pin preserves completed siblings on disk', () async {
    final id = await engine.add(_magnet, dir.path, downloadOnly: true);
    final completed = File('${dir.path}${_sep}Show${_sep}a.mkv')..writeAsStringSync('completed film');
    final downloading = File('${dir.path}${_sep}Show${_sep}b.txt')..writeAsStringSync('partial');
    await engine.download(id, 2);
    expect(await engine.deleteFile(id, 2), isTrue);
    expect(await completed.readAsString(), 'completed film');
    expect(await downloading.exists(), isFalse);
    expect((bridge.calls.lastWhere((c) => c.method == 'remove').arguments as Map)['deleteFiles'], isFalse);
  });

  test('reopening a saved completed torrent never deletes its data during stream cleanup', () async {
    SharedPreferences.setMockInitialValues({'downloads': jsonEncode([{'hash': infoHashOf(_magnet)}])});
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) async => dir.path);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final id = await engine.add(_magnet, dir.path);
      await engine.remove(id);
      expect((bridge.calls.lastWhere((c) => c.method == 'remove').arguments as Map)['deleteFiles'], isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(paths, null);
    }
  });

  test('a torrent with metadata and no peer yet stays in the race until a peer connects', () async {
    bridge.noPeerPolls = 3;
    addons = _NoSources();
    addTearDown(() => addons = Addons());
    const Playback movie = (title: 'Film', subtitle: null, logo: null, poster: null, type: 'movie', videoId: 'tt1',
        season: null, episode: null, scope: null, meta: null);
    final AddonStream tapped = (name: 'Source', title: 'Film', infoHash: '0123456789abcdef0123456789abcdef01234567',
        fileIdx: 0, url: null, externalUrl: null, trackers: const [], filename: null, headers: const {},
        subtitles: const [], videoSize: null, videoHash: null, bingeGroup: null);
    final started = await StreamStarter(movie, first: tapped,
        addon: Addon({'id': 'org.test', 'name': 'Test', 'resources': const []}, 'https://example.invalid'),
        engine: () async => engine, dir: () async => (path: dir.path, delete: () async {}),
        window: const Duration(seconds: 5), poll: const Duration(milliseconds: 1)).start();
    expect(started?.torrent?.id, 7, reason: 'the race waits for a peer');
    expect(bridge.calls.where((c) => c.method == 'status').length, greaterThan(3));
    expect(bridge.calls.where((c) => c.method == 'remove'), isEmpty);
  });

  test('off Android torrentEngine() is the shared Dart engine', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final e = await torrentEngine();
      expect(e, isA<LibtorrentEngine>());
      expect(identical(e, await torrentEngine()), isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(await torrentEngine(), isNot(isA<LibtorrentEngine>()));
  });
}
