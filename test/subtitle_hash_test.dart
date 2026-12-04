import 'dart:io';
import 'dart:typed_data';

import 'package:flick/subtitle_hash.dart';
import 'package:flutter_test/flutter_test.dart';

// Computed once with an independent Python implementation of the same algorithm.
const _expected = '5f9fe02060a3cd40';
const _wrapped = '000000000001c000';

Uint8List _bytes(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) (i * 31 + 7) & 0xFF]);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('subhash'));
  tearDown(() => dir.deleteSync(recursive: true));

  File write(String name, List<int> bytes) => File('${dir.path}/$name')..writeAsBytesSync(bytes);

  test('hashes a file to the known OpenSubtitles value', () async {
    final result = await hashFile(write('a.mkv', _bytes(200000)).path);
    expect(result, (hash: _expected, size: 200000));
  });

  test('files under 64 KiB, missing files and short chunks have no hash', () async {
    expect(await hashFile(write('small.mkv', _bytes(65535)).path), isNull);
    expect(await hashFile('${dir.path}/missing.mkv'), isNull);
    expect(subtitleHash(70000, Uint8List(10), Uint8List(65536)), isNull);
  });

  test('a sum past 2^64 wraps', () async {
    final result = await hashFile(write('ff.mkv', Uint8List(131072)..fillRange(0, 131072, 255)).path);
    expect(result, (hash: _wrapped, size: 131072));
  });

  group('over HTTP', () {
    final data = _bytes(200000);
    late HttpServer server;
    var ranges = <String?>[];

    Future<void> serve(void Function(HttpRequest) handler) async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(handler);
    }

    tearDown(() => server.close(force: true));

    void ranged(HttpRequest r) {
      final range = r.headers.value('range');
      ranges.add(range);
      final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range ?? '');
      if (m == null) {
        r.response.add(data);
      } else {
        final a = int.parse(m[1]!), b = int.parse(m[2]!);
        r.response
          ..statusCode = 206
          ..headers.set('content-range', 'bytes $a-$b/${data.length}')
          ..add(data.sublist(a, b + 1));
      }
      r.response.close();
    }

    Uri url() => Uri.parse('http://127.0.0.1:${server.port}/video');

    test('matches the file reader, taking the size from Content-Range or the caller', () async {
      ranges = [];
      await serve(ranged);
      expect(await hashUrl(url()), (hash: _expected, size: 200000));
      expect(await hashUrl(url(), size: 200000), (hash: _expected, size: 200000));
      expect(ranges.take(2), ['bytes=0-65535', 'bytes=134464-199999']);
    });

    test('a failing server, one that ignores Range and a hang all give null', () async {
      await serve((r) => r.response..statusCode = 500..close());
      expect(await hashUrl(url()), isNull);
      await server.close(force: true);
      await serve((r) => r.response..add(data)..close());
      expect(await hashUrl(url()), isNull);
      await server.close(force: true);
      await serve((r) {});
      expect(await hashUrl(url(), timeout: const Duration(milliseconds: 200)), isNull);
    });
  });
}
