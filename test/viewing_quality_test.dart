// The 2026-12-26 viewing-quality fixes: Live stall recovery, TV controls that rebuild only when they change, captions on
// phones, mouse and keyboard volume, the seek bar's time, crests and HLS limits.
import 'dart:async';

import 'package:flick/kit/pressable.dart';
import 'package:flick/net_speed.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/player_keys.dart';
import 'package:flick/screens/home.dart' show HomeRow;
import 'package:flick/screens/live.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/screens/subtitle_adjustments.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/stall.dart';
import 'package:flick/state.dart';
import 'package:flick/subtitles.dart';
import 'package:flick/team_badges.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'media_controls_test.dart' show FakeEngine, QuietDownloads;
import 'multiview_test.dart' show Fixture, event;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late FakeEngine engine;
  var online = true, resolves = 0, resolveFails = false;
  Completer<void>? resolving;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    await history.load();
    downloads = QuietDownloads();
    engine = FakeEngine();
    newPlayerEngine = () => engine;
    online = true;
    resolves = 0;
    resolveFails = false;
    resolving = null;
    linkSpeed = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flick/torrent'), (c) async => c.method == 'online' ? online : null);
  });
  tearDown(() {
    newPlayerEngine = MediaKitEngine.new;
    device.tv = false;
    linkSpeed = null;
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> seconds(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) { await tester.pump(const Duration(seconds: 1)); }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  group('Live recovery', () {
    final failed = find.widgetWithText(FlickButton, 'Retry');

    Future<void> frame(WidgetTester tester, int second) async {
      engine.buffering(false);
      engine.playing(true);
      engine.position(Duration(seconds: second));
      engine.position(Duration(seconds: second + 2));
      await tester.pump();
    }

    Future<void> live(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: PlayerScreen(title: 'Final',
        source: 'https://example.test/live.m3u8', live: true,
        resolveLive: () async {
          resolves++;
          await resolving?.future;
          if (resolveFails) throw StateError('gone');
          return (url: 'https://example.test/again$resolves.m3u8', headers: const <String, String>{});
        })));
      await tester.pump();
      await tester.pump();
      await frame(tester, 1);
    }

    testWidgets('a stall reopens the channel at the live edge and recovers', (tester) async {
      await live(tester);
      engine.buffering(true);
      await seconds(tester, 14);
      expect(engine.opened, hasLength(1));
      await seconds(tester, 5);
      expect(resolves, 1);
      expect(engine.opened.last, (url: 'https://example.test/again1.m3u8', start: null, play: true));
      await frame(tester, 1);
      await seconds(tester, 20);
      expect(engine.opened, hasLength(2));
      expect(failed, findsNothing);
      await close(tester);
    });

    testWidgets('three attempts without steady playback end at Retry, paused', (tester) async {
      await live(tester);
      for (var i = 0; i < 3; i++) {
        engine.buffering(true);
        await seconds(tester, 25);
        expect(resolves, i + 1);
        await frame(tester, 1); // A first frame alone earns nothing back.
      }
      engine.buffering(true);
      await seconds(tester, 25);
      expect(resolves, 3);
      expect(failed, findsOneWidget);
      expect(engine.state.playing, isFalse);
      await tester.tap(failed);
      await seconds(tester, 2);
      expect(resolves, 4);
      await close(tester);
    });

    testWidgets('steady playback earns the attempts back', (tester) async {
      await live(tester);
      for (var i = 0; i < 5; i++) {
        engine.buffering(true);
        await seconds(tester, 25);
        expect(resolves, i + 1);
        await frame(tester, 1);
        for (var s = 0; s < 40; s++) {
          engine.position(Duration(seconds: 4 + s));
          await tester.pump(const Duration(seconds: 1));
        }
      }
      expect(failed, findsNothing);
      await close(tester);
    });

    testWidgets('a stream that ends is reopened, and one that cannot be asks', (tester) async {
      await live(tester);
      resolveFails = true;
      engine.playing(false); // As media_kit reports the end: paused, completed, not buffering.
      engine.completed(true);
      engine.buffering(false);
      await seconds(tester, 4);
      expect(resolves, 1);
      expect(failed, findsNothing);
      await seconds(tester, 20);
      expect(resolves, 3);
      expect(failed, findsOneWidget);
      await close(tester);
    });

    testWidgets('nothing happens while paused or offline', (tester) async {
      await live(tester);
      engine.buffering(true);
      engine.playing(false);
      await seconds(tester, 60);
      expect(resolves, 0);
      online = false;
      engine.playing(true);
      await seconds(tester, 60);
      expect(resolves, 0);
      expect(failed, findsNothing);
      online = true;
      await seconds(tester, 25);
      expect(resolves, 1);
      await close(tester);
    });

    testWidgets('leaving while a retry waits opens nothing', (tester) async {
      await live(tester);
      engine.buffering(true);
      await seconds(tester, 15);
      await close(tester);
      expect(resolves, 0);
    });

    for (final away in [false, true]) {
      testWidgets('${away ? 'leaving the app' : 'pausing'} while the channel is looked up starts nothing', (tester) async {
        await live(tester);
        resolving = Completer();
        if (away) { engine.playing(false); engine.completed(true); } else { engine.buffering(true); }
        await seconds(tester, 19);
        expect(resolves, 1);
        if (away) {
          for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
            binding.handleAppLifecycleStateChanged(s);
          }
        } else {
          engine.playing(false);
        }
        resolving!.complete();
        resolving = null;
        await seconds(tester, 40);
        expect(engine.opened, hasLength(1));
        for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          if (away) binding.handleAppLifecycleStateChanged(s);
        }
        if (!away) engine.playing(true);
        await seconds(tester, 25);
        expect(engine.opened, hasLength(2));
        await close(tester);
      });
    }

    testWidgets('a late position from the old stream does not count as the new one playing', (tester) async {
      await live(tester);
      engine.buffering(true);
      engine.onSet = (name) { if (name == 'hls-bitrate') engine.position(const Duration(seconds: 9)); };
      await seconds(tester, 18);
      engine.onSet = null;
      expect(engine.opened, hasLength(2));
      engine.playing(true);
      // Still opening, so the 30 s limit applies rather than the 15 s one.
      await seconds(tester, 24);
      expect(resolves, 1);
      await seconds(tester, 14);
      expect(resolves, 2);
      await close(tester);
    });

    testWidgets('a failed lookup leaves a stream that plays alone', (tester) async {
      device.tv = true;
      await live(tester);
      resolveFails = true;
      tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).onLive!();
      await seconds(tester, 3);
      expect(resolves, 1);
      expect(failed, findsNothing);
      expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).buffering.phase, BufferPhase.hidden);
      expect(engine.state.playing, isTrue);
      await close(tester);
    });

    testWidgets('a tile whose lookup fails once tries again, and a viewer choice starts afresh', (tester) async {
      final f = Fixture();
      f.view.add(event(1), 2);
      await tester.pump();
      final tile = f.view.tiles.single, player = f.players.single, client = f.clients.single;
      client.fail = true;
      player.bufferController.add(true);
      await seconds(tester, 16);
      expect((client.prepares, tile.error), (2, null));
      client.fail = false;
      await seconds(tester, 31);
      expect(player.opens, 3);
      tile.start();
      await seconds(tester, 16);
      expect((player.opens, tile.error), (5, null));
      f.view.close().ignore();
      await tester.pump();
    });

    testWidgets('a stall is logged with where it happened and whether the window had focus', (tester) async {
      final lines = <String>[], print = debugPrint;
      debugPrint = (message, {wrapWidth}) => lines.add(message ?? '');
      await live(tester);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      engine.buffering(true);
      await tester.pump();
      engine.buffering(false);
      await tester.pump();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await close(tester);
      debugPrint = print;
      expect(lines.where((l) => l.startsWith('flick-metric stall')).single, matches(r' ms at 3 s inactive$'));
    });

    test('the waits back off and run out', () {
      expect([for (var i = 0; i < 4; i++) liveRetryDelay(i)?.inSeconds], [2, 4, 6, null]);
    });

    testWidgets('a stalled Multiview tile reopens three times, then offers Retry', (tester) async {
      final f = Fixture();
      f.view.add(event(1), 2);
      await tester.pump();
      final player = f.players.single, tile = f.view.tiles.single;
      expect(player.opens, 1);
      player.bufferController.add(true);
      await seconds(tester, 16);
      expect(player.opens, 2);
      await seconds(tester, 50);
      expect(player.opens, 4);
      expect(tile.error, isNotNull);
      f.view.close().ignore();
      await tester.pump();
    });

    testWidgets('a paused Multiview tile is left alone', (tester) async {
      final f = Fixture();
      f.view.add(event(1), 2);
      await tester.pump();
      f.players.single.bufferController.add(true);
      await f.view.tiles.single.toggle();
      await seconds(tester, 60);
      expect(f.players.single.opens, 1);
      f.view.close().ignore();
      await tester.pump();
    });
  });

  group('TV controls', () {
    testWidgets('position reports rebuild nothing while hidden and once a second while shown', (tester) async {
      device.tv = true;
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true),
        home: const PlayerScreen(title: 'The Kid', source: 'https://example.test/kid.mp4')));
      await tester.pump();
      await tester.pump();
      engine.duration(const Duration(minutes: 10));
      engine.playing(true);
      for (var i = 1; i < 40; i++) { engine.position(Duration(milliseconds: 100 * i)); }
      await tester.pump(const Duration(seconds: 2));
      TvPlayerControls controls() => tester.widget(find.byType(TvPlayerControls));
      final hidden = controls();
      for (var i = 0; i < 50; i++) {
        engine.position(Duration(milliseconds: 10000 + 40 * i));
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(controls(), same(hidden));

      // A seek from the hidden bar still starts where playback is.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(engine.seeks.last, const Duration(milliseconds: 21960));

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      engine.playing(true);
      await tester.pump();
      final seen = <TvPlayerControls>{};
      for (var i = 0; i < 50; i++) {
        engine.position(Duration(milliseconds: 30000 + 40 * i));
        await tester.pump(const Duration(milliseconds: 1));
        seen.add(controls());
      }
      expect(seen.length, lessThanOrEqualTo(3));
      expect(controls().position.inSeconds, 31);
      await close(tester);
    });
  });

  group('desktop', () {
    Future<List<double>> pump(WidgetTester tester, {VoidCallback? mute}) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      device.tv = true;
      final steps = <double>[];
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(body: TvPlayerControls(title: 'The Kid',
        position: Duration.zero, duration: const Duration(minutes: 100), buffer: Duration.zero, playing: false, panel: false,
        tracks: const SizedBox(), buffering: (phase: BufferPhase.hidden, progress: null), muted: false,
        onVolume: (_) async {}, onVolumeStep: steps.add, onMute: mute, onToggle: () {}, onSeek: (_) {}, onExit: () {},
        onTracks: () {}, onCloseTracks: () {}, onRetry: () {}))));
      await tester.pump();
      return steps;
    }

    testWidgets('M mutes and the wheel changes the volume', (tester) async {
      var mutes = 0;
      final steps = await pump(tester, mute: () => mutes++);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      expect(mutes, 1);
      final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(400, 200));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -20)));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 20)));
      expect(steps, [5, -5]);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('hovering the seek bar shows the time there', (tester) async {
      await pump(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 500));
      const time = ValueKey('timeline-time');
      expect(find.byKey(time), findsNothing);
      final rect = tester.getRect(find.byKey(const ValueKey('player-timeline')));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(rect.center);
      await tester.pump();
      expect(find.descendant(of: find.byKey(time), matching: find.text(playerTime(const Duration(minutes: 49, seconds: 59)))), findsOneWidget);
      await mouse.moveTo(rect.centerRight - const Offset(1, 0));
      await tester.pump();
      expect(tester.getRect(find.byKey(time)).right, lessThanOrEqualTo(rect.right));
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(find.byKey(time), findsNothing);
      await mouse.removePointer();
      debugDefaultTargetPlatformOverride = null;
    });
  });

  test('captions are a readable fixed size on phones and still scale elsewhere', () {
    double size(Size? screen) {
      final view = subtitleView(defaultSubtitleAppearance, screen: screen);
      return view.textScaler?.scale(view.style.fontSize!) ?? 0;
    }
    expect(size(const Size(360, 800)), closeTo(18, .01));
    expect(size(const Size(800, 360)), closeTo(18, .01));
    expect(size(const Size(1280, 800)), closeTo(22, .01));
    expect(size(null), 0);
  });

  test('an HLS stream is limited by the measured link and by 720p on mobile data', () async {
    expect(hlsLimit(metered: false), isNull);
    linkSpeed = 1000000;
    expect(hlsLimit(metered: false), 6400000);
    expect(hlsLimit(metered: true), isNull);
  });

  testWidgets('a Home row builds only the posters near the screen, and the remote still reaches the last', (tester) async {
    device.tv = true;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(body: HomeRow(label: 'Movies', onOpen: (_) {},
      items: [for (var i = 0; i < 40; i++) (id: 'tt$i', type: 'movie', name: 'Film $i', poster: null, releaseInfo: null, scope: null)]))));
    expect(find.textContaining('Film ', skipOffstage: false).evaluate().length, lessThan(12));
    Focus.of(tester.element(find.text('Film 0'))).requestFocus();
    await tester.pump();
    for (var i = 0; i < 39; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    expect(Focus.of(tester.element(find.text('Film 39'))).hasFocus, isTrue);
  });

  group('crests', () {
    tearDown(() => TeamBadges.enabled = false);

    test('a row scrolled past gives up its lookup, and can ask again', () async {
      TeamBadges.enabled = true;
      TeamBadges.gap = const Duration(milliseconds: 5);
      final asked = <String>[];
      TeamBadges.client = MockClient((r) async {
        asked.add(r.url.queryParameters['t']!);
        return http.Response('{"teams":null}', 200);
      });
      final first = TeamBadges.badge('First'), passed = TeamBadges.badge('Passed'), shown = TeamBadges.badge('Shown');
      TeamBadges.drop('Passed');
      await Future.wait([first, passed, shown]);
      expect(asked, ['First', 'Shown']);
      await TeamBadges.badge('Passed');
      expect(asked, ['First', 'Shown', 'Passed']);
    });

    testWidgets('hold their place from the first frame', (tester) async {
      TeamBadges.enabled = true;
      TeamBadges.gap = Duration.zero;
      TeamBadges.client = MockClient((_) async => http.Response('{"teams":null}', 200));
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const Row(children: [TeamCrests('Reds vs Blues')])));
      final before = tester.getSize(find.byType(TeamCrests)).width;
      expect(before, greaterThan(60));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getSize(find.byType(TeamCrests)).width, before);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
