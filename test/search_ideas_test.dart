import 'package:flick/addons.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/discover.dart';
import 'package:flick/screens/search_ideas.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fake extends Addons {
  final requests = <({String type, String? search, String? genre})>[];
  final source = Addon({'id': 'fake', 'name': 'Fake'}, 'https://fake.test', bundled: true);
  @override
  List<Catalog> get catalogs => [
    (addon: source, type: 'movie', id: 'top', name: 'Popular', searchable: true, genres: const ['Action', 'Drama']),
    (addon: source, type: 'series', id: 'top', name: 'Popular', searchable: true, genres: const ['Action', 'Drama', 'Talk-Show']),
  ];
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async {
    requests.add((type: c.type, search: search, genre: genre));
    return [(id: '${c.type}1', type: c.type, name: '${search ?? genre ?? 'Any'} ${c.type}', poster: null, scope: null, releaseInfo: null)];
  }
  @override
  Future<Meta> meta(String type, String id) => Future.error(AddonException(AddonError.unreachable));
}

void main() {
  late _Fake fake;
  Future<void> store([List<String> recent = const []]) async {
    SharedPreferences.setMockInitialValues({if (recent.isNotEmpty) 'recentSearches': recent});
    await settings.load();
  }
  setUp(() async { addons = fake = _Fake(); await store(); });
  tearDown(() => device.tv = false);

  test('recent searches: newest first, no duplicates, eight at most, removable', () async {
    for (final q in ['one', 'two', '  ', 'three', 'TWO ', 'four', 'five', 'six', 'seven', 'eight', 'nine']) { await settings.rememberSearch(q); }
    expect(settings.recentSearches, ['nine', 'eight', 'seven', 'six', 'five', 'four', 'TWO', 'three']);
    await settings.forgetSearch('five');
    expect(settings.recentSearches, ['nine', 'eight', 'seven', 'six', 'four', 'TWO', 'three']);
    await settings.clearSearches();
    expect(settings.recentSearches, isEmpty);
  });

  test('genres come from the first movie and first series catalog, once each', () {
    expect([for (final g in searchGenres(fake.catalogs)) '${g.genre} ${g.catalog.type}'], ['Action movie', 'Drama movie', 'Talk-Show series']);
  });

  Future<void> pump(WidgetTester tester, {bool tv = false, double scale = 1, Widget child = const BrowseScreen(initialSearch: true)}) async {
    device.tv = tv;
    tester.view.physicalSize = tv ? const Size(960, 540) : const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), shortcuts: tv ? tvShortcuts : null,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
        disableAnimations: true, textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }
  String? text(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('phone: the empty field offers recents and genres; Close goes back to the catalog', (tester) async {
    await store(['Dune', 'A very long search that could never fit on one phone line']);
    await pump(tester, scale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('Any movie'), findsNothing);
    expect(tester.getRect(find.text('Action')).bottom, lessThan(360), reason: 'genres show above the keyboard');
    await tester.enterText(find.byType(TextField), 'x');
    await tester.pump();
    expect(find.text('Recent searches'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'), findsNothing);
    expect(find.text('Any movie'), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'), findsOneWidget);
  });

  testWidgets('phone: a recent search runs again; a genre opens its catalog and follows Movies / Series', (tester) async {
    await store(['Dune', 'Alien']);
    await pump(tester);
    await tester.tap(find.text('Alien'));
    await tester.pumpAndSettle();
    expect(text(tester), 'Alien');
    expect(find.text('Alien movie'), findsOneWidget);
    expect(settings.recentSearches, ['Alien', 'Dune']);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drama'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchIdeas), findsNothing);
    expect(find.text('Drama movie'), findsOneWidget);
    await tester.tap(find.text('Series'));
    await tester.pumpAndSettle();
    expect(find.text('Drama series'), findsOneWidget);
  });

  testWidgets('typing alone is not remembered; submitting is, and so is opening a result', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'dun');
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('dun movie'), findsOneWidget);
    expect(settings.recentSearches, isEmpty);
    await tester.tap(find.text('dun movie'));
    await tester.pumpAndSettle();
    expect(settings.recentSearches, ['dun']);
    Navigator.of(tester.element(find.byType(BrowseScreen))).popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'dune');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(settings.recentSearches, ['dune', 'dun']);
  });

  testWidgets('TV: Down enters the ideas, removing keeps focus on what is left, Back returns to the catalog', (tester) async {
    await store(['Dune', 'Alien']);
    await pump(tester, tv: true);
    Future<void> key(LogicalKeyboardKey k) async { await tester.sendKeyEvent(k); await tester.pumpAndSettle(); }
    String? focused() => primaryFocus?.debugLabel;
    Focus.of(tester.element(find.text('Dune'))).requestFocus();
    await tester.pumpAndSettle();
    await key(LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Remove search 0');
    await key(LogicalKeyboardKey.select);
    expect(find.text('Dune'), findsNothing);
    expect(focused(), 'Remove search 0', reason: 'Alien took its place');
    await key(LogicalKeyboardKey.select);
    expect(find.text('Recent searches'), findsNothing);
    expect(focused(), 'First genre');
    await key(LogicalKeyboardKey.select);
    expect(find.text('Action movie'), findsOneWidget);
    expect(focused(), 'Discover Movies');
    expect(fake.requests.last, (type: 'movie', search: null, genre: 'Action'));
  });

  testWidgets('TV: Down from the search field reaches the ideas', (tester) async {
    await store(['Dune']);
    await pump(tester, tv: true);
    tester.widget<TextField>(find.byType(TextField)).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    final field = primaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(primaryFocus, isNot(field));
    expect(find.ancestor(of: find.byElementPredicate((e) => e == primaryFocus!.context), matching: find.byType(SearchIdeas)), findsOneWidget);
  });

  testWidgets('Windows Home: hover only reveals the field; a click brings the ideas, and Escape brings Home back', (tester) async {
    await store(['Dune']);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await pump(tester, tv: true, child: const Shortcuts(
      shortcuts: {SingleActivator(LogicalKeyboardKey.escape): DismissIntent()}, child: DiscoverScreen()));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    final button = tester.getCenter(find.byTooltip('Browse / Search'));
    await mouse.moveTo(button);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(SearchIdeas), findsNothing);
    await tester.tapAt(button);
    await tester.pumpAndSettle();
    expect(find.byType(SearchIdeas), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('Dune')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dune'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(fake.requests.last.search, 'Dune');
    expect(find.byType(SearchIdeas), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
}
