// Android audio focus: PlayerScreen and Multiview report playing over `flick/audio` and obey the events that come back.
// Also the labels TalkBack reads on the phone bars.
import 'package:flick/audio_focus.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/screens/phone_bar.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'media_controls_test.dart' show FakeEngine, QuietDownloads;
import 'multiview_test.dart' show Fixture, event;

void main() {
  final calls = <String>[];
  var grant = true;
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> send(String name) => binding.defaultBinaryMessenger.handlePlatformMessage(
    'flick/audio', const StandardMethodCodec().encodeMethodCall(MethodCall('event', name)), (_) {});

  setUp(() {
    calls.clear();
    grant = true;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flick/audio'),
      (c) async { calls.add(c.method); return c.method == 'request' ? grant : null; });
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flick/audio'), null);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  group('player', () {
    late FakeEngine engine;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await settings.load();
      await history.load();
      downloads = QuietDownloads();
      engine = FakeEngine();
      newPlayerEngine = () => engine;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flick/torrent'), (c) async => c.method == 'online' ? true : null);
    });
    tearDown(() => newPlayerEngine = MediaKitEngine.new);

    Future<void> play(WidgetTester tester, {bool live = false, bool reader = false}) async {
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(accessibleNavigation: reader),
        child: PlayerScreen(title: 'The Kid', source: 'https://example.test/kid.mp4', live: live)))));
      await tester.pump();
      engine.playing(true);
      await tester.pump();
    }

    for (final live in [false, true]) {
      testWidgets('a call pauses ${live ? 'Live' : 'a video'} and hands it back', (tester) async {
        await play(tester, live: live);
        expect(calls, ['request']);
        await send('lostTransient');
        await tester.pump();
        expect(engine.state.playing, isFalse);
        expect(calls, ['request']); // Still ours: abandoning would lose the hand-back.
        await send('gained');
        await tester.pump();
        expect(engine.state.playing, isTrue);
      });
    }

    for (final event in ['lost', 'noisy']) {
      testWidgets('$event pauses for good', (tester) async {
        await play(tester);
        await send(event);
        await tester.pump();
        expect(engine.state.playing, isFalse);
        expect(calls, ['request', 'abandon']);
        await send('gained');
        await tester.pump();
        expect(engine.state.playing, isFalse);
      });
    }

    testWidgets('headphones unplugged during a call cancel the hand-back', (tester) async {
      await play(tester);
      await send('lostTransient');
      await send('noisy');
      await send('gained');
      await tester.pump();
      expect(engine.state.playing, isFalse);
      expect(calls, ['request', 'abandon']);
    });

    testWidgets('a call that ends out of sight stays paused', (tester) async {
      await play(tester);
      await send('lostTransient');
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await send('gained');
      expect(engine.state.playing, isFalse);
      expect(calls.last, 'abandon');
    });

    testWidgets('a refused request pauses until the next play', (tester) async {
      grant = false;
      await play(tester);
      await tester.pump();
      expect(engine.state.playing, isFalse);
      grant = true;
      engine.playing(true);
      await tester.pump();
      expect(engine.state.playing, isTrue);
      expect(calls.last, 'request');
    });

    testWidgets('leaving gives the sound back', (tester) async {
      await play(tester);
      await tester.pumpWidget(const SizedBox());
      expect(calls, ['request', 'abandon']);
    });

    for (final reader in [false, true]) {
      testWidgets('the bars ${reader ? 'stay up' : 'hide'} with TalkBack ${reader ? 'on' : 'off'}', (tester) async {
        await play(tester, reader: reader);
        expect(engine.controlsTheme!.visibleOnMount, reader);
        expect(engine.controlsTheme!.controlsHoverDuration, reader ? const Duration(days: 1) : const Duration(seconds: 1));
        expect(engine.controlsTheme!.bottomButtonBar.whereType<PhonePosition>(), hasLength(1));
        expect(engine.controlsTheme!.bottomButtonBar.whereType<PhoneFullscreenButton>(), hasLength(1));
      });
    }

    testWidgets('TalkBack hears Play/Pause, Fullscreen and the position', (tester) async {
      final handle = tester.ensureSemantics();
      final nudges = <int>[];
      engine.duration(const Duration(minutes: 45));
      engine.position(const Duration(seconds: 4));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
        PhonePlayButton(engine, child: const SizedBox.square(dimension: 48)),
        const PhoneFullscreenButton(),
        PhonePosition(engine, onNudge: nudges.add, child: const SizedBox.square(dimension: 48)),
      ]))));
      expect(tester.getSemantics(find.bySemanticsLabel('Play')), isSemantics(isButton: true, hasTapAction: true));
      tester.semantics.tap(find.semantics.byLabel('Play'));
      await tester.pump();
      expect(engine.state.playing, isTrue);
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('Fullscreen')), isSemantics(isButton: true, hasTapAction: true));
      expect(tester.getSemantics(find.bySemanticsLabel('Playback position')),
        isSemantics(value: '0:04 of 45:00', increasedValue: '0:14', decreasedValue: '0:00', isSlider: true));
      tester.semantics.increase(find.semantics.byLabel('Playback position'));
      tester.semantics.decrease(find.semantics.byLabel('Playback position'));
      expect(nudges, [10, -10]);
      handle.dispose();
    });
  });

  test('a late detach by the previous episode leaves the next one alone', () async {
    final focus = AudioFocus(), first = Object(), second = Object();
    void none() {}
    focus.attach(first, pause: none, resume: none, denied: none);
    focus.playing(first, true);
    focus.attach(second, pause: none, resume: none, denied: none);
    focus.playing(second, true);
    focus.playing(first, false);
    focus.detach(first);
    await pumpEventQueue();
    expect(calls, ['request', 'request']);
    focus.detach(second);
    await pumpEventQueue();
    expect(calls.last, 'abandon');
  });

  test('Multiview pauses every stream for a call and resumes only those', () async {
    final f = Fixture();
    f.view.add(event(1), 3); f.view.add(event(2), 3); f.view.add(event(3), 3);
    await pumpEventQueue();
    await f.view.tiles[2].toggle();
    expect(calls, ['request']);
    await send('lostTransient');
    await pumpEventQueue();
    expect(f.players.map((p) => p.playing), [false, false, false]);
    expect(f.view.tiles.map((t) => t.paused), [true, true, true]);
    expect(calls, ['request']);
    await send('gained');
    await pumpEventQueue();
    expect(f.players.map((p) => p.playing), [true, true, false]);
    await send('noisy');
    await pumpEventQueue();
    expect(f.players.map((p) => p.playing), [false, false, false]);
    expect(calls.last, 'abandon');
    await f.view.close();
  });

  test('Multiview refused the sound pauses with a message that play clears', () async {
    grant = false;
    final f = Fixture();
    f.view.add(event(1), 2);
    await pumpEventQueue();
    expect(f.players.single.playing, isFalse);
    expect(f.view.notice, audioBusy);
    grant = true;
    await f.view.tiles.single.toggle();
    await pumpEventQueue();
    expect(f.players.single.playing, isTrue);
    expect(f.view.notice, isNull);
    await f.view.close();
  });
}
