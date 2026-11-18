import 'dart:async';

import 'package:flick/desktop_fullscreen.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('com.alexmercerind/media_kit_video');
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    desktopFullscreen.value = false;
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    desktopFullscreen.value = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('fullscreen waits for native success, ignores overlapping presses and retains state on failure', () async {
    final entered = Completer<void>();
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'Utils.EnterNativeFullscreen') {
        await entered.future;
      } else {
        throw PlatformException(code: 'failed');
      }
      return null;
    });
    final pending = toggleDesktopFullscreen();
    expect(desktopFullscreen.value, isFalse);
    await toggleDesktopFullscreen();
    entered.complete();
    await pending;
    expect(desktopFullscreen.value, isTrue);
    expect(calls, ['Utils.EnterNativeFullscreen']);
    await expectLater(toggleDesktopFullscreen(), throwsA(isA<PlatformException>()));
    expect(desktopFullscreen.value, isTrue);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => null);
    await toggleDesktopFullscreen();
    expect(desktopFullscreen.value, isFalse);
  });

  test('restoration waits for an in-flight entry and is idempotent', () async {
    final entered = Completer<void>();
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'Utils.EnterNativeFullscreen') await entered.future;
      return null;
    });
    final toggle = toggleDesktopFullscreen();
    final restore = setDesktopFullscreen(false);
    entered.complete();
    await toggle; await restore;
    expect(desktopFullscreen.value, isFalse);
    expect(calls, ['Utils.EnterNativeFullscreen', 'Utils.ExitNativeFullscreen']);
    await setDesktopFullscreen(false);
    expect(calls.length, 2);
  });

  testWidgets('desktop button paints a quiet tint but its whole 48 dp target activates', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var presses = 0;
    final node = FocusNode();
    addTearDown(node.dispose);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    await tester.pumpWidget(MaterialApp(home: Center(child: FocusFrame.button(
      focusNode: node, semanticLabel: 'Action', onActivate: () => presses++,
      child: const SizedBox.square(dimension: 48, child: Icon(Icons.tune, size: 20))))));
    node.requestFocus();
    await tester.pump();
    final painted = find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusTint);
    final target = tester.getRect(find.byType(FocusFrame));
    expect(target.size, const Size(48, 48));
    expect(painted, findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusRing), findsNothing);
    await tester.tapAt(target.topLeft + const Offset(2, 2));
    expect(presses, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 2);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: target.center);
    await tester.pump();
    expect(painted, findsOneWidget);
    await mouse.removePointer();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Material icons have 32 dp surfaces and at least 48 dp click targets', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var presses = 0;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Center(
      child: IconButton(tooltip: 'Action', onPressed: () => presses++, icon: const Icon(Icons.tune)))));
    final target = tester.getRect(find.byType(IconButton));
    expect(target.width, greaterThanOrEqualTo(48));
    expect(target.height, greaterThanOrEqualTo(48));
    expect(tester.getSize(find.byIcon(Icons.tune)), const Size(20, 20));
    expect(tester.getSize(find.descendant(of: find.byType(IconButton), matching: find.byType(Material))), const Size(32, 32));
    await tester.tapAt(target.topLeft + const Offset(2, 2));
    expect(presses, 1);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('disabled desktop buttons have no active ring and artwork retains its full outline', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    final node = FocusNode();
    addTearDown(node.dispose);
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    try {
      await tester.pumpWidget(MaterialApp(home: Center(child: FocusFrame.button(
        focusNode: node, onActivate: null, child: const SizedBox.square(dimension: 48, child: Icon(Icons.tune))))));
      node.requestFocus();
      await tester.pump();
      final painted = find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusRing);
      expect(painted, findsNothing);
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusTint), findsNothing);
      await tester.pumpWidget(MaterialApp(home: Center(child: FocusFrame.button(
        outline: true, compact: false, focusNode: node, onActivate: () {}, child: const SizedBox(width: 180, height: 240)))));
      await tester.pump();
      expect((tester.widget<CustomPaint>(painted).foregroundPainter! as FocusRing).inset, 0);
    } finally { debugDefaultTargetPlatformOverride = null; }
  });
}
