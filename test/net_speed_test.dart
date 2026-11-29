import 'dart:async';

import 'package:flick/net_speed.dart';
import 'package:flick/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A response that sends a 64 KB chunk every 5 ms until cancelled.
MockClient _endless() => MockClient.streaming((_, _) async => http.StreamedResponse(
    Stream.periodic(const Duration(milliseconds: 5), (_) => List.filled(64 << 10, 0)), 200));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => linkSpeed = null);

  group('measureLink', () {
    test('times the download and stops after the window', () async {
      await measureLink(client: _endless(), window: const Duration(milliseconds: 100))
          .timeout(const Duration(seconds: 5));
      expect(linkSpeed, isNotNull);
      expect(linkSpeed, greaterThan(0));
    });

    test('a failing or refused test leaves no measurement', () async {
      await measureLink(client: MockClient((_) async => throw const SocketLikeError()));
      expect(linkSpeed, isNull);
      await measureLink(client: MockClient((_) async => http.Response('', 503)));
      expect(linkSpeed, isNull);
    });
  });

  group('connectionSpeed', () {
    Future<void> saved(Map<String, Object> prefs) async {
      SharedPreferences.setMockInitialValues(prefs);
      await settings.load();
    }

    test('nothing known means no speed', () async {
      await saved({});
      expect(connectionSpeed(metered: false), isNull);
    });

    test('the link test stands in when nothing is saved', () async {
      await saved({});
      linkSpeed = 5000;
      expect(connectionSpeed(metered: false), 5000);
    });

    test('the saved speed stands alone without a link test', () async {
      await saved({'speedWifi': 3000});
      expect(connectionSpeed(metered: false), 3000);
    });

    test('with both, the lower wins', () async {
      await saved({'speedWifi': 3000});
      linkSpeed = 1000;
      expect(connectionSpeed(metered: false), 1000);
      linkSpeed = 9000;
      expect(connectionSpeed(metered: false), 3000);
    });

    test('metered networks ignore the link test', () async {
      await saved({'speedMetered': 700});
      linkSpeed = 9000;
      expect(connectionSpeed(metered: true), 700);
    });
  });
}

class SocketLikeError implements Exception {
  const SocketLikeError();
}
