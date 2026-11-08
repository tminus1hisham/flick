import 'dart:async';

import 'package:flick/screens/player_tools.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/state.dart';
import 'package:flick/swipe_controls.dart';
import 'package:flick/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _screen = Size(640, 360);
const _top = 48.0, _bottom = 96.0;

/// Right side, between the bars: volume. The same height on the left: brightness.
const _right = Offset(500, 150), _left = Offset(140, 150);

class _Harness {
  _Harness({double? brightness = 0.2, double volume = 0.5, this.on = true}) {
    control = SwipeControl(
      enabled: () => on,
      read: (kind) async => kind == GestureKind.brightness ? brightness : volume,
      write: (kind, level) => writes.add((kind, level)),
      announce: spoken.add,
      onCommit: committed.add,
    );
  }

  bool on;
  late final SwipeControl control;
  final writes = <(GestureKind, double)>[];
  final spoken = <String>[], committed = <int>[];
}

/// Wired as `_touchControls` wires it, over whatever the controls have underneath.
Widget _host(SwipeControl control, {Widget? under, double slop = 18}) => MaterialApp(
  theme: flickTheme(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(gestureSettings: DeviceGestureSettings(touchSlop: slop)),
    child: child!,
  ),
  home: Stack(children: [
    Positioned.fill(child: under ?? const SizedBox()),
    Positioned.fill(child: LayoutBuilder(builder: (_, box) => Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => control.down(e, box.biggest, top: _top, bottom: _bottom),
      onPointerMove: control.move,
      onPointerUp: control.up,
      onPointerCancel: control.cancel,
    ))),
    Positioned.fill(child: SwipeHud(control)),
  ]),
);

Future<_Harness> _pump(WidgetTester tester, {_Harness? harness, Widget? under, double slop = 18}) async {
  final h = harness ?? _Harness();
  await tester.binding.setSurfaceSize(_screen);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  addTearDown(h.control.dispose);
  await tester.pumpWidget(_host(h.control, under: under, slop: slop));
  return h;
}

void main() {
  group('swipeZone', () {
    GestureKind? zone(double x, double y) => swipeZone(Offset(x, y), _screen, top: _top, bottom: _bottom);

    test('picks the side', () {
      expect(zone(100, 150), GestureKind.brightness);
      expect(zone(319.9, 150), GestureKind.brightness);
      expect(zone(320, 150), GestureKind.volume);
      expect(zone(600, 150), GestureKind.volume);
    });

    test('leaves the edges to the system', () {
      expect(zone(23.9, 150), isNull);
      expect(zone(24, 150), GestureKind.brightness);
      expect(zone(616, 150), GestureKind.volume);
      expect(zone(616.1, 150), isNull);
    });

    test('leaves the bars to their buttons', () {
      expect(zone(100, 47.9), isNull);
      expect(zone(100, 48), GestureKind.brightness);
      expect(zone(100, 264), GestureKind.brightness);
      expect(zone(100, 264.1), isNull);
    });

    test('keeps clear of the edges when a bar is thinner than they are', () {
      final thin = swipeZone(const Offset(100, 10), _screen, top: 0, bottom: 0);
      expect(thin, isNull);
      expect(swipeZone(const Offset(100, 350), _screen, top: 0, bottom: 0), isNull);
      expect(swipeZone(const Offset(100, 336), _screen, top: 0, bottom: 0), GestureKind.brightness);
    });
  });

  group('swipeIntent', () {
    test('waits out the hysteresis', () {
      expect(swipeIntent(Offset.zero), SwipeIntent.undecided);
      expect(swipeIntent(const Offset(0, 12)), SwipeIntent.undecided);
      expect(swipeIntent(const Offset(12, -12)), SwipeIntent.undecided);
    });

    test('commits to the larger direction, either way up', () {
      expect(swipeIntent(const Offset(0, 12.1)), SwipeIntent.vertical);
      expect(swipeIntent(const Offset(5, -13)), SwipeIntent.vertical);
      expect(swipeIntent(const Offset(12.1, 0)), SwipeIntent.sideways);
      expect(swipeIntent(const Offset(-13, 5)), SwipeIntent.sideways);
      expect(swipeIntent(const Offset(13, 13)), SwipeIntent.sideways);
    });
  });

  group('swipeLevel', () {
    test('60% of the height is the full range, and up raises it', () {
      expect(swipeLevel(0, -216, 360), closeTo(1, 1e-9));
      expect(swipeLevel(1, 216, 360), closeTo(0, 1e-9));
      expect(swipeLevel(0.5, -54, 360), closeTo(0.75, 1e-9));
    });

    test('clamps at both ends', () {
      expect(swipeLevel(0.9, -500, 360), 1);
      expect(swipeLevel(0.1, 500, 360), 0);
    });
  });

  test('the announcement names the control and the level', () {
    expect(swipeAnnouncement(GestureKind.volume, 0.604), 'Volume 60%');
    expect(swipeAnnouncement(GestureKind.brightness, 0), 'Brightness 0%');
    expect(swipeAnnouncement(GestureKind.brightness, 1), 'Brightness 100%');
  });

  group('SwipeControl', () {
    testWidgets('the right side sets volume, 1:1 from where it commits', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      expect(h.writes, isEmpty, reason: 'committing must not jump the level');
      await finger.moveBy(const Offset(0, -54));
      await tester.pump();
      expect(h.writes.last.$1, GestureKind.volume);
      expect(h.writes.last.$2, closeTo(0.75, 1e-9));
      await finger.up();
      await tester.pump(swipeHudLinger);
    });

    testWidgets('the left side sets brightness', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_left);
      await finger.moveBy(const Offset(0, 13));
      await tester.pump();
      await finger.moveBy(const Offset(0, 21.6));
      await tester.pump();
      expect(h.writes.last.$1, GestureKind.brightness);
      expect(h.writes.last.$2, closeTo(0.1, 1e-9));
      await finger.up();
      await tester.pump(swipeHudLinger);
    });

    testWidgets('the level turns round at once after overshooting the end', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      await finger.moveBy(const Offset(0, -400));
      await tester.pump();
      expect(h.writes.last.$2, 1);
      await finger.moveBy(const Offset(0, 54));
      await tester.pump();
      expect(h.writes.last.$2, closeTo(0.75, 1e-9));
      await finger.up();
      await tester.pump(swipeHudLinger);
    });

    testWidgets('small moves within one step make no write', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      await finger.moveBy(const Offset(0, -0.1));
      await tester.pump();
      expect(h.writes, isEmpty);
      await finger.up();
      await tester.pump(swipeHudLinger);
    });

    testWidgets('a touch that stays inside the hysteresis does nothing', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -12));
      await tester.pump();
      await finger.up();
      await tester.pump(swipeHudLinger);
      expect(h.committed, isEmpty);
      expect(h.writes, isEmpty);
      expect(h.spoken, isEmpty);
    });

    testWidgets('a sideways start never becomes a swipe', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(-20, 0));
      await tester.pump();
      await finger.moveBy(const Offset(0, -100));
      await tester.pump();
      await finger.up();
      await tester.pump(swipeHudLinger);
      expect(h.committed, isEmpty);
      expect(h.writes, isEmpty);
    });

    testWidgets('a touch on a bar or an edge never starts one', (tester) async {
      final h = await _pump(tester);
      for (final start in const [Offset(500, 20), Offset(500, 300), Offset(630, 150), Offset(10, 150)]) {
        final finger = await tester.startGesture(start);
        await finger.moveBy(const Offset(0, -60));
        await tester.pump();
        await finger.up();
        await tester.pump(swipeHudLinger);
      }
      expect(h.committed, isEmpty);
      expect(h.writes, isEmpty);
    });

    testWidgets('with the setting off, nothing happens', (tester) async {
      final h = await _pump(tester, harness: _Harness(on: false));
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -60));
      await tester.pump();
      await finger.up();
      await tester.pump(swipeHudLinger);
      expect(h.committed, isEmpty);
      expect(h.writes, isEmpty);
      expect(find.byType(GestureHud), findsNothing);
    });

    testWidgets('a tap and a double tap still reach the layers underneath', (tester) async {
      var taps = 0, doubles = 0;
      final h = await _pump(tester, under: Stack(children: [
        Positioned(left: 0, top: 0, right: 320, bottom: 0,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++)),
        Positioned(left: 320, top: 0, right: 0, bottom: 0,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onDoubleTap: () => doubles++)),
      ]));
      await tester.tapAt(_left);
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, 1);
      await tester.tapAt(_right);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(_right);
      await tester.pump(const Duration(milliseconds: 400));
      expect(doubles, 1);
      expect(h.writes, isEmpty);
      expect(h.spoken, isEmpty);
    });

    testWidgets('a vertical drag recognizer underneath with a smaller slop does not stop it', (tester) async {
      // media_kit's controls always register one, with the device's touch slop.
      var theirs = 0;
      final h = await _pump(tester, slop: 8, under: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (_) => theirs++,
      ));
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -9));
      await tester.pump();
      await finger.moveBy(const Offset(0, -9));
      await tester.pump();
      await finger.moveBy(const Offset(0, -54));
      await tester.pump();
      expect(theirs, greaterThan(0), reason: 'the other recognizer has to have won the arena');
      expect(h.writes, isNotEmpty);
      await finger.up();
      await tester.pump(swipeHudLinger);
    });

    testWidgets('committing tells the player this touch is not a tap', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      expect(h.committed, hasLength(1));
      await finger.up();
      await tester.pump(swipeHudLinger);
    });

    testWidgets('a second finger before committing means it is not a swipe', (tester) async {
      final h = await _pump(tester);
      final one = await tester.startGesture(_right);
      final two = await tester.startGesture(_left);
      await one.moveBy(const Offset(0, -60));
      await two.moveBy(const Offset(0, -60));
      await tester.pump();
      await one.up();
      await two.up();
      await tester.pump(swipeHudLinger);
      expect(h.committed, isEmpty);
      expect(h.writes, isEmpty);
    });

    testWidgets('a second finger during a swipe is ignored', (tester) async {
      final h = await _pump(tester);
      final one = await tester.startGesture(_right);
      await one.moveBy(const Offset(0, -13));
      await tester.pump();
      final two = await tester.startGesture(_left);
      await two.moveBy(const Offset(0, 100));
      await two.up();
      await tester.pump(swipeHudLinger);
      await one.moveBy(const Offset(0, -54));
      await tester.pump();
      expect(h.writes.map((w) => w.$1).toSet(), {GestureKind.volume});
      expect(h.writes.last.$2, closeTo(0.75, 1e-9));
      await one.up();
      await tester.pump(swipeHudLinger);
      expect(h.spoken, ['Volume 75%']);
    });

    testWidgets('a brightness that cannot be read is ignored silently and volume still works', (tester) async {
      final h = await _pump(tester, harness: _Harness(brightness: null));
      final left = await tester.startGesture(_left);
      await left.moveBy(const Offset(0, -13));
      await tester.pump();
      await left.moveBy(const Offset(0, -54));
      await tester.pump();
      await left.up();
      await tester.pump(swipeHudLinger);
      expect(h.writes, isEmpty);
      expect(h.spoken, isEmpty);
      expect(find.byType(GestureHud), findsNothing);

      final right = await tester.startGesture(_right);
      await right.moveBy(const Offset(0, -13));
      await tester.pump();
      await right.moveBy(const Offset(0, -54));
      await tester.pump();
      await right.up();
      await tester.pump(swipeHudLinger);
      expect(h.writes.single.$1, GestureKind.volume);
    });

    testWidgets('travel while the level is on its way back still counts', (tester) async {
      final level = Completer<double?>();
      final writes = <double>[];
      final control = SwipeControl(
        enabled: () => true,
        read: (_) => level.future,
        write: (_, v) => writes.add(v),
        announce: (_) {},
        onCommit: (_) {},
      );
      addTearDown(control.dispose);
      await tester.binding.setSurfaceSize(_screen);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(control));
      final finger = await tester.startGesture(_left);
      await finger.moveBy(const Offset(0, -13));
      await finger.moveBy(const Offset(0, -54));
      await tester.pump();
      expect(writes, isEmpty);
      level.complete(0.5);
      await tester.pump();
      expect(writes.single, closeTo(0.75, 1e-9));
      await finger.up();
      await tester.pump(swipeHudLinger);
    });

    testWidgets('a level arriving after the finger has lifted changes nothing', (tester) async {
      final level = Completer<double?>();
      final writes = <double>[], spoken = <String>[];
      final control = SwipeControl(
        enabled: () => true,
        read: (_) => level.future,
        write: (_, v) => writes.add(v),
        announce: spoken.add,
        onCommit: (_) {},
      );
      addTearDown(control.dispose);
      await tester.binding.setSurfaceSize(_screen);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(control));
      final finger = await tester.startGesture(_left);
      await finger.moveBy(const Offset(0, -60));
      await finger.up();
      level.complete(0.5);
      await tester.pump();
      expect(writes, isEmpty);
      expect(spoken, isEmpty);
      expect(find.byType(GestureHud), findsNothing);
    });

    testWidgets('the level shows on its side while dragging and fades after release', (tester) async {
      final h = await _pump(tester);
      expect(find.byType(GestureHud), findsNothing);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      var hud = tester.widget<GestureHud>(find.byType(GestureHud));
      expect(hud.kind, GestureKind.volume);
      expect(hud.level, 0.5);
      expect(hud.visible, isTrue);
      await finger.up();
      await tester.pump(swipeHudLinger - const Duration(milliseconds: 1));
      expect(tester.widget<GestureHud>(find.byType(GestureHud)).visible, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      hud = tester.widget<GestureHud>(find.byType(GestureHud));
      expect(hud.visible, isFalse);
      expect(h.control.hud.value!.level, 0.5);
      await tester.pumpAndSettle();
    });

    testWidgets('another swipe keeps the level up', (tester) async {
      await _pump(tester);
      var finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      await finger.up();
      await tester.pump(const Duration(milliseconds: 300));
      finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<GestureHud>(find.byType(GestureHud)).visible, isTrue);
      await finger.up();
      await tester.pump(swipeHudLinger);
      await tester.pumpAndSettle(const Duration(milliseconds: 700));
    });

    testWidgets('the final level is announced once, on release', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      await finger.moveBy(const Offset(0, -27));
      await tester.pump();
      await finger.moveBy(const Offset(0, -27));
      await tester.pump();
      expect(h.spoken, isEmpty);
      await finger.up();
      await tester.pump(swipeHudLinger);
      expect(h.spoken, ['Volume 75%']);
    });

    testWidgets('a cancelled touch still ends the swipe', (tester) async {
      final h = await _pump(tester);
      final finger = await tester.startGesture(_right);
      await finger.moveBy(const Offset(0, -13));
      await tester.pump();
      await finger.cancel();
      await tester.pump();
      expect(h.spoken, hasLength(1));
      final again = await tester.startGesture(_right);
      await again.moveBy(const Offset(0, -13));
      await tester.pump();
      expect(h.committed, hasLength(2));
      await again.up();
      await tester.pump(swipeHudLinger);
    });
  });

  group('ScreenBrightness', () {
    late List<MethodCall> calls;
    late Object? answer;

    setUp(() {
      calls = [];
      answer = 0.4;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flick/brightness'),
        (call) async {
          calls.add(call);
          final reply = answer;
          if (reply is PlatformException) throw reply;
          return call.method == 'get' ? reply : null;
        },
      );
    });

    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flick/brightness'), null));

    TestWidgetsFlutterBinding.ensureInitialized();

    test('reads the level', () async {
      expect(await ScreenBrightness().read(), 0.4);
    });

    test('a failed read means it cannot be changed', () async {
      answer = PlatformException(code: 'no');
      expect(await ScreenBrightness().read(), isNull);
    });

    test('a failed write is silent', () async {
      answer = PlatformException(code: 'no');
      final brightness = ScreenBrightness()..write(0.5);
      await pumpEventQueue();
      expect(calls.single.arguments, 0.5);
      brightness.close();
    });

    testWidgets('closing the player restores the system brightness, after the handoff window', (tester) async {
      final brightness = ScreenBrightness()..open()..write(0.3);
      await tester.pump();
      brightness.close();
      await tester.pump(ScreenBrightness.handoff - const Duration(milliseconds: 1));
      expect(calls.map((c) => c.arguments), [0.3]);
      await tester.pump(const Duration(milliseconds: 1));
      expect(calls.last.method, 'set');
      expect(calls.last.arguments, -1);
    });

    testWidgets('the next episode opening keeps the viewer\'s brightness', (tester) async {
      final brightness = ScreenBrightness()..open()..write(0.3);
      await tester.pump();
      brightness.close();
      await tester.pump(const Duration(milliseconds: 500));
      brightness.open();
      await tester.pump(const Duration(seconds: 10));
      expect(calls.map((c) => c.arguments), [0.3]);
      brightness.close();
      await tester.pump(ScreenBrightness.handoff);
      expect(calls.last.arguments, -1);
    });

    testWidgets('the next player opening before the old one closes keeps it too', (tester) async {
      final brightness = ScreenBrightness()..open()..write(0.3);
      await tester.pump();
      brightness.open();
      brightness.close();
      await tester.pump(const Duration(seconds: 10));
      expect(calls.map((c) => c.arguments), [0.3]);
      brightness.close();
      await tester.pump(ScreenBrightness.handoff);
      expect(calls.last.arguments, -1);
    });

    testWidgets('a player that never changed it leaves the window alone', (tester) async {
      ScreenBrightness()..open()..close();
      await tester.pump(const Duration(seconds: 10));
      expect(calls, isEmpty);
    });
  });

  group('Settings.swipeControls', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await settings.load();
      device.tv = false;
    });
    tearDown(() => device.tv = false);

    test('defaults on, persists and reloads', () async {
      expect(settings.swipeControls, isTrue);
      await settings.saveSwipeControls(false);
      expect(settings.swipeControls, isFalse);
      await settings.load();
      expect(settings.swipeControls, isFalse);
    });

    Widget app({double text = 1}) => MaterialApp(
      theme: flickTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: const Scaffold(body: SettingsScreen()),
    );

    const label = 'Swipe for brightness and volume';

    testWidgets('the Playback stop has the row, and it saves at 1.3x text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app(text: 1.3));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(settings.swipeControls, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TV has no gesture, so no row', (tester) async {
      device.tv = true;
      await tester.binding.setSurfaceSize(const Size(960, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      // The list is lazy: the row would only exist once the rows around its slot have been built.
      await tester.scrollUntilVisible(find.textContaining('IntroDB'), 60,
        scrollable: find.ancestor(of: find.text('Autoplay next episode'), matching: find.byType(Scrollable)).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('IntroDB'), findsOneWidget);
      expect(find.text(label, skipOffstage: false), findsNothing);
    });
  });
}
