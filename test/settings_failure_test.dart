import 'package:flick/screens/settings.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('preview preference reports storage failure and can retry', (tester) async {
    var fail = true;
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return <String, Object>{};
      if (call.method == 'setBool') return !fail;
      throw PlatformException(code: 'unexpected', message: call.method);
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await settings.load();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const Scaffold(body: SettingsScreen())));
    await tester.tap(find.byIcon(Icons.videocam_off_outlined)); await tester.pumpAndSettle();
    expect(find.text('Could not save preview preference. Try again.'), findsOneWidget);
    fail = false;
    await tester.tap(find.byWidgetPredicate((w) => w is Tooltip && (w.message?.startsWith('Autoplay previews:') ?? false)));
    await tester.pumpAndSettle();
    expect(find.text('Could not save preview preference. Try again.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('autoplay-next toggles, reports storage failure, and saved defaults are listed', (tester) async {
    var fail = true;
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) {
        return <String, Object>{'flutter.subtitleLanguage': 'off', 'flutter.audioLanguage': 'jpn'};
      }
      if (call.method == 'setBool') return !fail;
      throw PlatformException(code: 'unexpected', message: call.method);
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.resetStatic();
    await settings.load();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const Scaffold(body: SettingsScreen())));
    expect(find.textContaining('Audio language: Japanese'), findsOneWidget);
    expect(find.textContaining('Subtitles: Off'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.skip_next_outlined)); await tester.pumpAndSettle();
    expect(find.text('Could not save autoplay preference. Try again.'), findsOneWidget);
    fail = false;
    await tester.tap(find.byIcon(Icons.skip_next_outlined)); await tester.pumpAndSettle();
    expect(find.text('Could not save autoplay preference. Try again.'), findsNothing);
  });

  testWidgets('language and appearance pickers save, reset to default, and report failure', (tester) async {
    var fail = false;
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return <String, Object>{'flutter.audioLanguage': 'jpn'};
      if (call.method == 'setString' || call.method == 'remove') return !fail;
      throw PlatformException(code: 'unexpected', message: call.method);
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.resetStatic();
    await settings.load();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const Scaffold(body: SettingsScreen())));

    await tester.tap(find.byIcon(Icons.graphic_eq)); await tester.pumpAndSettle();
    await tester.tap(find.text('Automatic')); await tester.pumpAndSettle();
    expect(settings.audioLanguage, isNull);

    await tester.tap(find.byIcon(Icons.subtitles_outlined)); await tester.pumpAndSettle();
    await tester.tap(find.text('Off')); await tester.pumpAndSettle();
    expect(settings.subtitleLanguage, 'off');
    expect(find.textContaining('Subtitles: Off'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.format_size)); await tester.pumpAndSettle();
    await tester.tap(find.text('150%')); await tester.pumpAndSettle();
    expect(settings.subtitleAppearance.size, 150);

    fail = true;
    await tester.tap(find.byIcon(Icons.contrast)); await tester.pumpAndSettle();
    expect(find.text('Could not save subtitle appearance. Try again.'), findsOneWidget);
  });
}
