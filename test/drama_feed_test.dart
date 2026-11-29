import 'dart:async';

import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/drama_feed.dart';
import 'package:flick/playback.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/screens/drama_controls.dart';
import 'package:flick/screens/drama_feed.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/sleep_timer.dart';
import 'package:flick/state.dart';
import 'package:flick/stream_start.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dramawave_test.dart' as fixture;
import 'player_screen_test.dart' show FakeEngine;

class _Engine extends FakeEngine {
  int disposals = 0;
  @override
  Future<void> dispose() async { disposals++; }
}

class _Downloads extends Downloads {
  @override
  Future<void> beginPlayback(Object owner, {int? torrentId}) async {}
  @override
  Future<void> endPlayback(Object owner) async {}
}

void main() {
  final originalAddons = addons, originalDownloads = downloads;
  late List<_Engine> engines;
  late Meta meta;
  late Addon addon;
  bool locked = false, failLookup = false;
  Completer<void>? lookupHold;
  int requests = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load(); await history.load();
    downloads = _Downloads();
    locked = failLookup = false; lookupHold = null; requests = 0;
    addons = Addons(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) return fixture.answer(fixture.login);
      requests++;
      await lookupHold?.future;
      if (failLookup) throw StateError('offline');
      return fixture.answer(fixture.info([
        fixture.episode('NativeA', 1), fixture.episode('NativeB', 2, unlocked: !locked),
        fixture.episode('NativeC', 3),
      ]));
    }));
    await addons.load();
    addon = addons.active.singleWhere((a) => a.isDramaWave);
    meta = await addons.meta('series', 'dramawave:Show1');
    engines = [];
    newPlayerEngine = () { final engine = _Engine(); engines.add(engine); return engine; };
    device.tv = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flick/torrent'), (call) async => call.method == 'online' ? true : null);
  });

  tearDown(() {
    addons = originalAddons; downloads = originalDownloads;
    newPlayerEngine = MediaKitEngine.new;
    sleepTimer.choose(SleepChoice.off);
    debugDefaultTargetPlatformOverride = null;
  });

  Playback playback(int index) => episodePlayback(meta, meta.videos[index]);
  PlayerScreen page(WidgetTester tester) => tester.widget(find.byType(PlayerScreen));
  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }
  Future<void> open(WidgetTester tester, {Duration? start}) async {
    tester.view.physicalSize = const Size(360, 640); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: DramaFeedScreen(
      starter: StreamStarter(playback(0), addon: addon, sameAddon: true), start: start)));
    await flush(tester);
  }
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox()); await flush(tester);
    expect(engines.every((engine) => engine.disposals == 1), isTrue);
  }
  Future<void> playTo(WidgetTester tester, int seconds) async {
    final engine = engines.first;
    engine.duration(const Duration(seconds: 60)); engine.playing(true);
    engine.position(const Duration(milliseconds: 40));
    engine.position(const Duration(seconds: 2));
    engine.position(Duration(seconds: seconds));
    await flush(tester);
  }

  test('adjacent episodes use metadata IDs and stop at either end', () {
    expect(adjacentDramaVideo(playback(0), -1), isNull);
    expect(adjacentDramaVideo(playback(0), 1)?.id, meta.videos[1].id);
    expect(adjacentDramaVideo(playback(1), -1)?.id, meta.videos[0].id);
    expect(adjacentDramaVideo(playback(2), 1), isNull);
    expect(prepareDramaNext(const Duration(seconds: 51), const Duration(seconds: 60)), isFalse);
    expect(prepareDramaNext(const Duration(seconds: 52), const Duration(seconds: 60)), isTrue);
    expect(prepareDramaNext(const Duration(seconds: 60), const Duration(seconds: 60)), isFalse);
    expect(prepareDramaNext(const Duration(seconds: 1), Duration.zero), isFalse);
  });

  testWidgets('prepares at T-8 silently, promotes the same engine and preserves initial resume', (tester) async {
    await open(tester, start: const Duration(seconds: 9));
    expect(engines.single.opened.single.start, const Duration(seconds: 9));
    await playTo(tester, 51);
    expect(engines, hasLength(1));
    await playTo(tester, 52);
    expect(engines, hasLength(2));
    final standby = engines[1];
    expect(standby.videoPrepared, isTrue);
    expect(standby.opened.single.play, isFalse);
    expect(standby.state.volume, 0);
    expect(standby.properties['demuxer-max-bytes'], '${16 * 1024 * 1024}');
    expect(standby.properties['demuxer-readahead-secs'], '5');
    expect(history.position('series', meta.videos[1].id, scope: meta.scope), Duration.zero);
    standby.position(const Duration(seconds: 15));
    await engines.first.setVolume(63); await engines.first.setRate(1.5);
    engines.first.position(const Duration(seconds: 60));
    engines.first.playing(false); engines.first.completed(true);
    await flush(tester);
    expect(page(tester).playback!.videoId, meta.videos[1].id);
    expect(standby.opened, hasLength(1));
    expect(standby.seeks.last, Duration.zero);
    expect(standby.state.playing, isTrue);
    expect(standby.state.volume, 63); expect(standby.state.rate, 1.5);
    expect(engines.first.disposals, 1);
    await close(tester);
  });

  testWidgets('Auto Next off neither buffers nor advances; manual next starts at zero', (tester) async {
    await settings.saveAutoplayNext(false);
    await open(tester);
    await playTo(tester, 58);
    expect(engines, hasLength(1));
    engines.first.completed(true); await flush(tester);
    expect(page(tester).playback!.videoId, meta.videos[0].id);
    await tester.runAsync(() => page(tester).onFeedNext!(1)); await flush(tester);
    expect(page(tester).playback!.videoId, meta.videos[1].id);
    expect(engines.last.opened.single.start, Duration.zero);
    await tester.runAsync(() => page(tester).onFeedNext!(-1)); await flush(tester);
    expect(page(tester).playback!.videoId, meta.videos[0].id);
    await close(tester);
  });

  testWidgets('two consecutive completions advance one episode each and retain one standby', (tester) async {
    await open(tester);
    for (var index = 0; index < 2; index++) {
      final engine = page(tester).engine! as _Engine;
      engine.duration(const Duration(seconds: 60)); engine.playing(true);
      engine.position(const Duration(milliseconds: 40)); engine.position(const Duration(seconds: 2));
      engine.position(const Duration(seconds: 52)); await flush(tester);
      expect(page(tester).playback!.videoId, meta.videos[index].id);
      expect(engines.where((e) => e.disposals == 0), hasLength(2));
      engine.position(const Duration(seconds: 60)); engine.playing(false); engine.completed(true);
      await flush(tester);
      expect(page(tester).playback!.videoId, meta.videos[index + 1].id);
      expect(engines.where((e) => e.disposals == 0), hasLength(1));
    }
    await close(tester);
  });

  testWidgets('unknown duration and paused playback do not speculate', (tester) async {
    await open(tester);
    engines.first.playing(true); engines.first.position(const Duration(seconds: 2));
    await flush(tester); expect(engines, hasLength(1));
    engines.first.pause(); engines.first.duration(const Duration(seconds: 60));
    engines.first.position(const Duration(seconds: 55)); await flush(tester);
    expect(engines, hasLength(1));
    await close(tester);
  });

  testWidgets('locked boundary retains the current episode and never skips to the third', (tester) async {
    locked = true;
    addons.forget();
    meta = (await tester.runAsync(() => addons.scopedMeta('series', meta.id, meta.scope)))!;
    await open(tester); await playTo(tester, 55);
    expect(engines, hasLength(1));
    await tester.runAsync(() => expectLater(page(tester).onFeedNext!(1), throwsA(isA<DramaWaveException>())));
    expect(page(tester).playback!.videoId, meta.videos.first.id);
    expect(engines, hasLength(1));
    await close(tester);
  });

  testWidgets('rapid Next requests coalesce and a preload failure can be retried manually', (tester) async {
    await open(tester); failLookup = true;
    await playTo(tester, 55);
    final count = requests;
    engines.first.position(const Duration(seconds: 56)); await flush(tester);
    expect(requests, count);
    failLookup = false;
    await tester.runAsync(() async {
      final move = page(tester).onFeedNext!(1);
      await page(tester).onFeedNext!(1);
      await move;
    });
    await flush(tester);
    expect(page(tester).playback!.videoId, meta.videos[1].id);
    expect(engines, hasLength(2));
    await close(tester);
  });

  testWidgets('background cancels preparation and completion does not advance', (tester) async {
    await open(tester); await playTo(tester, 55);
    expect(engines, hasLength(2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    engines.first.completed(true); await flush(tester);
    expect(engines[1].disposals, 1);
    expect(page(tester).playback!.videoId, meta.videos[0].id);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await close(tester);
  });

  testWidgets('end-of-video sleep suppresses speculative loading and automatic advancement', (tester) async {
    await open(tester);
    sleepTimer.choose(SleepChoice.endOfVideo);
    await playTo(tester, 55);
    expect(engines, hasLength(1));
    engines.first.position(const Duration(seconds: 60));
    engines.first.playing(false); engines.first.completed(true); await flush(tester);
    expect(page(tester).playback!.videoId, meta.videos[0].id);
    await close(tester);
  });

  testWidgets('failed native preload is disposed and manual next opens normally', (tester) async {
    await open(tester);
    newPlayerEngine = () {
      final engine = _Engine()..failOpen = engines.length == 1;
      engines.add(engine); return engine;
    };
    await playTo(tester, 55);
    expect(engines[1].disposals, 1);
    expect(page(tester).playback!.videoId, meta.videos[0].id);
    await tester.runAsync(() => page(tester).onFeedNext!(1)); await flush(tester);
    expect(engines, hasLength(3));
    expect(engines.last.opened.single.play, isTrue);
    await close(tester);
  });

  testWidgets('exiting while metadata resolves cannot create a late standby player', (tester) async {
    await open(tester);
    lookupHold = Completer<void>();
    engines.first.duration(const Duration(seconds: 60));
    page(tester).onFeedProgress!(const Duration(seconds: 55), true);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    lookupHold!.complete(); await flush(tester);
    expect(engines, hasLength(1)); expect(engines.single.disposals, 1);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('portrait controls fit at $scale text and distinguish swipes, taps and canceled drags', (tester) async {
      tester.view.physicalSize = const Size(360, 640); tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var next = 0, previous = 0, toggles = 0;
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
        data: MediaQueryData(size: const Size(360, 640), textScaler: TextScaler.linear(scale),
          padding: const EdgeInsets.only(top: 24, bottom: 16)),
        child: Scaffold(body: DramaPortraitControls(title: 'Drama title', subtitle: 'Episode 1',
          playing: true, enabled: true, onToggle: () => toggles++, onPrevious: () => previous++,
          onNext: () => next++, onBack: () {}, onRewind: () {}, onForward: () {},
          timeline: const SizedBox(), position: const Text('0:12 / 1:00'),
          actions: [for (final label in ['Episodes', 'Subtitles', 'Next episode', 'Fullscreen', 'Player tools'])
            IconButton(tooltip: label, onPressed: () {}, icon: const Icon(Icons.circle_outlined))],
        )))));
      expect(tester.takeException(), isNull);
      await tester.dragFrom(const Offset(150, 380), const Offset(0, -120)); await tester.pump();
      expect(next, 1); expect(toggles, 0);
      await tester.dragFrom(const Offset(150, 230), const Offset(0, 120)); await tester.pump();
      expect(previous, 1);
      final gesture = await tester.startGesture(const Offset(150, 300));
      await gesture.moveBy(const Offset(0, -100)); await gesture.cancel(); await tester.pump();
      expect(next, 1);
      await tester.tapAt(const Offset(150, 300)); await tester.pump(); expect(toggles, 1);
      await tester.tap(find.byTooltip('Episodes')); await tester.pump(); expect(toggles, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
