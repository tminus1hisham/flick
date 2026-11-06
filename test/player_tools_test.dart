import 'package:flick/state.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A real store behind the channel: a write can fail, and a reload then returns what was truly saved.
class _Store {
  _Store(WidgetTester tester, [Object? videoFit]) : values = {'flutter.videoFit': ?videoFit} {
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return values;
      if (fail) return false;
      final args = call.arguments as Map;
      values[args['key'] as String] = args['value'] as Object;
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  }
  final Map<String, Object> values;
  bool fail = false;
}

Future<void> _load() async {
  SharedPreferences.resetStatic();
  await settings.load();
}

void main() {
  group('Settings.videoFit', () {
    testWidgets('is Fit until a choice is saved', (tester) async {
      _Store(tester);
      await _load();
      expect(settings.videoFit, BoxFit.contain);
    });

    for (final fit in [BoxFit.contain, BoxFit.cover, BoxFit.fill]) {
      testWidgets('${fit.name} persists and reloads', (tester) async {
        final store = _Store(tester);
        await _load();
        await settings.saveVideoFit(fit);
        expect(store.values['flutter.videoFit'], fit.name);
        await _load();
        expect(settings.videoFit, fit);
      });
    }

    for (final bad in <Object>['zoom', '', 'scaleDown', 5, true]) {
      testWidgets('a bad saved value ($bad) reads as Fit', (tester) async {
        _Store(tester, bad);
        await _load();
        expect(settings.videoFit, BoxFit.contain);
      });
    }

    testWidgets('a failed save throws and reads back the saved choice', (tester) async {
      final store = _Store(tester, 'cover');
      await _load();
      store.fail = true;
      await expectLater(settings.saveVideoFit(BoxFit.fill), throwsStateError);
      await settings.restoreSaved();
      expect(settings.videoFit, BoxFit.cover);
    });
  });
}
