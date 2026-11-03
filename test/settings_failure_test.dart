import 'package:flick/screens/settings.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
