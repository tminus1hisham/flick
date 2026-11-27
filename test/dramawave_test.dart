import 'dart:convert';
import 'dart:io';

import 'package:flick/addons.dart';
import 'package:flick/dramawave.dart';
import 'package:flick/resume_source.dart';
import 'package:flick/playback.dart';
import 'package:flick/stream_start.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/state.dart' as state;
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response answer(Object data, {int code = 200}) => http.Response(jsonEncode({'code': code, 'data': data}), 200);
final login = {'success': true, 'auth_key': 'guest-key', 'auth_secret': 'guest-secret'};
Map<String, Object?> episode(String id, int index, {bool unlocked = true, bool available = true}) => {
  'id': id, 'index': index, 'unlock': unlocked, 'h5_available': available,
  'external_audio_h264_m3u8': 'https://media.example/$id.m3u8',
  'subtitle_list': [{'language': 'en-US', 'subtitle': 'https://media.example/$id.srt'}],
};
Map<String, Object?> info([List<Object?>? episodes]) => {'info': {
  'id': 'Show1', 'name': 'A show', 'desc': 'A story', 'series_tag': ['Romance'],
  'episode_list': episodes ?? [episode('Ep1', 1), episode('Ep2', 2, unlocked: false)],
}};
Map<String, Object?> card(String id) => {'key': id, 'title': id, 'cover': 'https://media.example/$id.jpg'};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('captured official detail shape preserves native episode IDs and external audio master', () async {
    final fixture = jsonDecode(File('test/fixtures/dramawave/detail.json').readAsStringSync());
    final client = DramaWave(client: MockClient((r) async => r.url.path.endsWith('/login') ? answer(login) : answer(fixture)));
    final meta = (await client.meta('dramawave:PkXVIQcxoz'))['meta'] as Map;
    expect((meta['videos'] as List).first['id'], 'dramawave:PkXVIQcxoz:l7LG6uhybz');
    final stream = ((await client.streams('dramawave:PkXVIQcxoz:l7LG6uhybz'))['streams'] as List).single;
    expect(stream['url'], 'https://media.example/episode-1.m3u8');
    expect(stream['subtitles'], hasLength(1));
  });

  test('bundled source reaches catalogs, scoped metadata, fresh streams and stable resume identity', () async {
    var logins = 0, details = 0;
    final requests = <http.Request>[];
    final addons = Addons(client: MockClient((r) async {
      requests.add(r);
      switch (r.url.path) {
        case '/h5-api/anonymous/login': logins++; return answer(login);
        case '/h5-api/homepage/v2/tab/list': return answer({'list': [{'tab_key': '28', 'position_index': 10000}]});
        case '/h5-api/homepage/v2/tab/index': return answer({'items': [{'type': 'recommend', 'module_key': '41', 'items': [card('Show1')]}]});
        case '/h5-api/drama/info': details++; return answer(info());
        default: fail('Unexpected request ${r.url.path}');
      }
    }));
    await addons.load();
    final addon = addons.active.singleWhere((a) => a.isDramaWave);
    final catalog = addons.catalogs.singleWhere((c) => c.addon == addon);
    final previews = await addons.catalog(catalog);
    final preview = previews.single;
    expect(preview.id, 'dramawave:Show1');
    expect(preview.scope, (provider: addon.scopeId, titleId: preview.id));
    final meta = await addons.scopedMeta('series', preview.id, preview.scope);
    expect(meta.videos.map((v) => v.title), ['Episode 1', 'Episode 2 · Locked']);
    expect(meta.videos.first.season, 1);
    final first = (await addons.streams(addon, 'series', meta.videos.first.id)).single;
    final second = (await addons.streams(addon, 'series', meta.videos.first.id)).single;
    expect(first.url, 'https://media.example/Ep1.m3u8');
    expect(first.subtitles.single.lang, 'en-US');
    expect(resumeAddon([second], addon, addonResumeSource(first, addon)!), second);
    expect(details, 3); // Streams must refresh the episode, even after cached metadata.
    expect(logins, 1);
    expect(requests.last.headers['authorization'], contains('oauth_token=guest-key'));
    expect(jsonEncode(addonResumeSource(first, addon)!.toJson()), isNot(contains('media.example')));
    await addons.setEnabled(addon, false);
    expect(addons.active.any((a) => a.isDramaWave), isFalse);
    expect(addons.autoSources('series', meta.videos.first.id).any((a) => a.isDramaWave), isFalse);
  });

  test('opaque pagination uses returned module, removes overlaps and ends without another request', () async {
    var feeds = 0;
    final client = DramaWave(client: MockClient((r) async {
      switch (r.url.path) {
        case '/h5-api/anonymous/login': return answer(login);
        case '/h5-api/homepage/v2/tab/list': return answer({'list': [{'tab_key': '99', 'position_index': 42}]});
        case '/h5-api/homepage/v2/tab/index':
          expect(r.url.queryParameters['tab_key'], '99');
          return answer({'items': [{'type': 'recommend', 'module_key': 'dynamic-module', 'items': [
            {'module_card': {'items': [card('Show1')]}}, card('Show1'), card('Show2'),
          ]}], 'page_info': {'next': 'opaque&offset=20', 'has_more': true}});
        case '/h5-api/homepage/v2/tab/feed':
          feeds++;
          expect(jsonDecode(r.body), {'module_key': 'dynamic-module', 'next': 'opaque&offset=20'});
          return answer({'items': [card('Show2'), card('Show3')], 'page_info': {'has_more': false}});
        default: fail('Unexpected request');
      }
    }));
    expect((await client.catalog())['metas'], hasLength(2));
    expect(((await client.catalog(skip: 2))['metas'] as List).single['id'], 'dramawave:Show3');
    expect((await client.catalog(skip: 3))['metas'], isEmpty);
    expect(feeds, 1);
  });

  test('searches are fresh and never send the query or cursor to another host', () async {
    var searches = 0;
    final client = DramaWave(client: MockClient((r) async {
      if (r.url.path.endsWith('/login')) return answer(login);
      expect(r.url.host, 'api.mydramawave.com');
      expect(r.url.path, '/h5-api/search/drama');
      expect(jsonDecode(r.body)['keyword'], 'Love & loss');
      searches++;
      return answer({'items': [{'id': 'Show1', 'name': 'Love & loss'}], 'page_info': {'has_more': false}});
    }));
    await client.catalog(search: ' Love & loss ');
    await client.catalog(search: 'Love & loss');
    expect(searches, 2);
  });

  test('official empty search shape is an empty list rather than a source error', () async {
    final client = DramaWave(client: MockClient((r) async => r.url.path.endsWith('/login') ? answer(login)
      : answer({'page_info': {'next': '', 'has_more': false}})));
    expect((await client.catalog(search: 'No such show'))['metas'], isEmpty);
  });

  for (final status in [DramaWaveAccess.locked, DramaWaveAccess.unavailable]) {
    test('$status never serves a URL even when the response includes one', () async {
      final paths = <String>[];
      final client = DramaWave(client: MockClient((r) async {
        paths.add(r.url.path);
        return r.url.path.endsWith('/login') ? answer(login) : answer(info([
          episode('Ep1', 1, unlocked: status != DramaWaveAccess.locked, available: status != DramaWaveAccess.unavailable),
        ]));
      }));
      await expectLater(client.streams('dramawave:Show1:Ep1'), throwsA(isA<DramaWaveException>().having(
        (e) => e.kind, 'kind', status == DramaWaveAccess.locked ? DramaWaveError.locked : DramaWaveError.unavailable)));
      expect(paths, ['/h5-api/anonymous/login', '/h5-api/drama/info']);
    });
  }

  test('automatic playback preserves the provider access error instead of racing a locked episode', () async {
    final original = state.addons;
    addTearDown(() => state.addons = original);
    state.addons = Addons(client: MockClient((r) async => r.url.path.endsWith('/login') ? answer(login) : answer(info())));
    await state.addons.load();
    final Playback playback = (scope: (provider: 'bundled:$dramaWaveId', titleId: 'dramawave:Show1'),
      title: 'Drama', subtitle: 'Episode 2', logo: null, poster: null, type: 'series',
      videoId: 'dramawave:Show1:Ep2', season: 1, episode: 2, meta: null);
    final starter = StreamStarter(playback);
    await expectLater(starter.start(), throwsA(isA<DramaWaveException>().having((e) => e.kind, 'kind', DramaWaveError.locked)));
    await starter.close();
  });

  test('anonymous session is shared, renews once after expiry and never retains failed metadata', () async {
    var logins = 0, details = 0;
    final client = DramaWave(client: MockClient((r) async {
      if (r.url.path.endsWith('/login')) { logins++; return answer(login); }
      details++;
      if (details == 1) return answer({}, code: 401);
      if (details == 2) return http.Response('bad json', 200);
      return answer(info());
    }));
    await expectLater(client.meta('dramawave:Show1'), throwsA(isA<DramaWaveException>()));
    await Future<void>.delayed(Duration.zero);
    await Future.wait([client.meta('dramawave:Show1'), client.meta('dramawave:Show1')]);
    expect(logins, 2);
    expect(details, 3);
    client.forget();
    await client.meta('dramawave:Show1');
    expect(details, 4);
  });

  test('bad identity, missing episode list, oversized bodies and invalid media URLs fail closed', () async {
    for (final data in [
      {'info': {'id': 'Show1', 'name': 'A show'}},
      info([{'id': 'Ep1', 'index': 1, 'unlock': true, 'video_url': 'file:///private/video'}]),
    ]) {
      final client = DramaWave(client: MockClient((r) async => r.url.path.endsWith('/login') ? answer(login) : answer(data)));
      await expectLater(client.streams('dramawave:Show1:Ep1'), throwsA(isA<DramaWaveException>()));
    }
    final noNetwork = DramaWave(client: MockClient((_) async => fail('Invalid ID reached network')));
    await expectLater(noNetwork.streams('dramawave:../private:Ep1'), throwsA(isA<DramaWaveException>()));
    final oversized = DramaWave(client: MockClient((_) async => http.Response('x' * (4 * 1024 * 1024 + 1), 200)));
    await expectLater(oversized.meta('dramawave:Show1'), throwsA(isA<DramaWaveException>().having((e) => e.kind, 'kind', DramaWaveError.changed)));
  });

  for (final tv in [false, true]) {
    testWidgets('DramaWave ${tv ? 'TV' : 'phone'} episodes explain locks and free streams do not offer downloads', (tester) async {
      tester.view.physicalSize = tv ? const Size(1280, 900) : const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final original = state.addons;
      state.device.tv = tv;
      addTearDown(() { state.addons = original; state.device.tv = false; });
      await state.settings.load(); await state.saved.load(); await state.history.load();
      state.addons = Addons(client: MockClient((r) async => r.url.path.endsWith('/login') ? answer(login) : answer(info())));
      await state.addons.load();
      final meta = await state.addons.meta('series', 'dramawave:Show1');
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), home: StreamsScreen(meta, meta.videos.first)));
      await tester.pumpAndSettle();
      expect(find.text('Free episode · Adaptive HLS'), findsOneWidget);
      expect(find.byTooltip('Download'), findsNothing);
      expect(find.byIcon(Icons.download_outlined), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), home: StreamsScreen(meta, meta.videos.last)));
      await tester.pumpAndSettle();
      expect(find.text('This episode is locked in DramaWave. Only free episodes play here.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
