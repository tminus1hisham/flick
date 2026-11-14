// What the phone shell asks for at launch: only the tab on screen.
import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/main.dart';
import 'package:flick/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Downloads extends Downloads {}

void main() {
  testWidgets('a phone tab asks for nothing until it is first opened, and is kept after', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final urls = <String>[];
    final calls = <String>[];
    addons = Addons(client: MockClient((r) async {
      urls.add('${r.url}');
      return http.Response('{"metas":[]}', 200);
    }));
    await addons.load();
    downloads = _Downloads();
    await saved.load();
    await settings.load();
    await history.load();
    for (final ch in ['flick/live', 'flick/torrent', 'flick/miruro', 'flick/moviepire', 'flick/intro']) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(ch), (c) async {
        calls.add('$ch ${c.method}');
        return null;
      });
    }
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const FlickApp());
    for (var i = 0; i < 40; i++) { await tester.pump(const Duration(milliseconds: 250)); }
    expect(urls, isNotEmpty);
    expect(urls.where((u) => u.contains('kitsu')), isEmpty);
    expect(calls.where((c) => c.contains('downloadEnvironment')), isEmpty);

    await tester.tap(find.text('Anime').last);
    for (var i = 0; i < 8; i++) { await tester.pump(const Duration(milliseconds: 250)); }
    expect(urls.where((u) => u.contains('kitsu')), hasLength(1));

    await tester.tap(find.text('Discover').last);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Anime').last);
    for (var i = 0; i < 8; i++) { await tester.pump(const Duration(milliseconds: 250)); }
    expect(urls.where((u) => u.contains('kitsu')), hasLength(1));
  });
}
