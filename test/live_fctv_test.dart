import 'dart:async';
import 'dart:convert';

import 'package:flick/live.dart';
import 'package:flick/live/fctv.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

List<int> hex(String s) => [for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)];

// Protobuf encoder for fixtures.
List<int> varint(int v) => [for (; v >>> 7 != 0; v >>>= 7) (v & 127) | 128, v];
List<int> pbNum(int field, int v) => [...varint(field << 3), ...varint(v)];
List<int> pbBytes(int field, List<int> b) => [...varint(field << 3 | 2), ...varint(b.length), ...b];
List<int> pbStr(int field, String s) => pbBytes(field, utf8.encode(s));
List<int> envelope(List<int> payload) => [...pbNum(2, 0), ...pbBytes(10, payload)];

class FakeProxy implements LiveProxy {
  FakeProxy([this.url = 'http://127.0.0.1:1/p.m3u8']);
  @override
  final String url;
  int closes = 0;
  Completer<void>? check;
  Object? failure;
  @override
  Future<void> checkPlaylist() async {
    await check?.future;
    if (failure != null) throw failure!;
  }
  @override
  void close() => closes++;
}

const origin = 'https://apis-data-defra10.tcpwe138stya.ru';

/// A fake FCTV server; [streamUrl] is the resolved channel URL.
class Server {
  final requests = <http.BaseRequest>[];
  String streamUrl = 'https://media.example/live/test.m3u8?key=a%2Fb';
  int bootstrapStatus = 200;
  Object? failure;
  late final client = MockClient((r) async {
    requests.add(r);
    if (failure != null) throw failure!;
    if (r.url.host == 'firestore.googleapis.com') {
      return http.Response(jsonEncode({'fields': {'DATA_API': {'stringValue': '$origin/'}}}), bootstrapStatus);
    }
    final path = r.url.path, q = r.url.queryParameters;
    List<int> body;
    if (path == '/api/common/params') {
      return http.Response(fctvRot47(jsonEncode({
        'common:cdnSmartLink:app': jsonEncode({'enable': true, 'auth': {'salt': 'pepper'}}),
        'common:p2p:v3': {'basicConfig': {'rbHeaders': {'X-Rb': 'abc', 'referer': 'https://old.example/'}}},
        'common:web:client': jsonEncode({'trd': {'iframePlayerDomains': [' player.example ']}}),
      })), 200);
    } else if (path == '/api/common/bs') {
      body = pbBytes(1, [...pbNum(1, int.parse(q['code']!)), ...pbStr(2, 'v1')]);
    } else if (path == '/sfver6ae3f9v1/api/match/live') {
      List<int> event(int id, int status, int start, {String name = '', List<int> extra = const []}) =>
          pbBytes(1, [...pbNum(1, id), ...pbNum(3, start), ...pbNum(4, status), if (name.isNotEmpty) ...pbStr(19, name), ...extra]);
      body = [
        ...event(5, -1, 1, name: 'Finished'),
        ...event(6, 0, 9, name: 'Later'),
        ...event(7, 100, 3, name: 'Live B'),
        ...event(0, 100, 1, name: 'Skipped'),
        ...event(8, 100, 3, extra: [
          ...pbBytes(30, [...pbNum(1, 2), ...pbStr(2, 'Other')]), ...pbBytes(30, [...pbNum(1, 0), ...pbStr(2, 'Live C')]),
          ...pbBytes(10, [...pbBytes(3, [...pbNum(1, 3), ...pbStr(2, 'Liga')]), ...pbBytes(3, [...pbNum(1, 0), ...pbStr(2, 'League')])]),
        ]),
        ...event(9, 0, 9),
      ];
    } else if (path == '/sfvercecf70v1/api/match/detail') {
      body = [
        ...pbBytes(2, [...pbNum(1, 3), ...pbStr(3, 'English'), ...pbNum(5, 1), ...pbNum(9, 2001)]),
        ...pbBytes(2, [...pbNum(1, 4), ...pbNum(5, 1), ...pbNum(6, 1)]),
      ];
    } else if (path == '/api/stream/detail') {
      body = pbBytes(2, [...pbNum(1, 3), ...pbStr(4, streamUrl), ...pbNum(5, 1),
        ...pbBytes(20, [...pbStr(1, 'X-Stream'), ...pbStr(2, 's')])]);
      return http.Response.bytes(envelope(body), 200, headers: {'rb-session': 'session'});
    } else {
      return http.Response('', 404);
    }
    return http.Response.bytes(envelope(body), 200);
  });
  Iterable<String> get paths => requests.map((r) => r.url.path);
}

TypeMatcher<PlatformException> platformError(String code, [String? message]) => isA<PlatformException>()
    .having((e) => e.code, 'code', code)
    .having((e) => e.message, 'message', message ?? anything);

const resolveArgs = {'sport': 1, 'eventId': 41, 'id': 3, 'site': 2001};

void main() {
  group('FctvTest', () {
    test('accepts current bootstrap origins and rejects untrusted targets', () {
      for (final o in ['https://apis-data10.tcpwe138stya.ru', 'https://apis-data-defra10.tcpwe138stya.ru/']) {
        expect(fctvApiOrigin(o), o.replaceFirst(RegExp(r'/$'), ''));
      }
      for (final bad in ['http://apis-data10.tcpwe138stya.ru', 'https://127.0.0.1', 'https://localhost/',
        'https://apis-data10.tcpwe138stya.ru.evil.example', 'https://apis-data10.tcpwe138stya.ru:443/',
        'https://APIS-DATA10.tcpwe138stya.ru', 'https://apis-data10.tcpwe138stya.ru/api',
        'https://apis-data10.tcpwe138stya.ru/?token=secret', 'https://user:secret@apis-data10.tcpwe138stya.ru',
        'https://apis-data10.tcpwe138stya.ru/#fragment']) {
        expect(() => fctvApiOrigin(bad), throwsA(anything), reason: 'Accepted $bad');
      }
    });

    test('playback errors distinguish media rejection from playlist failure', () {
      const media = FctvPlaybackException('media', 401);
      expect(media.stage, 'media');
      expect(media.status, 401);
      expect(media.userMessage, contains('HTTP 401'));
      expect(const FctvPlaybackException('playlist', 503).userMessage, contains('playlist request failed (HTTP 503)'));
      expect(const FctvPlaybackException('playlist depth').userMessage, isNot(contains('rejected playback')));
    });

    test('reads envelope and version map', () {
      final response = FctvMessage(hex('1a075375636365737352260a24086412206139353436666539363566346163353364316362336665643734643563366534'));
      expect(response.number(2), 0);
      expect(response.text(3), 'Success');
      final version = FctvMessage(response.blob(10)).messages(1).single;
      expect(version.number(1), 100);
      expect(version.text(2), 'a9546fe965f4ac53d1cb3fed74d5c6e4');
    });

    test('retains repeated fields and skips fixed fields', () {
      final m = FctvMessage(hex('080108021100000000000000001d00000000220141'));
      expect(m.number(1), 1);
      expect(m.text(4), 'A');
      expect(m.number(99), 0);
    });

    test('rejects malformed messages', () {
      for (final s in ['00', '01', '80', '120441', '0b', '09', '0d', '08ffffffffffffffffff02', '12ffffffffffffffffff01']) {
        expect(() => FctvMessage(hex(s)), throwsA(anything), reason: 'Accepted $s');
      }
      expect(() => FctvMessage(hex('1201ff')).text(2), throwsFormatException);
      // The tenth varint byte carries only bit 63.
      expect(FctvMessage(hex('08ffffffffffffffff7f')).number(1), 0x7fffffffffffffff);
      expect(FctvMessage(hex('0880808080808080808001')).number(1), 1 << 63);
    });

    test('decodes urls without changing path or query', () {
      const url = 'https://media.example/live/test.m3u8?key=a%2Fb&x=1';
      expect(fctvUrl(fctvRot47('12345678$url')), url);
      expect(fctvUrl(url), url);
      expect(fctvSessionUrl('http://media.example/a.m3u8', 'session'), 'http://media.example/a.m3u8');
      expect(fctvSessionUrl(url, ''), url);
      for (final bad in ['tiny', 'file:///etc/passwd', 'https://user:secret@example.com/a', 'https:///missing',
        'https://media.example/a b', 'https://media.example/%zz']) {
        expect(() => fctvUrl(bad), throwsA(anything), reason: 'Accepted $bad');
      }
    });

    test('session tokens match the Java URLEncoder/Base64 output', () {
      expect(fctvSessionUrl('https://media.example/live/test.m3u8?key=a%2Fb&x=1', 'session'),
        'https://media.example/token-ZhM42OnLdw%3D%3Da/live/test.m3u8?key=a%2Fb&x=1');
      expect(fctvSessionUrl('https://media.example/live/test.m3u8?key=a%2Fb&x=1', 'rb-0d3c8e1f6a9b4c2d-1730700000-ID-AS-foth'),
        'https://media.example/token-ZxRmm%2BSXev7O7DMukuJsnTiB3Y%2FTgir%2BayWqxqFODUmG%2B8H9HRYFTtI%3Da/live/test.m3u8?key=a%2Fb&x=1');
    });

    test('resolves nested playlists and rejects unsafe media', () {
      const master = '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\nlow/live.m3u8?key=a%2Fb\n';
      expect(fctvPlaylistChild('https://media.example/master.m3u8', master), 'https://media.example/low/live.m3u8?key=a%2Fb');
      expect(fctvPlaylistChild('https://media.example/live.m3u8', '#EXTM3U\n#EXTINF:6,\nseg.ts\n'), 'https://media.example/seg.ts');
      expect(fctvResolve('https://a.example/x/y/z.m3u8?q', '../s%7E.ts'), 'https://a.example/x/s%7E.ts');
      expect(fctvResolve('https://a.example/x/y.m3u8', '//b.example/k?u=1'), 'https://b.example/k?u=1');
      for (final body in ['<!doctype html>', '#EXTM3U\n', '#EXTM3U\nfile:///local']) {
        expect(() => fctvPlaylistChild('https://media.example/live.m3u8', body), throwsA(anything));
      }
    });
  });

  group('LiveMediaSessionTest', () {
    test('staging and cancellation keep the current broadcast alive', () {
      final session = LiveMediaSession(), current = FakeProxy(), candidate = FakeProxy();
      session..stage('current', current)..commit('current')..stage('candidate', candidate);
      expect(current.closes, 0);
      session.cancel();
      expect(candidate.closes, 1);
      expect(current.closes, 0);
      expect(() => session.commit('candidate'), throwsStateError);
      session.close();
      expect(current.closes, 1);
    });

    test('commit releases only the outgoing broadcast and rejects stale selection', () {
      final session = LiveMediaSession(), first = FakeProxy(), replaced = FakeProxy(), next = FakeProxy();
      session..stage('first', first)..commit('first')..stage('old', replaced)..stage('next', next);
      expect(replaced.closes, 1);
      expect(() => session.commit('old'), throwsStateError);
      expect(first.closes, 0);
      session.commit('next');
      expect(first.closes, 1);
      expect(next.closes, 0);
      session..close()..close();
      expect(next.closes, 1);
    });

    test('direct sources also commit and close the previous proxy', () {
      final session = LiveMediaSession(), proxy = FakeProxy();
      session..stage('proxy', proxy)..commit('proxy')..stage('direct', null);
      expect(proxy.closes, 0);
      session.commit('direct');
      expect(proxy.closes, 1);
      session.close();
    });
  });

  group('FctvClient', () {
    late Server server;
    late List<(String, Map<String, String>, String, bool)> created;
    late List<FakeProxy> proxies;
    late FctvClient client;
    setUp(() {
      server = Server();
      created = [];
      proxies = [];
      client = FctvClient(client: server.client, proxy: (root, headers, salt, cdn) async {
        created.add((root, headers, salt, cdn));
        return proxies.isEmpty ? FakeProxy() : proxies.removeAt(0);
      });
    });

    test('events bootstrap the origin, sign versioned requests and sort stably', () async {
      final rows = await client.invoke('events', {'sport': 1}) as List;
      expect([for (final r in rows) r['name']], ['Live B', 'Live C', 'Later', 'Event 9', 'Finished']);
      expect(rows[1], {'id': 8, 'sport': 1, 'name': 'Live C', 'league': 'League', 'start': 3, 'status': 100});
      final [boot, params, bs, live] = server.requests;
      expect(boot.headers, {'User-Agent': fctvUserAgent, 'Origin': 'https://www.rbtv77.com'});
      expect(params.url.toString(), '$origin/api/common/params');
      expect(params.headers['origin'], 'https://www.rbtv77.com');
      expect(bs.url.query, 'code=100&sportType=1&stream=true');
      expect(live.url.toString(), '$origin/sfver6ae3f9v1/api/match/live?language=0&sportType=1&stream=true');
      expect(live.headers, {'User-Agent': fctvUserAgent, 'Origin': 'https://player.example',
        'referer': 'https://player.example/', 'X-Rb': 'abc'});
      await client.invoke('events', {'sport': 1});
      expect(server.paths.where((p) => p.contains('documents')), hasLength(1), reason: 'configuration is cached');
    });

    test('channels map availability and fall back to a numbered name', () async {
      final rows = await client.invoke('channels', {'sport': 1, 'eventId': 41}) as List;
      expect(rows, [
        {'id': 3, 'sport': 1, 'eventId': 41, 'site': 2001, 'name': 'English', 'available': true},
        {'id': 4, 'sport': 1, 'eventId': 41, 'site': 0, 'name': 'Channel 4', 'available': false},
      ]);
      expect(server.requests.last.url.path, '/sfvercecf70v1/api/match/detail');
    });

    test('direct streams return merged headers; HLS goes through a checked proxy', () async {
      server.streamUrl = 'http://media.example/live.ts';
      final direct = await client.invoke('resolve', resolveArgs) as Map;
      expect(direct['url'], 'http://media.example/live.ts');
      expect(direct['headers'], {'User-Agent': fctvUserAgent, 'Origin': 'https://player.example',
        'referer': 'https://player.example/', 'X-Rb': 'abc', 'X-Stream': 's'});
      expect(server.requests.last.url.query,
        'matchId=41&sportType=1&streamId=3&siteType=2001&continent=AS&country=ID&digit=foth&withOriginal=true');
      expect(created, isEmpty);

      server.streamUrl = 'https://media.example/live/test.m3u8?key=a%2Fb&x=1';
      final first = FakeProxy('http://127.0.0.1:1/a.m3u8'), second = FakeProxy('http://127.0.0.1:1/b.m3u8');
      proxies.addAll([first, second]);
      expect(await client.invoke('resolve', resolveArgs), {'url': first.url, 'headers': <String, String>{}});
      final (root, headers, salt, cdn) = created.single;
      expect(root, 'https://media.example/token-ZhM42OnLdw%3D%3Da/live/test.m3u8?key=a%2Fb&x=1');
      expect(headers['x-stream'], 's');
      expect((salt, cdn), ('pepper', true));
      await client.invoke('resolve', resolveArgs);
      expect(first.closes, 1, reason: 'resolve commits and releases the outgoing broadcast');
      await client.invoke('stop');
      expect(second.closes, 1);
    });

    test('prepare stages until commit; cancelPrepared releases it and expires the selection', () async {
      final kept = FakeProxy('http://127.0.0.1:1/k.m3u8'), dropped = FakeProxy('http://127.0.0.1:1/d.m3u8');
      proxies.addAll([kept, dropped]);
      await client.invoke('prepare', resolveArgs);
      await client.invoke('commit', {'url': kept.url});
      await client.invoke('prepare', resolveArgs);
      await client.invoke('cancelPrepared');
      expect(dropped.closes, 1);
      expect(kept.closes, 0);
      await expectLater(client.invoke('commit', {'url': dropped.url}), throwsA(platformError('unavailable')));
    });

    test('a newer selection cancels a prepare that is still checking its playlist', () async {
      final slow = FakeProxy()..check = Completer();
      proxies.add(slow);
      final pending = client.invoke('prepare', resolveArgs);
      while (created.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      final stopped = client.invoke('stop');
      slow.check!.complete();
      await expectLater(pending, throwsA(platformError('unavailable', 'This live source is unavailable or has changed.')));
      await stopped;
      expect(slow.closes, 1);
    });

    test('multiview sessions stage, commit and stop their own broadcasts', () async {
      final a = FakeProxy('http://127.0.0.1:1/a.m3u8'), b = FakeProxy('http://127.0.0.1:1/b.m3u8');
      final single = FakeProxy('http://127.0.0.1:1/s.m3u8');
      proxies.addAll([a, b, single]);
      await client.invoke('prepare', {...resolveArgs, 'session': 'multiview-1'});
      await client.invoke('prepare', {...resolveArgs, 'session': 'multiview-2'});
      await client.invoke('commit', {'url': a.url, 'session': 'multiview-1'});
      await client.invoke('commit', {'url': b.url, 'session': 'multiview-2'});
      await client.invoke('resolve', resolveArgs);
      expect([a.closes, b.closes, single.closes], [0, 0, 0], reason: 'a selection elsewhere leaves each tile playing');
      await client.invoke('stop', {'session': 'multiview-1'});
      expect([a.closes, b.closes, single.closes], [1, 0, 0]);
      await expectLater(client.invoke('commit', {'url': a.url, 'session': 'multiview-1'}), throwsA(platformError('unavailable')));
      await client.invoke('stop');
      expect([b.closes, single.closes], [0, 1]);
    });

    test('errors map to the channel codes and a playback failure refreshes media headers', () async {
      proxies.add(FakeProxy()..failure = const FctvPlaybackException('media', 403));
      await expectLater(client.invoke('resolve', resolveArgs), throwsA(platformError('unsupported',
        "This channel's video server rejected playback (HTTP 403). Try another channel.")
        .having((e) => e.details, 'details', {'stage': 'media', 'status': 403})));
      await client.invoke('events', {'sport': 1});
      expect(server.paths.where((p) => p == '/api/common/params'), hasLength(2));
      await expectLater(client.invoke('events', {'sport': 5}), throwsA(platformError('unavailable')));
      server.failure = http.ClientException('offline');
      await expectLater(client.invoke('events', {'sport': 1}),
        throwsA(platformError('unreachable', 'Could not reach the live source. Check your connection and try again.')));
    });

    test('a failed bootstrap keeps the last API origin', () async {
      server.bootstrapStatus = 500;
      await client.invoke('events', {'sport': 1});
      expect(server.requests[1].url.toString(), 'https://apis-data10.tcpwe138stya.ru/api/common/params');
    });
  });

  test('LiveClient off Android uses the Dart client and never the channel', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('flick/live');
    final calls = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => calls.add(call.method));
    final server = Server()..streamUrl = 'http://media.example/live.ts';
    LiveClient.dartBackend = FctvClient(client: server.client, proxy: (_, _, _, _) async => FakeProxy());
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final client = LiveClient();
      final events = await client.events(1);
      expect(events.first.name, 'Live B');
      final source = await client.prepare((id: 3, sport: 1, eventId: 41, site: 2001, name: 'English', available: true));
      expect(source.url, 'http://media.example/live.ts');
      await client.commit(source);
      await client.cancelPrepared();
      await client.stop();
    } finally {
      debugDefaultTargetPlatformOverride = null;
      LiveClient.dartBackend = null;
      messenger.setMockMethodCallHandler(channel, null);
    }
    expect(calls, isEmpty);
  });
}
