import 'dart:async';

import 'package:flick/kit/dial.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/sources.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A real store behind the channel: a write can fail, and a reload then returns what was truly saved.
class _Store {
  _Store(WidgetTester tester, [Map<String, Object> initial = const {}]) : values = {...initial} {
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return values;
      if (!call.method.startsWith('set') && call.method != 'remove') throw PlatformException(code: 'unexpected', message: call.method);
      if (fail) return false;
      final args = call.arguments as Map;
      call.method == 'remove' ? values.remove(args['key']) : values[args['key'] as String] = args['value'] as Object;
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  }
  final Map<String, Object> values;
  bool fail = false;
}

Future<void> _pump(WidgetTester tester) async {
  SharedPreferences.resetStatic();
  await settings.load();
  await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: device.tv), shortcuts: device.tv ? tvShortcuts : null, home: const Scaffold(body: SettingsScreen())));
  await tester.pumpAndSettle();
}

Future<void> _stop(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a failure clearing does not move TV focus off the row below it', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    device.tv = true;
    addTearDown(() { tester.view.reset(); device.tv = false; });
    final store = _Store(tester)..fail = true;
    await _pump(tester);
    await _stop(tester, 'Language');
    final larger = find.ancestor(of: find.byIcon(Icons.add), matching: find.byType(FocusFrame));
    final frame = tester.widget<FocusFrame>(larger);
    FocusManager.instance.rootScope.descendants
      .firstWhere((n) => n.context?.findAncestorWidgetOfExactType<FocusFrame>() == frame && n.canRequestFocus).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select); await tester.pumpAndSettle();
    expect(find.textContaining('Could not save subtitle text size'), findsOneWidget);
    store.fail = false;
    // Down passes Retry, then reaches the row below the failure.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
    final before = FocusManager.instance.primaryFocus;
    expect(before?.context, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.select); await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsNothing);
    expect(FocusManager.instance.primaryFocus, same(before));
    expect(settings.subtitleAppearance.background, isFalse);
  });

  testWidgets('the failure is spoken with Retry, and a failing Retry shows it afresh', (tester) async {
    final semantics = tester.ensureSemantics();
    final store = _Store(tester)..fail = true;
    await _pump(tester);
    await tester.tap(find.text('Autoplay previews')); await tester.pumpAndSettle();
    final live = tester.getSemantics(find.byType(InlineFailure)).getSemanticsData();
    expect(live.label, contains('Retry available'));
    expect(live.label, contains('Could not save Autoplay previews. Still Off.'));
    // Hold the retry's write open: the old failure must already be gone, so the next one is a new node.
    final gate = Completer<void>();
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return store.values;
      await gate.future;
      return false;
    });
    await tester.tap(find.text('Retry')); await tester.pump();
    expect(find.textContaining('Could not save'), findsNothing);
    gate.complete(); await tester.pumpAndSettle();
    expect(find.text('Could not save Autoplay previews. Still Off.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a failure under the last row scrolls above the dial', (tester) async {
    // Short enough that the last row's failure starts below the dial's top.
    tester.view.physicalSize = const Size(360, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    _Store(tester).fail = true;
    await _pump(tester);
    await _stop(tester, 'Language');
    await tester.tap(find.text('Subtitle background')); await tester.pumpAndSettle();
    final message = find.textContaining('Could not save Subtitle background');
    expect(message, findsOneWidget);
    expect(tester.getBottomLeft(message).dy, lessThanOrEqualTo(tester.getTopLeft(find.byType(SettingsDial)).dy));
  });

  testWidgets('a failed save shows the confirmed value, and Retry repeats the attempt', (tester) async {
    final store = _Store(tester)..fail = true;
    await _pump(tester);
    await tester.tap(find.text('Autoplay previews')); await tester.pumpAndSettle();
    expect(find.text('Could not save Autoplay previews. Still Off.'), findsOneWidget);
    expect(settings.autoplayPreviews, isFalse, reason: 'the row must not read back the write that failed');
    store.fail = false;
    await tester.tap(find.text('Retry')); await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsNothing);
    expect(settings.autoplayPreviews, isTrue, reason: 'Retry repeats the attempted value');
    expect(store.values['flutter.autoplayPreviews'], isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failure sits under its own control and is announced', (tester) async {
    final semantics = tester.ensureSemantics();
    final store = _Store(tester)..fail = true;
    await _pump(tester);
    await tester.tap(find.text('Autoplay next episode')); await tester.pumpAndSettle();
    final message = find.text('Could not save Autoplay next episode. Still On.');
    expect(message, findsOneWidget);
    expect(tester.getTopLeft(message).dy, greaterThan(tester.getTopLeft(find.text('Autoplay next episode')).dy));
    expect(tester.getTopLeft(message).dy, lessThan(tester.getTopLeft(find.text('Skip intro button')).dy));
    final live = tester.getSemantics(message).getSemanticsData();
    expect(live.flagsCollection.isLiveRegion, isTrue);
    store.fail = false;
    semantics.dispose();
  });

  testWidgets('saved languages are listed; pickers save, reset to default and report failure', (tester) async {
    final store = _Store(tester, {'flutter.audioLanguage': 'jpn'});
    await _pump(tester);
    await _stop(tester, 'Language');
    expect(find.text('Japanese'), findsOneWidget);
    expect(find.text('Device language'), findsOneWidget);

    await tester.tap(find.text('Audio language')); await tester.pumpAndSettle();
    await tester.tap(find.text('Automatic')); await tester.pumpAndSettle();
    expect(settings.audioLanguage, isNull);

    await tester.tap(find.text('Subtitle language')); await tester.pumpAndSettle();
    await tester.tap(find.text('Off')); await tester.pumpAndSettle();
    expect(settings.subtitleLanguage, 'off');

    store.fail = true;
    await tester.tap(find.text('Subtitle language')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Japanese')); await tester.pumpAndSettle();
    await tester.tap(find.text('Japanese')); await tester.pumpAndSettle();
    expect(find.text('Could not save subtitle language. Still Off.'), findsOneWidget);
    expect(settings.subtitleLanguage, 'off');
  });

  testWidgets('appearance saves, and a failure keeps both the row and the sample at the confirmed value', (tester) async {
    final store = _Store(tester);
    await _pump(tester);
    await _stop(tester, 'Language');
    await tester.tap(find.byIcon(Icons.add)); await tester.pumpAndSettle();
    expect(settings.subtitleAppearance.size, 125);
    expect(find.text('125%'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Sample subtitle')).style!.fontSize, 18 * 1.25);

    store.fail = true;
    await tester.tap(find.byIcon(Icons.add)); await tester.pumpAndSettle();
    expect(find.text('Could not save subtitle text size. Still 125%.'), findsOneWidget);
    expect(find.text('125%'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Sample subtitle')).style!.fontSize, 18 * 1.25);

    await tester.tap(find.text('Subtitle background')); await tester.pumpAndSettle();
    expect(find.text('Could not save Subtitle background. Still On.'), findsOneWidget);
    expect(find.textContaining('subtitle text size'), findsNothing, reason: 'one failure at a time');
  });
}
