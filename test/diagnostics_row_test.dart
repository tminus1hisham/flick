import 'package:flick/diagnostics.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openApp(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferences.resetStatic();
  await settings.load();
  // An unmocked channel answers on the real clock, which pumpAndSettle does not wait for.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'), (_) async => false);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'), null));
  await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: false), home: const Scaffold(body: SettingsScreen())));
  await tester.pumpAndSettle();
  tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(3);
  await tester.pumpAndSettle();
}

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

void main() {
  const idle = 'App version, device and recent logs, for reporting a problem';

  // The row is Windows-only: only the Windows release writes flick.log.
  testWidgets('Copy diagnostics puts the report on the clipboard and says Copied', variant: _windows, (tester) async {
    appVersion = () async => '9.9.9-test';
    diagnosticsLogDir = () => null;
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _openApp(tester);
    expect(find.text(idle), findsOneWidget);
    await tester.ensureVisible(find.text('Copy diagnostics')); await tester.pumpAndSettle();
    await tester.tap(find.text('Copy diagnostics'));
    await tester.pumpAndSettle();
    expect(copied, contains('Version: 9.9.9-test'));
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4)); await tester.pumpAndSettle();
    expect(find.text(idle), findsOneWidget);
  });

  testWidgets('a failed copy shows the inline failure with Retry', variant: _windows, (tester) async {
    appVersion = () async => '9.9.9-test';
    diagnosticsLogDir = () => null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') throw PlatformException(code: 'nope');
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _openApp(tester);
    await tester.ensureVisible(find.text('Copy diagnostics')); await tester.pumpAndSettle();
    await tester.tap(find.text('Copy diagnostics'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't copy the diagnostics"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('Copied is announced once and the focusable row is not a live region', variant: _windows, (tester) async {
    appVersion = () async => '9.9.9-test';
    diagnosticsLogDir = () => null;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    final announced = <String>[];
    messenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (message) async {
      if (message is Map && message['type'] == 'announce') announced.add((message['data'] as Map)['message'] as String);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, null);
    });
    await _openApp(tester);
    await tester.ensureVisible(find.text('Copy diagnostics')); await tester.pumpAndSettle();
    final handle = tester.ensureSemantics();
    final row = find.ancestor(of: find.text('Copy diagnostics'), matching: find.byType(Semantics));
    for (final semantics in tester.widgetList<Semantics>(row)) {
      expect(semantics.properties.liveRegion, isNot(true));
    }
    await tester.tap(find.text('Copy diagnostics'));
    await tester.pumpAndSettle();
    expect(announced, ['Copied']);
    await tester.pump(const Duration(seconds: 4)); await tester.pumpAndSettle();
    handle.dispose();
  });
}
