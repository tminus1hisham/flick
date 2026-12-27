import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/kit/cached_image.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/progress.dart';
import 'package:flick/screens/home.dart';
import 'package:flick/screens/discover.dart' show BrowseScreen, CatalogFeed;
import 'package:flick/screens/movie_queue.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/screens/continue_watching.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/widgets.dart' show Skeleton;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const film = (id: 'tt123', type: 'movie', name: 'Featured film', poster: null, scope: null, releaseInfo: '2026');
const show = (id: 'tt789', type: 'series', name: 'Featured show', poster: null, scope: null, releaseInfo: '2026');
const other = (id: 'tt456', type: 'movie', name: 'Another film', poster: null, scope: null, releaseInfo: '2026');

class HomeAddons extends Addons {
  final source = Addon({'id': 'cinemeta', 'name': 'Cinemeta', 'resources': ['meta'], 'types': ['movie', 'series']},
    'https://example.test', bundled: true);
  bool fail = false;
  List<String> genres = const [];
  bool moviesOnly = false, noCatalogs = false;
  void changed() => notifyListeners();
  Future<List<MetaPreview>>? hold;
  final requests = <String>[];
  final queries = <String?>[];
  @override
  List<Catalog> get catalogs => [for (final type in noCatalogs ? const <String>[] : moviesOnly ? ['movie'] : ['movie', 'series'])
    (addon: source, type: type, id: 'top', name: 'Popular', searchable: true, genres: genres)];
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async {
    requests.add(c.type);
    queries.add(search);
    if (hold != null) return hold!;
    if (fail && c.type == 'series') throw StateError('offline');
    return c.type == 'series' ? [show, show] : [film, other, film];
  }
  @override
  Future<Meta> meta(String type, String id) async => (
    id: id, type: type, name: id, poster: null, background: null, logo: null, description: 'A featured story.',
    scope: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null, genres: const <String>['Fantasy', 'Horror', 'Drama', 'Adventure'],
    trailers: [(source: 'P6AaSMfXHbA', youtube: true)], videos: const <Video>[],
  );
}

Finder counter(String label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Featured title' && (w.properties.value ?? '').endsWith(label));

void main() {
  late HomeAddons fake;
  final originalAddons = addons;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await saved.load(); await history.load(); await settings.load();
    addons = fake = HomeAddons();
    device.tv = false;
  });
  tearDown(() { addons = originalAddons; device.tv = false; TestWidgetsFlutterBinding.ensureInitialized().handleAppLifecycleStateChanged(AppLifecycleState.resumed); });

  Future<void> pump(WidgetTester tester, Widget child, {bool tv = false, bool reduce = false, bool reader = false, double scale = 1.3}) async {
    device.tv = tv;
    tester.view.physicalSize = tv ? const Size(960, 540) : const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), navigatorObservers: [homeRouteObserver],
      home: MediaQuery(data: MediaQueryData(size: tv ? const Size(960, 540) : const Size(360, 640),
        textScaler: TextScaler.linear(scale), disableAnimations: reduce, accessibleNavigation: reader), child: Scaffold(body: child is FeaturedTitles ? SingleChildScrollView(child: child) : child))));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop hover reveals inline search without focus theft; click focuses and typing searches', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pump(tester, const Shortcuts(shortcuts: {SingleActivator(LogicalKeyboardKey.escape): DismissIntent()},
      child: DiscoverScreen()), tv: true, reduce: true, scale: 1);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(0, 0));
    final action = tester.getCenter(find.byTooltip('Browse / Search'));
    await mouse.moveTo(action);
    await tester.pumpAndSettle();
    expect(find.byType(BrowseScreen), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isFalse);
    await tester.tapAt(action);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), 'film');
    await tester.pump(const Duration(milliseconds: 299));
    expect(fake.queries.whereType<String>(), isEmpty);
    await tester.pump(const Duration(milliseconds: 1)); await tester.pumpAndSettle();
    expect(fake.queries.whereType<String>().toSet(), {'film'});
    expect(find.text('Movies'), findsNothing);
    fake.moviesOnly = true; fake.changed(); await tester.pumpAndSettle();
    expect(find.text('Featured show'), findsNothing);
    await tester.enterText(find.byType(TextField), ''); await tester.pumpAndSettle();
    expect(find.byType(FeaturedTitles), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await mouse.moveTo(const Offset(0, 530)); await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Movies'), findsOneWidget);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  for (final moved in [false, true]) {
    testWidgets('TV without history starts on Watch Now, unless the viewer moved first (moved: $moved)', (tester) async {
      fake.hold = null;
      final pending = Completer<List<MetaPreview>>();
      fake.hold = pending.future;
      final scope = FocusScopeNode(); addTearDown(scope.dispose);
      await pump(tester, FocusScope(node: scope, child: const DiscoverScreen()), tv: true, reduce: true, scale: 1);
      enterScope(scope); await tester.pump();
      if (moved) { await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); await tester.pump(); }
      final before = primaryFocus;
      pending.complete([film, other]); await tester.pumpAndSettle();
      if (moved) { expect(primaryFocus, same(before)); }
      else { expect(primaryFocus?.debugLabel, 'Watch Now'); }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('rows are headings, and See all says of what', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, const DiscoverScreen(), scale: 1, reduce: true);
    final row = find.byType(HomeRow, skipOffstage: false).first;
    await tester.ensureVisible(row); await tester.pumpAndSettle();
    final name = tester.widget<HomeRow>(row).label;
    expect(tester.getSemantics(find.text(name).first), isSemantics(label: name, isHeader: true));
    expect(find.bySemanticsLabel('See all, $name'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  testWidgets('the carousel waits for the next artwork, but not for long', (tester) async {
    addTearDown(() => CachedImage.client = http.Client());
    final answers = <String, Completer<http.Response>>{};
    CachedImage.client = MockClient((r) => (answers[r.url.path] ??= Completer()).future);
    MetaPreview pick(int i) => (id: 'tt$i', type: 'movie', name: 'Film $i', poster: 'https://art.test/$i', scope: null, releaseInfo: null);
    await pump(tester, FeaturedTitles(candidates: Future.value([pick(1), pick(2), pick(3)]), active: true, autoplay: false,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}), tv: true, reduce: true, scale: 1);
    await tester.tap(find.byTooltip('Next')); await tester.pump();
    expect(counter('1 of 3'), findsOneWidget, reason: 'its picture is not here yet');
    answers['/2']!.complete(http.Response('', 404)); await tester.pump(); await tester.pump();
    expect(counter('2 of 3'), findsOneWidget, reason: 'answered, so shown at once');
    await tester.tap(find.byTooltip('Next')); await tester.pump(const Duration(milliseconds: 299));
    expect(counter('2 of 3'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2));
    expect(counter('3 of 3'), findsOneWidget, reason: 'a slow picture does not hold the press');
    for (final a in answers.values) { if (!a.isCompleted) a.complete(http.Response('', 404)); }
    await tester.pump(); await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the featured artwork travels to the title page; reduced motion opens it at once', (tester) async {
    for (final reduce in [false, true]) {
      await pump(tester, const DiscoverScreen(), scale: 1, reduce: reduce);
      await tester.ensureVisible(find.byTooltip('More Info')); await tester.pumpAndSettle();
      expect(find.byType(TitleArt), findsOneWidget);
      await tester.tap(find.byTooltip('More Info')); await tester.pump(); await tester.pump();
      if (reduce) {
        expect(find.byType(DiscoverScreen), findsNothing, reason: 'the page is already there');
      } else {
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(DiscoverScreen), findsOneWidget);
      }
      await tester.pumpAndSettle();
      expect(tester.widget<TitleScreen>(find.byType(TitleScreen)).art, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('without a catalog the phone still offers Add a source', (tester) async {
    fake.noCatalogs = true;
    tester.view.physicalSize = const Size(360, 640); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), routes: {'/sources': (_) => const Text('Sources page')},
      home: const Scaffold(body: DiscoverScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a source'));
    await tester.pumpAndSettle();
    expect(find.text('Sources page'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('home refresh retains visible rows until the pending requests finish', (tester) async {
    await pump(tester, const DiscoverScreen(), reduce: true);
    final hero = tester.state(find.byType(FeaturedTitles));
    final pending = Completer<List<MetaPreview>>();
    fake.hold = pending.future;
    final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pump();
    expect(tester.state(find.byType(FeaturedTitles)), same(hero));
    pending.complete([other]);
    await refresh; await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final tv in [false, true]) {
    testWidgets('Watch Again appears on completion, deduplicates shows and opens titles on tv=$tv', (tester) async {
      Widget? opened;
      await pump(tester, WatchAgain(onOpen: (page) => opened = page), tv: tv);
      expect(find.text('Watch Again'), findsNothing);
      Future<void> save(String id, int minutes) => history.save(WatchProgress(type: 'series', videoId: id,
        title: 'Completed show', position: Duration(minutes: minutes), duration: const Duration(minutes: 20)));
      await save('tt123:1:1', 10);
      await tester.pumpAndSettle();
      expect(find.text('Watch Again'), findsNothing);
      await save('tt123:1:1', 19);
      await save('tt123:1:2', 20);
      await tester.pumpAndSettle();
      expect(find.text('Watch Again'), findsOneWidget);
      expect(find.text('Completed show'), findsOneWidget);
      expect(tester.widget<HomeRow>(find.byType(HomeRow)).items.single.id, 'tt123');
      if (tv) {
        final frame = find.descendant(of: find.byType(HomeRow), matching: find.byType(FocusableActionDetector)).first;
        tester.widget<FocusableActionDetector>(frame).focusNode!.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.tap(find.text('Completed show'));
      }
      expect((opened as TitleScreen).preview.id, 'tt123');
      expect(history.position('series', 'tt123:1:2'), Duration.zero);
      await history.clear();
      await tester.pumpAndSettle();
      expect(find.text('Watch Again'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final tv in [false, true]) {
    testWidgets('My List is the one saved row, and See all opens Browse on it on tv=$tv', (tester) async {
      await saved.toggleMyList(show);
      await pump(tester, const DiscoverScreen(), tv: tv, reduce: true, scale: 1);
      final all = find.descendant(of: find.widgetWithText(HomeRow, 'My List'), matching: find.byTooltip('See all'));
      await tester.scrollUntilVisible(all, 200,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
      expect(find.text('Favourites'), findsNothing);
      await tester.ensureVisible(all);
      await tester.pumpAndSettle();
      await tester.tap(all);
      await tester.pumpAndSettle();
      // On the series side, because that is what the list holds; the chip is the selected one.
      final feed = tester.widget<CatalogFeed>(find.byType(CatalogFeed).first);
      expect(feed.saved, [show]);
      expect(find.descendant(of: find.byType(CatalogFeed), matching: find.text('Featured show')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Watch Again keeps custom owners separate and opens Miruro episodes', (tester) async {
    for (final provider in ['one', 'two']) {
      await history.save(WatchProgress(type: 'series', videoId: 'custom:1', scope: (provider: provider, titleId: 'show'),
        title: provider, position: const Duration(minutes: 20), duration: const Duration(minutes: 20)));
    }
    await history.save(const WatchProgress(type: 'series', videoId: 'anilist:42:2', title: 'Anime',
      position: Duration(minutes: 20), duration: Duration(minutes: 20)));
    Widget? opened;
    await pump(tester, WatchAgain(onOpen: (page) => opened = page));
    final row = tester.widget<HomeRow>(find.byType(HomeRow));
    expect(row.items, hasLength(3));
    row.onOpen(row.items.first);
    expect((opened as WatchSourcesScreen).progress.videoId, 'anilist:42:2');
    row.onOpen(row.items.last);
    expect((opened as TitleScreen).preview.scope, (provider: 'one', titleId: 'show'));
  });

  for (final desktop in [false, true]) {
    testWidgets('restrained home hierarchy and growing hero on desktop=$desktop', (tester) async {
      debugDefaultTargetPlatformOverride = desktop ? TargetPlatform.windows : TargetPlatform.android;
      try {
      final preview = GlobalKey();
      final longFilm = (id: film.id, type: film.type, name: 'A very long featured title that wraps across two lines',
        poster: film.poster, scope: film.scope, releaseInfo: film.releaseInfo);
      await pump(tester, FeaturedTitles(candidates: Future.value([longFilm]), active: true, autoplay: false,
        previewKey: preview, onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}), tv: true, reduce: true);
      final title = tester.widget<Text>(find.text(longFilm.name));
      expect(title.style!.fontSize, desktop ? 24 : 28);
      expect(tester.getSize(find.byKey(preview)).height, greaterThanOrEqualTo(desktop ? 360 : 320));
      final synopsis = tester.getRect(find.text('A featured story.'));
      expect(synopsis.width, lessThanOrEqualTo(desktop ? 480 : 560));
      final hero = tester.getRect(find.byKey(preview));
      expect(synopsis.left, hero.left + 24);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, DiscoverScreen(), tv: true, reduce: true);
      expect(find.text('Flick'), findsNothing, reason: 'the rail carries the mark');
      expect(tester.getCenter(find.byTooltip('Movies')).dy, tester.getCenter(find.byTooltip('Browse / Search')).dy);
      expect(tester.getRect(find.byTooltip('Playback queue')).right, greaterThan(800));
      await tester.scrollUntilVisible(find.text('Popular Movies'), 200,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
      expect(tester.widget<Text>(find.text('Popular Movies')).style!.fontSize, desktop ? 18 : 20);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      } finally { debugDefaultTargetPlatformOverride = null; }
    });
  }

  test('previews default off and retain an explicit preference after reload', () async {
    expect(settings.autoplayPreviews, isFalse);
    await settings.saveAutoplayPreviews(true);
    final restored = Settings();
    await restored.load();
    expect(restored.autoplayPreviews, isTrue);
    await restored.saveAutoplayPreviews(false);
    await settings.load();
    expect(settings.autoplayPreviews, isFalse);
  });

  for (final tv in [false, true]) {
    testWidgets('secondary home actions keep labels and compact targets on tv=$tv', (tester) async {
      var taps = 0;
      await pump(tester, Center(child: HomeAction('More Info', Icons.info_outline, () => taps++, link: true)), tv: tv);
      expect(find.text('More Info'), tv ? findsNothing : findsOneWidget);
      if (tv) expect(tester.getSize(find.byType(HomeAction)), const Size(48, 48));
      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pump();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('TV icon targets stay compact inside a stretched list row', (tester) async {
    await pump(tester, ListView(children: [HomeAction('Add a source', Icons.add, () {})]), tv: true);
    final target = find.descendant(of: find.byType(HomeAction), matching: find.byType(FocusFrame));
    expect(tester.getSize(target), const Size(48, 48));
    expect(tester.getSize(find.byTooltip('Add a source')), const Size(48, 48));
    expect(tester.getTopLeft(target).dx, 0);
  });

  testWidgets('home fits small phone and opens the preserved browser', (tester) async {
    await pump(tester, const DiscoverScreen(), reduce: true);
    expect(find.text('Flick'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Browse / Search'));
    await tester.pumpAndSettle();
    expect(find.byType(BrowseScreen), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('refresh invalidates the shared featured catalog once', (tester) async {
    await pump(tester, const DiscoverScreen(), reduce: true);
    expect(fake.requests.where((type) => type == 'movie').length, 1);
    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pumpAndSettle();
    expect(fake.requests.where((type) => type == 'movie').length, 2);
    expect(find.text('Flick'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('carousel timing, pause, reduced motion and hidden tab', (tester) async {
    Widget feature({bool active = true}) => FeaturedTitles(candidates: Future.value([film, other]), active: active,
      autoplay: false, onOpen: (_) {}, onWatch: (_) {}, onRetry: () {});
    await pump(tester, feature());
    final before = tester.widget<Text>(find.byWidgetPredicate((w) => w is Text && (w.data == film.name || w.data == other.name))).data;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 600)); // the crossfade
    expect(find.text(before!), findsNothing);
    await tester.ensureVisible(find.byTooltip('Pause rotation'));
    await tester.tap(find.byTooltip('Pause rotation')); await tester.pump();
    final paused = counter('1 of 2').evaluate().isNotEmpty;
    await tester.pump(const Duration(seconds: 30));
    expect(counter(paused ? '1 of 2' : '2 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Resume rotation')); await tester.pump();
    await tester.pump(const Duration(seconds: 10)); await tester.pump();
    expect(counter(paused ? '2 of 2' : '1 of 2'), findsOneWidget);
    await pump(tester, feature(active: false));
    await tester.pump(const Duration(seconds: 30));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one fake preview stops on hidden tab, route cover and background', (tester) async {
    await settings.saveAutoplayPreviews(true);
    var created = 0, disposed = 0;
    Widget home(bool active) => DiscoverScreen(active: active, previewBuilder: (_, event) => _FakePreview(
      onMount: () { created++; event('playing'); }, onDispose: () => disposed++));
    await pump(tester, home(true));
    expect(find.byType(_FakePreview), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -700)); await tester.pumpAndSettle();
    expect(find.byType(_FakePreview), findsNothing);
    await tester.drag(find.byType(ListView).first, const Offset(0, 900)); await tester.pumpAndSettle();
    expect(find.byType(_FakePreview), findsOneWidget);
    final beforeRoute = disposed;
    final initial = created;
    await tester.tap(find.byTooltip('Browse / Search')); await tester.pumpAndSettle();
    expect(disposed, beforeRoute + 1);
    await tester.pageBack(); await tester.pumpAndSettle();
    expect(created, greaterThan(initial));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(find.byType(_FakePreview), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final previewHeight = tester.getSize(find.byType(FeaturedTitles)).height;
    await pump(tester, home(false));
    expect(find.byType(_FakePreview), findsNothing);
    expect(tester.getSize(find.byType(FeaturedTitles)).height, previewHeight);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('default home keeps trailers unmounted', (tester) async {
    var created = 0;
    await pump(tester, DiscoverScreen(previewBuilder: (_, event) => _FakePreview(
      onMount: () => created++, onDispose: () {})));
    expect(created, 0);
    expect(find.byType(_FakePreview), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV home has focusable controls and no large text overflow', (tester) async {
    await pump(tester, const DiscoverScreen(), tv: true, reduce: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab); await tester.pump();
    expect(primaryFocus, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('catalog rows share movie request and retry series independently', (tester) async {
    fake.fail = true;
    await pump(tester, const DiscoverScreen(), reduce: true);
    await tester.drag(find.byType(ListView).first, const Offset(0, -650)); await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -400)); await tester.pumpAndSettle();
    expect(fake.requests.where((type) => type == 'movie').length, 1);
    final retry = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Retry Popular Series');
    expect(retry, findsOneWidget);
    expect(find.text("Couldn't load this row"), findsOneWidget);
    fake.fail = false;
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry); await tester.pumpAndSettle();
    expect(retry, findsNothing);
    final series = find.byWidgetPredicate((w) => w is HomeRow && w.label == 'Popular Series');
    final all = find.descendant(of: series, matching: find.text('See all'));
    await tester.ensureVisible(all); await tester.pumpAndSettle();
    await tester.tap(all); await tester.pumpAndSettle();
    expect(tester.widget<BrowseScreen>(find.byType(BrowseScreen)).initialCatalog!.type, 'series');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a loading catalog row stands in with posters the size of the real ones', (tester) async {
    final pending = Completer<List<MetaPreview>>();
    fake.hold = pending.future;
    await pump(tester, const DiscoverScreen(), reduce: true, scale: 1);
    await tester.drag(find.byType(ListView).first, const Offset(0, -650)); await tester.pump();
    final posters = find.byWidgetPredicate((w) => w is Skeleton && w.width == 100 && w.height == 150);
    expect(posters, findsWidgets);
    final loading = tester.getSize(find.ancestor(of: posters.first, matching: find.byType(SizedBox)).first).height;
    expect(loading, HomeRow.height(tester.element(posters.first)));
    pending.complete([film, other]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('late featured response after disposal is ignored', (tester) async {
    final pending = Completer<List<MetaPreview>>();
    await pump(tester, FeaturedTitles(candidates: pending.future, active: true, autoplay: false,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}));
    await tester.pumpWidget(const SizedBox());
    pending.complete([film]); await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('blocked preview falls back and reduced motion never starts a preview', (tester) async {
    late ValueChanged<String> event;
    Widget feature() => FeaturedTitles(candidates: Future.value([film, other]), active: true, autoplay: true,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}, previewBuilder: (_, callback) {
        event = callback;
        return _FakePreview(onMount: () => callback('playing'), onDispose: () {});
      });
    await pump(tester, feature());
    expect(find.byType(_FakePreview), findsOneWidget);
    event('blocked'); await tester.pumpAndSettle();
    expect(find.byType(_FakePreview), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, feature(), reduce: true);
    expect(find.byType(_FakePreview), findsNothing);
    final before = counter('1 of 2').evaluate().isNotEmpty;
    await tester.pump(const Duration(seconds: 30));
    expect(counter(before ? '1 of 2' : '2 of 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the carousel does not move by itself under a screen reader', (tester) async {
    await pump(tester, FeaturedTitles(candidates: Future.value([film, other]), active: true, autoplay: false,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}), reader: true);
    expect(counter('1 of 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10)); await tester.pump();
    expect(counter('1 of 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV horizontal row reveals later titles', (tester) async {
    final items = [for (var i = 0; i < 15; i++)
      (id: 'tt${100 + i}', type: 'movie', name: 'Movie $i', poster: null, scope: null, releaseInfo: null)];
    await pump(tester, FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: HomeRow(label: 'Movies', items: items, onOpen: (_) {})), tv: true, reduce: true);
    final frame = find.byWidgetPredicate((w) => w is FocusFrame && w.semanticLabel == 'Movie 0');
    final detector = find.descendant(of: frame, matching: find.byType(FocusableActionDetector));
    tester.widget<FocusableActionDetector>(detector).focusNode!.requestFocus(); await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); await tester.pumpAndSettle();
    }
    expect(primaryFocus?.context?.findAncestorWidgetOfExactType<FocusFrame>()?.semanticLabel, 'Movie 12');
    expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('compact actions keep targets, carousel order, saved state and failures', (tester) async {
    MetaPreview? opened, watching;
    final semantics = tester.ensureSemantics();
    await pump(tester, FeaturedTitles(candidates: Future.value([film, other]), active: true, autoplay: false,
      onOpen: (p) => opened = p, onWatch: (p) => watching = p, onRetry: () {}), tv: true, reduce: true);
    for (final label in ['Previous', 'Pause rotation', 'Next', 'More Info', 'My List']) {
      final target = find.byTooltip(label);
      expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel(label), findsOneWidget);

    }
    final start = tester.widget<Semantics>(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Featured title')).properties.value;
    await tester.ensureVisible(find.byTooltip('Next'));
    await tester.tap(find.byTooltip('Next')); await tester.pump();
    expect(counter(start!), findsNothing);
    await tester.tap(find.byTooltip('Previous')); await tester.pump();
    expect(counter(start), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Watch Now'));
    await tester.tap(find.byTooltip('Watch Now')); await tester.pump();
    expect(watching, isNotNull);
    expect(opened, isNull, reason: 'Watch Now plays; only More Info opens the title page');
    await tester.tap(find.byTooltip('More Info')); await tester.pump();
    expect(opened, watching);
    await tester.tap(find.byTooltip('My List')); await tester.pumpAndSettle();
    expect(saved.inMyList(opened!), isTrue);
    expect(tester.widget<HomeAction>(find.widgetWithIcon(HomeAction, Icons.check)).selected, isTrue);
    await tester.tap(find.byTooltip('Remove from My List')); await tester.pumpAndSettle();
    expect(saved.inMyList(opened!), isFalse);
    expect(find.byTooltip('Watch Trailer'), findsNothing, reason: 'the trailer is on the Title page');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  testWidgets('the phone hero has dots and a pause instead of arrows; the dots carry next and previous', (tester) async {
    final semantics = tester.ensureSemantics();
    final preview = GlobalKey();
    await pump(tester, FeaturedTitles(candidates: Future.value([film, other]), active: true, autoplay: false, previewKey: preview,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}), reduce: true, scale: 1);
    expect(tester.getSize(find.byKey(preview)).height, 280);
    expect(find.byTooltip('Next'), findsNothing);
    expect(find.byTooltip('Previous'), findsNothing);
    for (final label in ['Pause rotation', 'More Info', 'My List']) {
      expect(tester.getSize(find.byTooltip(label)).shortestSide, greaterThanOrEqualTo(48));
    }
    expect(find.byType(SlashMarker), findsOneWidget);
    final node = tester.getSemantics(counter('1 of 2'));
    expect(node, isSemantics(customActions: [const CustomSemanticsAction(label: 'Next title'), const CustomSemanticsAction(label: 'Previous title')]));
    tester.binding.performSemanticsAction(ui.SemanticsActionEvent(type: ui.SemanticsAction.customAction, viewId: tester.view.viewId,
      nodeId: node.id, arguments: CustomSemanticsAction.getIdentifier(const CustomSemanticsAction(label: 'Next title'))));
    await tester.pump();
    expect(counter('2 of 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  for (final tv in [false, true]) {
    testWidgets('an unfinished title comes before the hero, and TV starts on it, on tv=$tv', (tester) async {
      await pump(tester, const DiscoverScreen(), tv: tv, reduce: true, scale: 1);
      expect(find.byType(ContinueWatching).evaluate().isEmpty || tester.getSize(find.byType(ContinueWatching)).isEmpty, isTrue);
      await tester.pumpWidget(const SizedBox());
      await history.save(const WatchProgress(type: 'movie', videoId: 'tt77', title: 'Half seen',
        position: Duration(minutes: 40), duration: Duration(minutes: 100)));
      final scope = FocusScopeNode(); addTearDown(scope.dispose);
      await pump(tester, FocusScope(node: scope, child: const DiscoverScreen()), tv: tv, reduce: true, scale: 1);
      expect(find.text('1:00:00 left'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Half seen')).dy, lessThan(tester.getTopLeft(find.byType(FeaturedTitles, skipOffstage: false)).dy));
      expect(tester.widget<FlickProgress>(find.byType(FlickProgress)).slash, isTrue);
      if (tv) {
        enterScope(scope); await tester.pumpAndSettle();
        expect(primaryFocus?.context?.findAncestorWidgetOfExactType<FocusFrame>()?.semanticLabel, startsWith('Half seen'));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a like brings a row that follows it; losing the like takes the row away', (tester) async {
    fake.genres = ['Fantasy'];
    await pump(tester, const DiscoverScreen(), reduce: true, scale: 1);
    final row = find.byWidgetPredicate((w) => w is HomeRow && w.label.startsWith('Because you liked'), skipOffstage: false);
    expect(row, findsNothing);
    await saved.toggleLike(other.id, type: 'movie');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(row, 150, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
    final shown = tester.widget<HomeRow>(row);
    expect(shown.label, 'Because you liked ${other.id}');
    expect([for (final p in shown.items) p.id], isNot(contains(other.id)));
    await saved.toggleLike(other.id, type: 'movie');
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV icon actions retain focus on save and title return', (tester) async {
    await pump(tester, FeaturedTitles(candidates: Future.value([film, other]), active: true, autoplay: false,
      onOpen: (_) => Navigator.of(tester.element(find.byType(FeaturedTitles))).push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Title details')))), onWatch: (_) {}, onRetry: () {}), tv: true, reduce: true);
    final list = find.byTooltip('My List');
    final focus = tester.widget<FocusableActionDetector>(find.descendant(of: list,
      matching: find.byType(FocusableActionDetector))).focusNode!;
    focus.requestFocus(); await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select); await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    expect(find.byTooltip('Remove from My List'), findsOneWidget);
    final info = find.byTooltip('More Info');
    final infoFocus = tester.widget<FocusableActionDetector>(find.descendant(of: info,
      matching: find.byType(FocusableActionDetector))).focusNode!;
    infoFocus.requestFocus(); await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select); await tester.pumpAndSettle();
    expect(find.text('Title details'), findsOneWidget);
    await tester.binding.handlePopRoute(); await tester.pumpAndSettle();
    expect(infoFocus.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('categories filter the hero, the catalogs and the personal rows', (tester) async {
    await saved.toggleMyList(film); await saved.toggleMyList(show);
    await pump(tester, const DiscoverScreen(), reduce: true);
    await tester.tap(find.byTooltip('Shows')); await tester.pumpAndSettle();
    expect(tester.widget<FeaturedTitles>(find.byType(FeaturedTitles)).candidates, isNotNull);
    expect(find.text(show.name), findsWidgets);
    await tester.drag(find.byType(ListView).first, const Offset(0, -350)); await tester.pumpAndSettle();
    expect(tester.widget<HomeRow>(find.byWidgetPredicate((w) => w is HomeRow && w.label == 'My List')).items, [show]);
    expect(find.byWidgetPredicate((w) => w is HomeRow && w.label == 'Popular Movies'), findsNothing);
    await tester.drag(find.byType(ListView).first, const Offset(0, 1000)); await tester.pumpAndSettle();
    expect(find.byTooltip('Anime'), findsNothing);
    expect(find.byTooltip('Live'), findsNothing);
    await tester.ensureVisible(find.byTooltip('Movies')); await tester.tap(find.byTooltip('Movies')); await tester.pumpAndSettle();
    expect(find.text(show.name), findsNothing);
    expect(fake.requests.where((type) => type == 'movie').length, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('queue opens directly beside Search without the More menu', (tester) async {
    await pump(tester, const DiscoverScreen(), reduce: true);
    expect(find.byTooltip('More'), findsNothing);
    expect(find.text('Viewing history'), findsNothing);
    final search = tester.getRect(find.byTooltip('Browse / Search'));
    final queue = tester.getRect(find.byTooltip('Playback queue'));
    expect(queue.left, greaterThan(search.right));
    expect(queue.top, search.top);
    await tester.tap(find.byTooltip('Playback queue')); await tester.pumpAndSettle();
    expect(find.byType(MovieQueueScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('artwork swipe changes slide with a long title; genres are on the Title page', (tester) async {
    final long = (id: 'tt999', type: 'movie', name: 'A very long title that wraps over multiple lines on a small phone',
      poster: null, scope: null, releaseInfo: null);
    final semantics = tester.ensureSemantics();
    await pump(tester, FeaturedTitles(candidates: Future.value([long, film]), active: true, autoplay: false,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}), reduce: true);
    expect(find.text('Fantasy'), findsNothing);
    expect(counter('1 of 2'), findsOneWidget);
    await tester.flingFrom(tester.getTopLeft(find.byType(FeaturedTitles)) + const Offset(220, 60), const Offset(-200, 0), 800); await tester.pumpAndSettle();
    expect(counter('2 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  testWidgets('featured empty and failed catalogs retain useful feedback and retry', (tester) async {
    await pump(tester, FeaturedTitles(candidates: Future.value([]), active: true, autoplay: false,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () {}), reduce: true);
    expect(find.text('No featured titles listed yet.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    var retries = 0;
    final pending = Completer<List<MetaPreview>>();
    await pump(tester, FeaturedTitles(candidates: pending.future, active: true, autoplay: false,
      onOpen: (_) {}, onWatch: (_) {}, onRetry: () => retries++), reduce: true);
    pending.completeError(StateError('offline')); await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Retry featured titles')); await tester.pump();
    expect(retries, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('long catalog heading wraps beside the lightweight See all action', (tester) async {
    await pump(tester, HomeRow(label: 'A long catalog heading from a custom movie provider',
      items: const [], onOpen: (_) {}, onAll: () {}), reduce: true);
    expect(tester.widget<HomeAction>(find.byType(HomeAction)).link, isTrue);
    expect(tester.getRect(find.byTooltip('See all')).right, lessThanOrEqualTo(360));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  if (const bool.fromEnvironment('EXPORT_HOME')) {
    for (final tv in [false, true]) {
      for (final scale in [1.0, 1.3]) {
      for (final mode in tv ? ['normal', 'loading', 'error', 'preview', 'long'] : ['normal']) {
      testWidgets('export $mode compact ${tv ? 'TV' : 'phone'} layout at $scale', (tester) async {
        await tester.runAsync(() async {
          final text = FontLoader('Manrope');
          for (final weight in [400, 500, 600, 700, 800]) {
            text.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
          }
          await text.load();
          final icons = FontLoader('MaterialIcons')..addFont(File(
            '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
              .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
          await icons.load();
        });
        final boundary = GlobalKey();
        final pending = Completer<List<MetaPreview>>();
        final longFilm = (id: film.id, type: film.type, name: 'A very long featured title that needs two lines to remain readable',
          poster: film.poster, scope: film.scope, releaseInfo: film.releaseInfo);
        final page = mode == 'normal' ? const DiscoverScreen() : FeaturedTitles(
          candidates: mode == 'loading' || mode == 'error' ? pending.future : Future.value([mode == 'long' ? longFilm : film]),
          active: true, autoplay: mode == 'preview', onOpen: (_) {}, onWatch: (_) {}, onRetry: () {},
          previewBuilder: (_, _) => const ColoredBox(color: FlickTokens.surface2, child: Center(child: Text('Preview fixture'))));
        await pump(tester, RepaintBoundary(key: boundary,
          child: ColoredBox(color: FlickTokens.background, child: mode == 'normal' ? page : SingleChildScrollView(child: page))),
          tv: tv, reduce: mode != 'preview', scale: scale);
        if (mode == 'error') { pending.completeError(StateError('offline')); await tester.pumpAndSettle(); }
        if (mode == 'preview') expect(find.text('Preview fixture'), findsOneWidget);
        if (mode == 'normal' && !tv) {
        final heading = tester.renderObject<RenderParagraph>(find.text('Flick'));
        expect(heading.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 5)), hasLength(1));
        }
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
          try {
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory('build/home-refine').create(recursive: true);
            await File('build/home-refine/${tv ? 'tv' : 'phone'}-$scale-$mode.png').writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
      }
      }
    }
  }
}

class _FakePreview extends StatefulWidget {
  const _FakePreview({required this.onMount, required this.onDispose});
  final VoidCallback onMount, onDispose;
  @override
  State<_FakePreview> createState() => _FakePreviewState();
}
class _FakePreviewState extends State<_FakePreview> {
  @override
  void initState() { super.initState(); widget.onMount(); }
  @override
  void dispose() { widget.onDispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => const Text('Preview');
}
