import 'package:flick/screens/settings.dart';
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
  await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const Scaffold(body: SettingsScreen())));
  await tester.pumpAndSettle();
}

Future<void> _stop(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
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
