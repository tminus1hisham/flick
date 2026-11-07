import 'package:flick/screens/home.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('My List rolls back a failed write and can retry from the labelled action', (tester) async {
    var fail = true;
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return <String, Object>{};
      if (call.method == 'setString') return !fail;
      throw PlatformException(code: 'unexpected', message: call.method);
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    device.tv = false;
    await saved.load();
    const film = (id: 'tt123', type: 'movie', name: 'A film', poster: null, scope: null, releaseInfo: null);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(body: SingleChildScrollView(
      child: FeaturedTitles(candidates: Future.value([film]), active: true, autoplay: false,
        onOpen: (_) {}, onWatch: (_) {}, onRetry: () {})))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('My List')); await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('My List')); await tester.pumpAndSettle();
    expect(saved.inMyList(film), isFalse);
    expect(find.text('Could not save My List. Try again.'), findsOneWidget);
    fail = false;
    await tester.ensureVisible(find.byTooltip('My List')); await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('My List')); await tester.pumpAndSettle();
    expect(saved.inMyList(film), isTrue);
    expect(find.text('Could not save My List. Try again.'), findsNothing);
    expect(find.byTooltip('Remove from My List'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
