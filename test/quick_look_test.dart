import 'package:flick/addons.dart';
import 'package:flick/history.dart' show ContentScope;
import 'package:flick/screens/quick_look.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Captain America: The Winter Soldier: 9th of 52 by release, 10th in story order.
const winterSoldier = (id: 'tt1843866', type: 'movie', name: 'Captain America: The Winter Soldier', poster: null,
  scope: null, releaseInfo: '2014');
const plain = (id: 'tt0000001', type: 'movie', name: 'A standalone film', poster: null, scope: null, releaseInfo: '2020');

class _Addons extends Addons {
  bool fail = false;
  final lookups = <String>[];
  @override
  List<Catalog> get catalogs => const [];
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async {
    lookups.add(id);
    if (fail) throw StateError('offline');
    return (id: id, type: type, name: id == winterSoldier.id ? winterSoldier.name : id, poster: null, background: null,
      logo: null, description: 'Steve Rogers uncovers a conspiracy.', scope: null, releaseInfo: '2014', runtime: '136 min',
      imdbRating: '7.7', credits: null, genres: const <String>['Action'], trailers: const <Trailer>[], videos: const <Video>[]);
  }
}

Finder labelled(Pattern label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label != null &&
  w.properties.label!.contains(label));

/// The card's own vertical list builds lazily: scroll it until [target] exists.
/// Settle and re-centre before tapping: the sheet's own drag can move content after scrolling.
Future<void> reveal(WidgetTester tester, Finder target, {double delta = 120}) async {
  await tester.scrollUntilVisible(target, delta, scrollable: find.descendant(of: find.byType(QuickLook),
    matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)).first);
  await tester.pumpAndSettle();
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  late _Addons fake;
  final original = addons;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await saved.load(); await history.load(); await settings.load();
    addons = fake = _Addons();
    sagaStoryOrder.value = false;
    device.tv = false;
  });
  tearDown(() { addons = original; device.tv = false; sagaStoryOrder.value = false; });

  /// A launcher button; [results] collects what the card handed back.
  Future<void> pump(WidgetTester tester, MetaPreview preview, List<Object?> results,
      {bool tv = false, bool reduce = false, double scale = 1.0}) async {
    device.tv = tv;
    final size = tv ? const Size(960, 540) : const Size(360, 640);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale), disableAnimations: reduce),
      child: Scaffold(body: Builder(builder: (context) => Center(child: TextButton(
        onPressed: () async => results.add(await openQuickLook(context, preview)), child: const Text('open'))))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the franchise position in release order and switches to story order', (tester) async {
    await pump(tester, winterSoldier, []);
    await reveal(tester, find.text('Story'));
    expect(find.text('Marvel Cinematic Universe'), findsWidgets);
    expect(labelled('10 of 52, Guardians of the Galaxy, 2014, next'), findsOneWidget);

    await tester.tap(find.text('Story'));
    await tester.pumpAndSettle();
    expect(sagaStoryOrder.value, isTrue);
    expect(labelled('11 of 52, Guardians of the Galaxy, 2014'), findsOneWidget);
  });

  testWidgets('a strip entry swaps in place; Back steps back, then closes without a result', (tester) async {
    final results = <Object?>[];
    await pump(tester, winterSoldier, results);
    final guardians = labelled('Guardians of the Galaxy, 2014');
    await reveal(tester, guardians);
    await tester.ensureVisible(guardians.first);
    await tester.tap(guardians.first);
    await tester.pumpAndSettle();
    expect(labelled('Quick look, Guardians of the Galaxy'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(labelled('Quick look, Captain America: The Winter Soldier'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(QuickLook), findsNothing);
    expect(results, [null]);
  });

  testWidgets('Play and Details hand back the title currently shown', (tester) async {
    final results = <Object?>[];
    await pump(tester, winterSoldier, results);
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(results.single, (action: QuickLookAction.play, title: winterSoldier));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(results.last, (action: QuickLookAction.details, title: winterSoldier));
  });

  testWidgets('a metadata failure offers Retry and keeps Play, Details and the bundled strip', (tester) async {
    fake.fail = true;
    final results = <Object?>[];
    await pump(tester, winterSoldier, results);
    expect(find.textContaining("Couldn't load details"), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    await reveal(tester, find.textContaining('09 / 52').last);
    expect(find.textContaining('09 / 52'), findsWidgets);

    fake.fail = false;
    await reveal(tester, find.text('Retry'), delta: -120);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't load details"), findsNothing);
    expect(find.textContaining('Steve Rogers'), findsOneWidget);
  });

  for (final failed in [false, true]) {
    testWidgets('Play and Details sit above the fold on a 360x640 phone at 1.0x (failed: $failed)', (tester) async {
      fake.fail = failed;
      await pump(tester, winterSoldier, []);
      for (final label in ['Play', 'Details']) {
        expect(tester.getRect(find.text(label)).bottom, lessThanOrEqualTo(640 - 16), reason: label);
      }
    });
  }

  testWidgets('a title outside every saga has no strip', (tester) async {
    await pump(tester, plain, []);
    expect(find.text('Play'), findsOneWidget);
    expect(find.textContaining(' / '), findsNothing);
    expect(find.text('Story'), findsNothing);
  });

  for (final tv in [false, true]) {
    testWidgets('fits at 1.3x text with reduced motion (${tv ? 'TV' : 'phone'})', (tester) async {
      await pump(tester, winterSoldier, [], tv: tv, reduce: true, scale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Play'), findsWidgets);
      if (tv) {
        final focused = FocusManager.instance.primaryFocus?.context;
        expect(focused, isNotNull);
        expect(find.descendant(of: find.byType(QuickLook), matching: find.byWidget(focused!.widget)), findsOneWidget);
      }
    });
  }

  testWidgets('the Title-page section shares the order choice', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: false), home: Scaffold(body: Builder(builder: (context) =>
      SingleChildScrollView(child: sagaSection(context, winterSoldier, onPlay: (_) {}, onDetails: (_) {})!)))));
    await tester.pumpAndSettle();
    expect(labelled('10 of 52, Guardians of the Galaxy, 2014'), findsOneWidget);
    setSagaOrder(true);
    await tester.pumpAndSettle();
    expect(labelled('11 of 52, Guardians of the Galaxy, 2014'), findsOneWidget);
    expect(sagaSection(tester.element(find.byType(Scaffold)), plain, onPlay: (_) {}, onDetails: (_) {}), isNull);
  });
}
