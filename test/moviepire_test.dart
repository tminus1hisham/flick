import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flick/moviepire.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const url = 'https://cdn.example.com/pl/token/master.m3u8';
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(Moviepire.channel, (call) async {
      calls.add(call);
      return call.method == 'resolve' ? {'url': url, 'headers': {'Referer': 'https://stellarconductornexus.com/'}} : null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(Moviepire.channel, null);
    Moviepire.desktopResolve = null;
    Moviepire.desktopCancel = null;
    debugDefaultTargetPlatformOverride = null;
  });
  http.Response json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

  test('Windows uses its browser resolver and cancels the exact request', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final cancelled = <String>[];
    String? request;
    Moviepire.desktopResolve = (args) async {
      request = args['requestId'] as String;
      expect(args['tmdb'], 155);
      return {'url': url, 'headers': <String, String>{}};
    };
    Moviepire.desktopCancel = (id) async => cancelled.add(id);
    final client = Moviepire(client: MockClient((_) async => json({'movie_results': [{'id': 155}]})));
    expect((await client.resolve('movie', 'tt0468569', owner: Object()))?.url, url);
    expect(cancelled, [request]);
    expect(calls, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  test('only canonical movie and fully specified episode identities are supported', () {
    expect(moviepireIdentity('movie', 'tt0468569'), (imdb: 'tt0468569', season: null, episode: null));
    expect(moviepireIdentity('series', 'tt0944947:0:1'), (imdb: 'tt0944947', season: 0, episode: 1));
    for (final (type, id) in [('movie', 'tt1:1:2'), ('series', 'tt1'), ('series', 'tt1:1:0'),
      ('series', 'tt1:-1:1'), ('movie', '155'), ('movie', 'custom:tt1'), ('anime', 'tt1')]) {
      expect(moviepireIdentity(type, id), isNull, reason: '$type/$id');
    }
  });

  test('IMDb mapping uses the authorized key without changing canonical identity', () async {
    final client = Moviepire(client: MockClient((r) async {
      expect(r.url.path, '/3/find/tt0468569');
      expect(r.url.queryParameters, {'api_key': moviepireKey, 'external_source': 'imdb_id'});
      return json({'movie_results': [{'id': 155}]});
    }));
    final source = await client.resolve('movie', 'tt0468569', owner: Object());
    expect(source?.url, url);
    final args = calls.first.arguments as Map;
    expect(args['tmdb'], 155);
    expect(args.containsKey('season'), isFalse);
    expect(calls.last.method, 'cancel');
  });

  test('TV mapping preserves exact season and episode, including specials', () async {
    final client = Moviepire(client: MockClient((r) async => json({'tv_results': [{'id': 1399}]})));
    await client.resolve('series', 'tt0944947:0:2', owner: Object());
    final args = calls.first.arguments as Map;
    expect(args['type'], 'series'); expect(args['tmdb'], 1399);
    expect(args['season'], 0); expect(args['episode'], 2);
  });

  test('custom IDs and missing matches return no source or browser request', () async {
    var requests = 0;
    final client = Moviepire(client: MockClient((r) async { requests++; return json({'movie_results': []}); }));
    expect(await client.resolve('movie', 'custom:155', owner: Object()), isNull);
    expect(requests, 0);
    expect(await client.resolve('movie', 'tt0468569', owner: Object()), isNull);
    expect(calls.where((c) => c.method == 'resolve'), isEmpty);
  });

  test('failed, malformed and ambiguous title lookups never launch the browser', () async {
    for (final response in [json({}, 500), http.Response('<html>', 200), json({}),
      json({'movie_results': [{'id': 1}, {'id': 2}]}), json({'movie_results': [{'id': '155'}]})]) {
      final client = Moviepire(client: MockClient((r) async => response));
      await expectLater(client.resolve('movie', 'tt1', owner: Object()), throwsA(isA<MoviepireException>()));
    }
    expect(calls.where((c) => c.method == 'resolve'), isEmpty);
  });

  test('backing out of the page reads as cancelled, unlike a real failure', () async {
    Future<Object> outcome(String code) async {
      messenger.setMockMethodCallHandler(Moviepire.channel, (call) async {
        if (call.method == 'resolve') throw PlatformException(code: code);
        return null;
      });
      final client = Moviepire(client: MockClient((r) async => json({'movie_results': [{'id': 155}]})));
      return client.resolve('movie', 'tt1', owner: Object()).then<Object>((_) => 'resolved', onError: (Object e) => e);
    }
    expect(await outcome('cancelled'), isA<MoviepireException>().having((e) => e.cancelled, 'cancelled', isTrue));
    expect(await outcome('timeout'), isA<MoviepireException>().having((e) => e.cancelled, 'cancelled', isFalse));
  });

  test('Back during IMDb lookup cannot open late verification', () async {
    final response = Completer<http.Response>();
    final client = Moviepire(client: MockClient((r) => response.future));
    final owner = Object();
    final result = client.resolve('movie', 'tt1', owner: owner);
    final expectation = expectLater(result, throwsA(isA<MoviepireException>()));
    await client.cancel(owner);
    response.complete(json({'movie_results': [{'id': 155}]}));
    await expectation;
    expect(calls.where((c) => c.method == 'resolve'), isEmpty);
  });

  test('late native results are rejected after route cancellation', () async {
    final native = Completer<Object?>();
    messenger.setMockMethodCallHandler(Moviepire.channel, (call) async {
      calls.add(call);
      return call.method == 'resolve' ? native.future : null;
    });
    final client = Moviepire(client: MockClient((r) async => json({'movie_results': [{'id': 155}]})));
    final owner = Object();
    final result = client.resolve('movie', 'tt1', owner: owner);
    final expectation = expectLater(result, throwsA(isA<MoviepireException>()));
    await Future<void>.delayed(Duration.zero);
    await client.cancel(owner);
    native.complete({'url': url, 'headers': <String, String>{}});
    await expectation;
    expect(calls.last.method, 'cancel');
  });

  test('HTML, malformed media and unsafe headers cannot become native sources', () async {
    for (final media in [
      {'url': 'https://screenfetch4.cyou/embed/movie?tmdb=155', 'headers': {}},
      {'url': 'http://cdn.example.com/pl/x/master.m3u8', 'headers': {}},
      {'url': url, 'headers': {'Authorization': 'foreign credential'}},
      {'url': url, 'headers': {'Referer': 'https://site/\r\nCookie: secret'}},
    ]) {
      messenger.setMockMethodCallHandler(Moviepire.channel, (call) async => call.method == 'resolve' ? media : null);
      final client = Moviepire(client: MockClient((r) async => json({'movie_results': [{'id': 155}]})));
      await expectLater(client.resolve('movie', 'tt1', owner: Object()), throwsA(isA<MoviepireException>()));
    }
  });

  test('provider cancellation and timeout become actionable errors', () async {
    for (final code in ['cancelled', 'timeout', 'busy', 'unsupported']) {
      messenger.setMockMethodCallHandler(Moviepire.channel, (call) async {
        if (call.method == 'resolve') throw PlatformException(code: code);
        return null;
      });
      final client = Moviepire(client: MockClient((r) async => json({'movie_results': [{'id': 155}]})));
      await expectLater(client.resolve('movie', 'tt1', owner: Object()), throwsA(isA<MoviepireException>()));
    }
  });

  testWidgets('title lookup has a bounded deadline and never opens late verification', (tester) async {
    final response = Completer<http.Response>();
    final client = Moviepire(client: MockClient((r) => response.future));
    final expectation = expectLater(client.resolve('movie', 'tt1', owner: Object()),
      throwsA(isA<MoviepireException>().having((e) => e.message, 'message', contains('too long'))));
    await tester.pump(const Duration(seconds: 16));
    await expectation;
    response.complete(json({'movie_results': [{'id': 155}]}));
    await tester.pump();
    expect(calls.where((c) => c.method == 'resolve'), isEmpty);
  });

  test('repeated resolution obtains fresh media instead of reusing a signed URL', () async {
    var version = 0;
    messenger.setMockMethodCallHandler(Moviepire.channel, (call) async => call.method == 'resolve'
      ? {'url': '$url?generation=${++version}', 'headers': <String, String>{}} : null);
    final client = Moviepire(client: MockClient((r) async => json({'movie_results': [{'id': 155}]})));
    final owner = Object();
    final first = await client.resolve('movie', 'tt1', owner: owner);
    final retry = await client.resolve('movie', 'tt1', owner: owner);
    expect(first!.url, isNot(retry!.url));
    expect(version, 2);
  });
}
