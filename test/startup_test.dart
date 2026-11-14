import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/main.dart';
import 'package:flick/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Addons extends Addons {
  @override
  List<Catalog> get catalogs => const [];
}

class _Downloads extends Downloads {
  var fail = true;
  var starts = 0;

  @override
  Future<void> init() async {
    starts++;
    if (fail) throw StateError('Download queue configuration failed');
  }
}

void main() {
  final originalAddons = addons;
  final originalDownloads = downloads;
  tearDown(() {
    addons = originalAddons;
    downloads = originalDownloads;
  });

  Future<void> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    addons = _Addons();
    await saved.load();
    await settings.load();
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const FlickApp());
    await tester.pumpAndSettle();
  }

  int tab(WidgetTester tester) => tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

  testWidgets('a downloader that fails at launch still opens the app, and Downloads offers Retry', (tester) async {
    final fake = _Downloads();
    downloads = fake;
    await fake.launch();
    await open(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.text('Downloads').last);
    await tester.pumpAndSettle();
    expect(find.text('Downloads could not start. Try again.'), findsOneWidget);

    fake.fail = false;
    await tester.tap(find.text('Retry downloads'));
    await tester.pumpAndSettle();
    expect(fake.starts, 2);
    expect(find.text('Downloads could not start. Try again.'), findsNothing);
  });

  testWidgets('a second tap on the current tab returns it to the top', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Column(children: [
      TextButton(onPressed: () => scrollToTop(context), child: const Text('Top')),
      Expanded(child: ListView(children: [for (var i = 0; i < 50; i++) SizedBox(height: 100, child: Text('$i'))])),
    ]))));
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position..jumpTo(900);
    await tester.tap(find.text('Top'));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
  });

  testWidgets('phone Back on another tab returns to Discover, and Discover lets Back leave', (tester) async {
    downloads = _Downloads()..fail = false;
    await open(tester);
    expect(tester.widget<PopScope>(find.byWidgetPredicate((w) => w is PopScope).first).canPop, isTrue);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(tab(tester), 4);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tab(tester), 0);
  });
}
