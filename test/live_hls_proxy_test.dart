// Port of FctvMediaTest.kt, with a local HttpServer as the fake upstream.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flick/live/fctv.dart';
import 'package:flick/live/hls_proxy.dart';
import 'package:flutter_test/flutter_test.dart';

final ts = Uint8List.fromList(List.generate(376, (i) => i % 188 == 0 ? 0x47 : 0x11));

String rot13(String s) => String.fromCharCodes(s.codeUnits.map((c) =>
    c >= 97 && c <= 122 ? (c - 97 + 13) % 26 + 97 : c >= 65 && c <= 90 ? (c - 65 + 13) % 26 + 65 : c));
String bru(String text) => '12345678${Uri.encodeQueryComponent(rot13(base64.encode(utf8.encode(text))))}';

String source([String domains = 'WW:cf@cdn.example']) => 'https://relay.example/chunk.ts?${
    {'_ctump': bru(domains), '_ctuph': bru('/video/chunk.ts?_ver=12'), '_ctutt': bru('3.2')}
        .entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';

class TestServer {
  TestServer._(this._server);
  final HttpServer _server;
  final errors = <Object>[];
  int get port => _server.port;

  static Future<TestServer> start(Future<void> Function(HttpRequest) handler) async {
    final server = TestServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    server._server.listen((request) async {
      try {
        await handler(request);
      } catch (e) {
        server.errors.add(e);
        request.response.statusCode = 500;
      }
      await request.response.close();
    });
    return server;
  }

  Future<void> stop() async {
    await _server.close(force: true);
    expect(errors, isEmpty, reason: 'Fixture server failed');
  }
}

void reply(HttpRequest request, List<int> body, [int status = 200, Map<String, String> headers = const {}]) {
  request.response.statusCode = status;
  headers.forEach(request.response.headers.set);
  request.response.contentLength = body.length;
  request.response.add(body);
}

/// The Kotlin test's connect seam: every upstream URL goes to the fixture server, keeping path and query.
Future<FctvMedia> proxy(TestServer server, {String root = 'https://relay.example/live.m3u8', List<Uri>? log}) =>
    FctvMedia.bind(root, {'Authorization': 'private', 'Cookie': 'private', 'Referer': 'https://player.example/'}, '00', true,
        connect: (uri) {
      log?.add(uri);
      return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
    });

Future<(int, HttpHeaders, Uint8List)> get(String url, {String? range}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    if (range != null) request.headers.set('Range', range);
    final response = await request.close();
    final body = BytesBuilder();
    await response.forEach(body.add);
    return (response.statusCode, response.headers, body.takeBytes());
  } finally {
    client.close(force: true);
  }
}

void main() {
  test('decodes CDN candidates and filters other regions', () {
    final candidates = fctvCdnCandidates(source('EU:one@eu.example,WW:cf@cdn.example,AS:two@as.example'), '00');
    expect(candidates, hasLength(2));
    expect(candidates[0], startsWith('https://cdn.example/video/chunk.ts?_ver=12&_s2='));
    expect(candidates[0].substring(candidates[0].indexOf('_s2=') + 4), '4f5a603972875d842b37c18d90101854');
    expect(fctvCdnCandidates('https://cdn.example/plain.ts', '00'), isEmpty);
    expect(() => fctvCdnCandidates(source('WW:cf@127.0.0.1:80'), '00'), throwsA(anything));
  });

  test('rewrites variants, audio, keys and initialization resources', () {
    final links = <String>[];
    const playlist = '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,URI="audio.m3u8"\n#EXT-X-KEY:METHOD=AES-128,URI="/key"\n'
        '#EXT-X-MAP:URI="init.mp4"\n#EXT-X-STREAM-INF:BANDWIDTH=100\nlow/live.m3u8\n';
    final rewritten = fctvRewritePlaylist('https://media.example/root/master.m3u8', playlist, (link) {
      links.add(link);
      return 'http://127.0.0.1/${links.length}';
    });
    expect(links, ['https://media.example/root/audio.m3u8', 'https://media.example/key',
      'https://media.example/root/init.mp4', 'https://media.example/root/low/live.m3u8']);
    expect(rewritten, isNot(contains('media.example')));
    expect(rewritten, contains('URI="http://127.0.0.1/2"'));
    expect(() => fctvRewritePlaylist('https://media.example/a', '#EXTM3U\nfile:///secret', (l) => l), throwsA(anything));
  });

  test('serves transformed segments and drops credentials at the CDN boundary', () async {
    final requests = <Uri>[];
    final server = await TestServer.start((r) async {
      switch (r.uri.path) {
        case '/live.m3u8':
          expect(r.headers.value('authorization'), 'private');
          reply(r, utf8.encode('#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\n${source()}\n'));
        case '/video/chunk.ts':
          expect(r.headers.value('authorization'), isNull);
          expect(r.headers.value('cookie'), isNull);
          expect(r.headers.value('referer'), 'https://player.example/');
          expect(r.uri.query, contains('_s2='));
          reply(r, ts);
        default:
          reply(r, utf8.encode('rejected'), 401);
      }
    });
    final media = await proxy(server, log: requests);
    try {
      await media.checkPlaylist();
      final (status, _, body) = await get(media.url);
      expect(status, 200);
      final child = LineSplitter.split(utf8.decode(body)).firstWhere((l) => l.startsWith('http://'));
      expect((await get(child)).$3, ts);
      expect(requests.any((u) => u.host == 'cdn.example'), isTrue);
      expect((await get(media.url.replaceFirst(RegExp(r'/[^/]+$'), '/unknown'))).$1, 404);
    } finally {
      media.close();
      await server.stop();
    }
  });

  test('follows redirects, preserves ranges and closes the local server', () async {
    final server = await TestServer.start((r) async {
      if (r.uri.path == '/segment.ts') {
        reply(r, [1], 302, {'Location': 'https://cdn.example/actual.ts'});
      } else {
        expect(r.headers.value('authorization'), isNull);
        expect(r.headers.value('range'), 'bytes=5-9');
        reply(r, ts.sublist(5, 10), 206, {'Content-Range': 'bytes 5-9/376'});
      }
    });
    final media = await proxy(server, root: 'https://relay.example/segment.ts');
    try {
      final (status, headers, body) = await get(media.url, range: 'bytes=5-9');
      expect(status, 206);
      expect(headers.value('content-range'), 'bytes 5-9/376');
      expect(body, ts.sublist(5, 10));
      media.close();
      await expectLater(get(media.url), throwsA(anything));
    } finally {
      media.close();
      await server.stop();
    }
  });

  test('never follows an HTTPS redirect to HTTP', () async {
    final paths = <String>[];
    final server = await TestServer.start((r) async {
      paths.add(r.uri.path);
      if (r.uri.path == '/segment.ts') {
        reply(r, [1], 302, {'Location': 'http://relay.example/plain.ts'});
      } else {
        reply(r, ts);
      }
    });
    final media = await proxy(server, root: 'https://relay.example/segment.ts');
    try {
      expect((await get(media.url)).$1, 502);
      expect(paths, ['/segment.ts']);
    } finally {
      media.close();
      await server.stop();
    }
  });

  test('preflight rejects unauthorized segments, HTML and redirect loops', () async {
    for (final mode in ['unauthorized', 'html', 'redirect']) {
      final server = await TestServer.start((r) async {
        if (mode == 'redirect') {
          reply(r, [1], 302, {'Location': '/live.m3u8'});
        } else if (r.uri.path.endsWith('m3u8')) {
          reply(r, utf8.encode('#EXTM3U\n#EXTINF:6,\nseg.ts\n'));
        } else {
          reply(r, utf8.encode('<html>error</html>'), mode == 'unauthorized' ? 401 : 200);
        }
      });
      final media = await proxy(server);
      try {
        await expectLater(media.checkPlaylist(), throwsA(isA<FctvPlaybackException>()), reason: mode);
      } finally {
        media.close();
        await server.stop();
      }
    }
  });

  test('preflight checks encryption keys and initialization files', () async {
    final requested = <String>[];
    final server = await TestServer.start((r) async {
      requested.add(r.uri.path);
      reply(r, switch (r.uri.path) {
        '/live.m3u8' => utf8.encode('#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:6,\nseg.ts\n'),
        '/key.bin' => Uint8List(16),
        _ => ts,
      });
    });
    final media = await proxy(server);
    try {
      await media.checkPlaylist();
      expect(requested, containsAll(['/key.bin', '/init.mp4', '/seg.ts']));
    } finally {
      media.close();
      await server.stop();
    }
  });

  test('rejects private media destinations', () async {
    for (final bad in ['http://127.0.0.1/x', 'http://[::1]/x', 'http://[fd00::1]/x', 'http://192.168.1.1/x',
        'http://169.254.169.254/x', 'http://10.0.0.1/x', 'http://172.16.0.1/x', 'http://0.0.0.0/x', 'http://224.0.0.1/x',
        'http://[::]/x', 'http://[fe80::1]/x', 'http://[fec0::1]/x', 'http://[ff02::1]/x', 'http://[::ffff:127.0.0.1]/x',
        'http://localhost/x']) {
      await expectLater(fctvMediaAddresses(bad), throwsA(anything), reason: bad);
    }
    expect(await fctvMediaAddresses('https://93.184.215.14/x'), [InternetAddress('93.184.215.14')]);
    expect(await fctvMediaAddresses('https://172.32.0.1/x'), hasLength(1));
  });

  test('the production connector never reaches a loopback upstream', () async {
    var reached = false;
    final server = await TestServer.start((r) async {
      reached = true;
      reply(r, utf8.encode('#EXTM3U\n#EXTINF:6,\nseg.ts\n'));
    });
    final media = await FctvMedia.bind('http://127.0.0.1:${server.port}/live.m3u8', const {}, '00', false);
    try {
      await expectLater(media.checkPlaylist(), throwsA(anything));
      expect(reached, isFalse);
    } finally {
      media.close();
      await server.stop();
    }
  });
}
