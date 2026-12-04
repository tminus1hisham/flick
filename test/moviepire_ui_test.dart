import 'dart:convert';

import 'package:flick/addons.dart';
import 'package:flick/kit/refresh.dart';
import 'package:flick/moviepire.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/screens/movie_queue.dart';
import 'package:flick/queue.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Addons originalAddons;
  setUp(() { originalAddons = addons; });
  tearDown(() {
    addons = originalAddons;
    device.tv = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(Moviepire.channel, null);
  });

  test('Moviepire is switchable, streams-only and persists disabled state', () async {
    SharedPreferences.setMockInitialValues({});
    final a = Addons(); await a.load();
    final source = a.all.singleWhere((s) => s.isMoviepire);
    expect(source.bundled, isTrue); expect(source.locked, isFalse); expect(source.catalogs, isEmpty);
    expect(source.serves('stream', 'movie', 'tt0468569'), isTrue);
    expect(source.serves('stream', 'series', 'tt0944947:1:1'), isTrue);
    expect(source.serves('stream', 'movie', 'custom:155'), isFalse);
    await a.setEnabled(source, false);
    final restored = Addons(); await restored.load();
    expect(restored.active.any((s) => s.isMoviepire), isFalse);
  });

  testWidgets('automatic movie queue handoff waits for explicit Moviepire lookup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await movieQueue.load();
    var requests = 0, browserCalls = 0;
    addons = Addons(client: MockClient((r) async { requests++; return http.Response('{}', 200); }));
    await addons.load();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(Moviepire.channel, (call) async {
      browserCalls++; return null;
    });
    final item = QueuedMovie(id: 'tt0468569', title: 'The Dark Knight', provider: 'https://moviepire.sc');
    await movieQueue.add(item);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MovieQueueScreen(initial: item, picking: true)));
    await tester.pumpAndSettle();
    expect(requests, 0); expect(browserCalls, 0);
    expect(find.text('Play next'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
  });

  for (final tv in [false, true]) {
    for (final match in [true, false]) {
    testWidgets('Moviepire explicit lookup, match=$match (${tv ? 'TV' : 'phone'})', (tester) async {
      device.tv = tv;
      tester.view.physicalSize = tv ? const Size(1920, 1080) : const Size(720, 1280);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      await settings.load(); await saved.load(); await history.load(); await movieQueue.load();
      var lookups = 0, browserCalls = 0;
      addons = Addons(client: MockClient((r) async {
        Object body = {'streams': []};
        if (r.url.path.contains('/meta/')) {
          body = {'meta': {'id': 'tt0468569', 'type': 'movie', 'name': 'The Dark Knight', 'genres': <String>[]}};
        } else if (r.url.path.contains('/find/')) {
          lookups++; body = {'movie_results': match ? [{'id': 155}] : []};
        }
        return http.Response(jsonEncode(body), 200);
      }));
      await addons.load();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(Moviepire.channel, (call) async {
        if (call.method != 'resolve') return null;
        browserCalls++;
        return {'url': 'https://cdn.example.com/pl/token/master.m3u8', 'headers': <String, String>{}};
      });
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), home: const TitleScreen(
        (id: 'tt0468569', type: 'movie', name: 'The Dark Knight', poster: null, scope: null, releaseInfo: '2008'))));
      await tester.pumpAndSettle();
      expect(lookups, 0); expect(browserCalls, 0);
      final findSources = find.text('Find Moviepire sources');
      final vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last;
      await tester.scrollUntilVisible(findSources, 180, scrollable: vertical);
      await tester.pumpAndSettle();
      expect(findSources, findsOneWidget);
      if (!tv) {
        final refresh = tester.widget<FlickRefresh>(find.byType(FlickRefresh).first);
        await refresh.onRefresh(); await tester.pumpAndSettle();
        expect(lookups, 0); expect(browserCalls, 0);
      }
      await tester.scrollUntilVisible(findSources, 180, scrollable: vertical);
      await tester.tap(findSources); await tester.pumpAndSettle();
      expect(lookups, 1); expect(browserCalls, match ? 1 : 0);
      if (!match) {
        expect(find.text('No Moviepire source found for this title'), findsOneWidget);
        expect(findSources, findsOneWidget);
        await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
        return;
      }
      expect(byFlick('Download'), findsNothing);
      final queue = byFlick('Add to playback queue');
      expect(queue, findsOneWidget);
      // Centred: the Dark Knight trilogy strip below the streams makes the pane long enough to clip a top-aligned row.
      await Scrollable.ensureVisible(tester.element(queue), alignment: 0.5); await tester.pumpAndSettle();
      await tester.tap(queue); await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('movieQueue')!;
      expect(stored, contains('tt0468569'));
      expect(stored, isNot(contains('master.m3u8')));
      expect(stored, isNot(contains('Cookie')));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
    });
    }
  }
}

/// A FlickButton by its label; the kit adds a Tooltip only on desktop.
Finder byFlick(String label) => find.byWidgetPredicate((w) => w is FlickButton && w.label == label);
