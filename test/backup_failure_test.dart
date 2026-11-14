import 'dart:convert';

import 'package:flick/addons.dart';
import 'package:flick/backup.dart';
import 'package:flick/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Its own file: setMockInitialValues elsewhere replaces the store this test fails on purpose.
String _file(Map<String, Object?> data) => jsonEncode({'app': 'flick', 'version': 1, 'data': data});

void main() {
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');

    testWidgets('a failed write puts the old values back and reports the failure', (tester) async {
      final store = <String, Object>{'flutter.autoplayNext': false, 'flutter.audioLanguage': 'fr'};
      // Fails after autoplayNext and audioLanguage are written, so only a rollback can put them back.
      var failAfter = backupKeys.keys.toList().indexOf('subtitleAppearance'), writes = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method.startsWith('getAll')) return store;
        if (failAfter >= 0 && ++writes > failAfter) {
          failAfter = -1; // One failure: the rollback's writes succeed.
          return false;
        }
        final args = call.arguments as Map;
        call.method == 'remove' ? store.remove(args['key']) : store[args['key'] as String] = args['value'] as Object;
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      SharedPreferences.resetStatic();
      await tester.runAsync(() async {
        await settings.load();
        addons = Addons();
        await expectLater(applyBackup(parseBackup(_file({'autoplayNext': true, 'audioLanguage': 'de'})).values), throwsA(isA<StateError>()));
      });
      expect(store['flutter.autoplayNext'], false);
      expect(store['flutter.audioLanguage'], 'fr');
      expect(settings.autoplayNext, isFalse);
      expect(settings.audioLanguage, 'fr');
    });
}
