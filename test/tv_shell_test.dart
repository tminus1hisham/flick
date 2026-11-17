import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/desktop_fullscreen.dart';
import 'package:flick/kit/dial.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/rail.dart';
import 'package:flick/main.dart';
import 'package:flick/screens/anime.dart';
import 'package:flick/screens/discover.dart';
import 'package:flick/screens/sources.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/history.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Addon implements Addon {
  @override
  String get scopeId => id;
  @override
  String get id => 'cinemeta';
  @override
  String get name => 'Cinemeta';
  @override
  String get base => 'https://v3-cinemeta.strem.io';
  @override
  bool get bundled => true;
  @override
  bool get locked => true;
  @override
  bool serves(String resource, String type, String id) => true;
  @override
  List<Catalog> get catalogs => [(addon: this, type: 'movie', id: 'top', name: 'Popular', searchable: true, genres: const [])];
  @override
  String get capability => 'Catalogs';
}

class _Addons extends Addons {
  final _addon = _Addon();
  @override
  List<Catalog> get catalogs => _addon.catalogs;
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async =>
      [(id: 'tt1', type: 'movie', name: 'The Kid', poster: null, scope: null, releaseInfo: '1921')];
}

class _Downloads extends Downloads {}

void main() {
  final originalAddons = addons;
  final originalDownloads = downloads;
  tearDown(() {
    addons = originalAddons;
    downloads = originalDownloads;
    device.tv = false;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  Future<void> pumpApp(WidgetTester tester, {bool tv = true, Size? size, double scale = 1, GlobalKey? boundary}) async {
    const live = MethodChannel('flick/live');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(live, (call) async => call.method == 'events' ? [] : null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(live, null));
    SharedPreferences.setMockInitialValues({});
    addons = _Addons();
    downloads = _Downloads();
    await saved.load();
    await settings.load();
    device.tv = tv;
    if (tv) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    tester.view.physicalSize = size == null ? (tv ? const Size(1920, 1080) : const Size(1080, 1920)) : size * 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.devicePixelRatio = tv ? 2 : 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(key: boundary, child: const FlickApp()));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop F11 and the player action share confirmed native fullscreen state', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    const channel = MethodChannel('com.alexmercerind/media_kit_video');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    try {
      desktopFullscreen.value = false;
      await pumpApp(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await tester.pumpAndSettle();
      expect(desktopFullscreen.value, isTrue);
      final context = tester.element(find.byType(Shell));
      Actions.invoke(context, const FullscreenIntent());
      await tester.pumpAndSettle();
      expect(desktopFullscreen.value, isFalse);
      expect(calls, ['Utils.EnterNativeFullscreen', 'Utils.ExitNativeFullscreen']);
    } finally {
      desktopFullscreen.value = false;
      debugDefaultTargetPlatformOverride = null;
    }
  });

  /// The visible tab's leftmost focusable that isn't a text field (arrows move a caret there).
  FocusNode leftmost(WidgetTester tester, Type screen) {
    final nodes = FocusScope.of(tester.element(find.byType(screen)))
        .traversalDescendants
        .where((n) => n is! FocusScopeNode && n.context!.findAncestorWidgetOfExactType<EditableText>() == null)
        .toList()
      ..sort((a, b) => a.rect.left != b.rect.left ? a.rect.left.compareTo(b.rect.left) : a.rect.top.compareTo(b.rect.top));
    return nodes.first;
  }

  /// The rail item with focus, by its label; null when focus is elsewhere.
  String? railFocus() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null || context.findAncestorWidgetOfExactType<FlickRail>() == null) return null;
    return context.findAncestorWidgetOfExactType<FocusFrame>()?.semanticLabel;
  }

  Finder railLabel(String label) => find.descendant(of: find.byType(FlickRail), matching: find.text(label));

  double labelOpacity(WidgetTester tester, String label) => tester
      .widget<FadeTransition>(find.ancestor(of: railLabel(label), matching: find.byType(FadeTransition)).first)
      .opacity
      .value;

  int shownTab(WidgetTester tester) => tester
      .widget<IndexedStack>(find.ancestor(of: find.byType(DiscoverScreen, skipOffstage: false), matching: find.byType(IndexedStack)))
      .index!;

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  /// Android system Back (the remote's Back reaches Flutter as popRoute).
  Future<void> systemBack(WidgetTester tester) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/navigation', const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute')), (_) {});
    await tester.pumpAndSettle();
  }

  for (final desktop in [false, true]) {
    testWidgets('slim rail keeps targets, safe rings and content offset on desktop=$desktop', (tester) async {
      debugDefaultTargetPlatformOverride = desktop ? TargetPlatform.windows : TargetPlatform.android;
      try {
      await tester.runAsync(() async {
        final font = FontLoader('Manrope')..addFont(rootBundle.load('assets/fonts/Manrope-500.ttf'));
        await font.load();
      });
      await pumpApp(tester, scale: 1.3);
      expect(FlickTv.railColumn, desktop ? 64 : 108);
      expect(FlickTv.railExpanded, desktop ? 192 : 224);
      final start = tester.getTopLeft(find.byType(DiscoverScreen));
      await systemBack(tester);
      final target = find.descendant(of: find.byType(FlickRail),
        matching: find.byWidgetPredicate((w) => w is FocusFrame && w.semanticLabel == 'Discover'));
      final rect = tester.getRect(target);
      expect(rect.height, 48);
      expect(rect.left - FlickTv.ringGap - FlickTv.ringWidth, greaterThanOrEqualTo(desktop ? 0 : FlickTv.insetH));
      expect(tester.widget<Icon>(find.descendant(of: find.byType(FlickRail),
        matching: find.byIcon(Icons.explore_outlined))).size, 20);
      expect(tester.widget<Text>(railLabel('Discover')).style!.fontSize, desktop ? 14 : 16);
      for (final label in ['Discover', 'Anime', 'Live', 'Downloads', 'Sources', 'Settings']) {
        expect(tester.renderObject<RenderParagraph>(railLabel(label)).didExceedMaxLines, isFalse, reason: label);
      }
      expect(tester.getTopLeft(find.byType(DiscoverScreen)), start);
      expect(tester.takeException(), isNull);
      } finally { debugDefaultTargetPlatformOverride = null; }
    });
  }

  if (const bool.fromEnvironment('EXPORT_HOME')) {
    for (final (name, size, desktop) in [
      ('desktop-min', const Size(960, 540), true),
      ('desktop-wide', const Size(1280, 720), true),
      ('tv', const Size(960, 540), false),
    ]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('export full shell $name at $scale', (tester) async {
          debugDefaultTargetPlatformOverride = desktop ? TargetPlatform.windows : TargetPlatform.android;
          try {
          tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
          await tester.runAsync(() async {
            final font = FontLoader('Manrope');
            for (final weight in [400, 500, 600, 700, 800]) {
              font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
            }
            await font.load();
            final icons = FontLoader('MaterialIcons')..addFont(File(
              '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
              .readAsBytes().then((b) => ByteData.sublistView(b)));
            await icons.load();
          });
          final boundary = GlobalKey();
          await pumpApp(tester, size: size, scale: scale, boundary: boundary);
          Future<void> capture(String state) async {
            await tester.runAsync(() async {
              final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
              try {
                final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
                await Directory('build/home-refine').create(recursive: true);
                await File('build/home-refine/$name-$scale-$state.png').writeAsBytes(bytes!.buffer.asUint8List());
              } finally { image.dispose(); }
            });
          }
          await capture('home');
          await systemBack(tester);
          await capture('rail');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          } finally { debugDefaultTargetPlatformOverride = null; }
        });
      }
    }
  }

  testWidgets('a: TV shows the rail and no bottom bar', (tester) async {
    await pumpApp(tester);
    expect(find.byType(FlickRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    for (final icon in [Icons.explore_outlined, animeIcon, Icons.download_outlined, Icons.settings_outlined]) {
      expect(find.descendant(of: find.byType(FlickRail), matching: find.byIcon(icon)), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('rail-panel')), findsNothing, reason: 'collapsed while content has focus');
    expect(tester.getTopLeft(find.byType(DiscoverScreen)).dx, FlickTv.railColumn + FlickTv.contentGap);
  });

  testWidgets('k: on Windows the rail opens under the mouse, Escape or the mouse back button is Back, F11 is fullscreen', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpApp(tester);
      leftmost(tester, DiscoverScreen).requestFocus();
      await tester.pumpAndSettle();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset(FlickTv.railColumn / 2, 270));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('rail-panel'))).width, FlickTv.railExpanded);
      expect(railFocus(), isNull, reason: 'hovering opens the rail without taking focus from the content');
      // Still over the open panel, past the closed column: it stays open.
      await mouse.moveTo(Offset(FlickTv.railExpanded - 8, 270));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rail-panel')), findsOneWidget);
      await mouse.moveTo(const Offset(700, 270));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rail-panel')), findsNothing);

      await key(tester, LogicalKeyboardKey.escape);
      expect(railFocus(), 'Discover', reason: 'Escape takes the Back contract: content to the rail');
      // A click in the content takes focus from the rail, so it closes instead of covering the content.
      final content = leftmost(tester, DiscoverScreen);
      // Shows is clear of the open panel; choosing a category opens nothing that Escape would pop.
      await tester.tapAt(tester.getCenter(find.ancestor(of: find.text('Shows'), matching: find.byType(FocusFrame)).first),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(railFocus(), isNull);
      expect(find.byKey(const ValueKey('rail-panel')), findsNothing);
      content.requestFocus();
      await key(tester, LogicalKeyboardKey.escape);
      expect(railFocus(), 'Discover');

      leftmost(tester, DiscoverScreen).requestFocus();
      await tester.pumpAndSettle();
      final back = await tester.createGesture(kind: PointerDeviceKind.mouse, buttons: kBackMouseButton);
      await back.down(const Offset(700, 270));
      await back.up();
      await back.removePointer();
      await tester.pumpAndSettle();
      expect(railFocus(), 'Discover', reason: 'the mouse back button is Back too');
      expect(calls, isNot(contains('SystemNavigator.pop')));

      const window = MethodChannel('com.alexmercerind/media_kit_video');
      final fullscreen = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(window, (call) async {
        fullscreen.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(window, null));
      await key(tester, LogicalKeyboardKey.f11);
      await key(tester, LogicalKeyboardKey.f11);
      expect(fullscreen, ['Utils.EnterNativeFullscreen', 'Utils.ExitNativeFullscreen']);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('l: Windows Settings offers previews, hides Android updates, and opens Viewing history from App', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final semantics = tester.ensureSemantics();
    try {
      await pumpApp(tester);
      await key(tester, LogicalKeyboardKey.escape);
      for (var i = 0; i < 5; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.enter);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Autoplay previews', skipOffstage: false), findsOneWidget);
      expect(find.byType(UpdateRow, skipOffstage: false), findsNothing, reason: 'the updater installs Android APKs');
      // App stays for Viewing history; only its update row is Android-only.
      expect(tester.widget<SettingsStops>(find.byType(SettingsStops)).labels, ['Playback', 'Language', 'Sources', 'App']);
      expect(find.bySemanticsLabel('Playback, tab 1 of 4'), findsOneWidget);
      await tester.tap(find.text('App'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Viewing history'));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);
    } finally {
      semantics.dispose();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('b: Left from the content edge lands on the selected destination and expands the rail', (tester) async {
    await pumpApp(tester);
    for (final (tab, screen) in [('Discover', DiscoverScreen), ('Anime', AnimeTab)]) {
      leftmost(tester, screen).requestFocus();
      await tester.pumpAndSettle();
      expect(railFocus(), isNull);
      expect(find.byKey(const ValueKey('rail-panel')), findsNothing);

      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(railFocus(), tab);
      expect(tester.getSize(find.byKey(const ValueKey('rail-panel'))).width, FlickTv.railExpanded);
      expect(tester.getTopLeft(find.byKey(const ValueKey('rail-panel'))).dx, 0);
      for (final label in ['Discover', 'Anime', 'Live', 'Downloads', 'Sources', 'Settings']) {
        expect(labelOpacity(tester, label), 1, reason: label);
      }
      expect(tester.getTopLeft(find.byType(screen)).dx, FlickTv.railColumn + FlickTv.contentGap,
          reason: 'the content never shifts');

      if (tab == 'Discover') {
        // The rail last had focus on Anime (it remembers that); entering it again still lands on Discover.
        await key(tester, LogicalKeyboardKey.arrowDown);
        await key(tester, LogicalKeyboardKey.arrowRight);
        await key(tester, LogicalKeyboardKey.arrowLeft);
        expect(railFocus(), 'Discover');

        // Select Anime for the second pass: the nearest rail item to Anime's content is not Anime.
        await key(tester, LogicalKeyboardKey.arrowDown);
        await key(tester, LogicalKeyboardKey.select);
        expect(shownTab(tester), 1);
      }
    }
  });

  testWidgets('c: Right from the rail returns to the item that had focus', (tester) async {
    await pumpApp(tester);
    final item = leftmost(tester, DiscoverScreen);
    item.requestFocus();
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(railFocus(), 'Anime');

    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(item.hasPrimaryFocus, isTrue);
    expect(find.byKey(const ValueKey('rail-panel')), findsNothing, reason: 'collapsed again');
  });

  testWidgets('d: Down from Discover reaches Anime, and Select shows Anime', (tester) async {
    await pumpApp(tester);
    leftmost(tester, DiscoverScreen).requestFocus();
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(railFocus(), 'Discover');

    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(railFocus(), 'Anime');
    expect(shownTab(tester), 0, reason: 'focus alone does not switch');

    await key(tester, LogicalKeyboardKey.select);
    expect(shownTab(tester), 1);
    expect(FocusScope.of(tester.element(find.byType(AnimeTab))).hasFocus, isTrue, reason: 'focus moves into Anime');
  });

  testWidgets('e: Back in the content focuses the rail; Back on the rail exits', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpApp(tester);
    leftmost(tester, DiscoverScreen).requestFocus();
    await tester.pumpAndSettle();

    await systemBack(tester);
    expect(railFocus(), 'Discover');
    expect(calls, isNot(contains('SystemNavigator.pop')));
    expect(find.byType(DiscoverScreen), findsOneWidget, reason: 'the shell stays');

    await systemBack(tester);
    expect(calls, contains('SystemNavigator.pop'));
  });

  testWidgets('f: Sources is a rail destination inside the shell, not a route', (tester) async {
    await pumpApp(tester);
    await systemBack(tester);
    for (var i = 0; i < 4; i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(railFocus(), 'Sources');

    await key(tester, LogicalKeyboardKey.select);
    expect(shownTab(tester), 4);
    expect(find.byType(SourcesScreen), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(SourcesScreen)))!.isFirst, isTrue);
    expect(find.byType(FlickRail), findsOneWidget);
  });

  testWidgets('g: the phone keeps the bottom bar and has no rail', (tester) async {
    await pumpApp(tester, tv: false);
    expect(find.byType(FlickRail), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final tab in ['Discover', 'Anime', 'Live', 'Downloads', 'Settings']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)), findsOneWidget);
    }
    expect(find.byType(SourcesScreen), findsNothing);
  });

  for (final tv in [false, true]) {
    testWidgets('${tv ? 'TV' : 'phone'} Settings saves previews and opens history', (tester) async {
      await pumpApp(tester, tv: tv);
      if (tv) {
        await systemBack(tester);
        for (var i = 0; i < 5; i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(railFocus(), 'Settings');
        await key(tester, LogicalKeyboardKey.select);
      } else {
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Settings')));
        await tester.pumpAndSettle();
      }
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(DiscoverScreen), findsNothing);
      if (tv) {
        expect(FocusScope.of(tester.element(find.byType(SettingsScreen))).hasFocus, isTrue);
        await key(tester, LogicalKeyboardKey.arrowDown);
        await key(tester, LogicalKeyboardKey.select);
      } else {
        await tester.tap(find.text('Autoplay previews'));
        await tester.pumpAndSettle();
      }
      expect(settings.autoplayPreviews, isTrue);
      final restored = Settings();
      await restored.load();
      expect(restored.autoplayPreviews, isTrue);
      // Viewing history lives in the App stop. TV: Up from the first row to the tabs, Right to App.
      if (tv) {
        await key(tester, LogicalKeyboardKey.arrowUp);
        for (var i = 0; i < 3; i++) {
          await key(tester, LogicalKeyboardKey.arrowRight);
        }
      } else {
        tester.widget<PageView>(find.descendant(of: find.byType(SettingsScreen), matching: find.byType(PageView))).controller!.jumpToPage(3);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Viewing history')); await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);
      await tester.tap(find.text('Back')); await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      if (tv) {
        await systemBack(tester);
        expect(railFocus(), 'Settings');
        tester.widget<FlickRail>(find.byType(FlickRail)).onSelect(0);
      } else {
        tester.widget<NavigationBar>(find.byType(NavigationBar)).onDestinationSelected!(0);
      }
      await tester.pumpAndSettle();
      expect(find.byType(DiscoverScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${tv ? 'TV' : 'phone'} Discover category tabs preserve filter and scroll on return', (tester) async {
      await pumpApp(tester, tv: tv);
      await tester.tap(find.byTooltip('Movies')); await tester.pumpAndSettle();
      final home = tester.widget<DiscoverScreen>(find.byType(DiscoverScreen));
      final list = find.descendant(of: find.byType(DiscoverScreen), matching: find.byType(ListView)).first;
      final controller = tester.widget<ListView>(list).controller!;
      controller.jumpTo(80); await tester.pumpAndSettle();
      final offset = controller.offset;
      for (final (callback, tab) in [(home.onAnime!, 1), (home.onLive!, 2)]) {
        callback(); await tester.pumpAndSettle();
        expect(shownTab(tester), tab);
        if (tv) {
          tester.widget<FlickRail>(find.byType(FlickRail)).onSelect(0);
        } else {
          tester.widget<NavigationBar>(find.byType(NavigationBar)).onDestinationSelected!(0);
        }
        await tester.pumpAndSettle();
        expect(controller.offset, offset);
        expect(tester.widget<Semantics>(find.ancestor(of: find.byTooltip('Movies'), matching: find.byType(Semantics)).first)
          .properties.selected, isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('i: entering the rail paints the ring on the selected item (Left, then Back)', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpApp(tester);
    bool ring(String label) => find
        .descendant(
          of: find.descendant(
              of: find.byType(FlickRail),
              matching: find.byWidgetPredicate((w) => w is FocusFrame && w.semanticLabel == label)),
          matching: find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusRing),
        )
        .evaluate()
        .isNotEmpty;

    for (final enter in [() => key(tester, LogicalKeyboardKey.arrowLeft), () => systemBack(tester)]) {
      leftmost(tester, DiscoverScreen).requestFocus();
      await tester.pumpAndSettle();
      expect(ring('Discover'), isFalse);

      await enter();
      expect(railFocus(), 'Discover');
      expect(ring('Discover'), isTrue);
      expect(ring('Anime'), isFalse);
    }
  });

  testWidgets('j: while the rail slides open, the items are clipped to the panel; at rest the ring is whole', (tester) async {
    await pumpApp(tester);
    leftmost(tester, DiscoverScreen).requestFocus();
    await tester.pumpAndSettle();
    final item = find.descendant(
        of: find.byType(FlickRail), matching: find.byWidgetPredicate((w) => w is FocusFrame && w.semanticLabel == 'Discover'));
    final clip = find.descendant(of: find.byKey(const ValueKey('rail-items')), matching: find.byType(ClipRect)).first;
    Rect clipRect() {
      final box = tester.renderObject<RenderClipRect>(clip);
      return MatrixUtils.transformRect(box.getTransformTo(null), box.clipper!.getClip(box.size));
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump(FlickTv.railIn ~/ 3);
    final panel = tester.getRect(find.byKey(const ValueKey('rail-panel')));
    expect(panel.right, lessThan(FlickTv.railExpanded), reason: 'mid-slide');
    expect(clipRect().right, moreOrLessEquals(panel.right, epsilon: 0.01));
    const ring = FlickTv.ringGap + FlickTv.ringWidth;
    expect(tester.getRect(item).right + ring, lessThanOrEqualTo(panel.right),
        reason: 'the item grows with the panel, so its ring is never cut open');

    await tester.pumpAndSettle();
    final rest = tester.getRect(item).inflate(ring);
    final clipped = clipRect();
    expect(clipped.left <= rest.left && clipped.top <= rest.top && clipped.right >= rest.right && clipped.bottom >= rest.bottom,
        isTrue, reason: 'ring $rest inside clip $clipped');
  });

  testWidgets('h: with reduced motion the rail expands in one frame', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester);
    leftmost(tester, DiscoverScreen).requestFocus();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(railFocus(), 'Discover');
    expect(tester.getTopLeft(find.byKey(const ValueKey('rail-panel'))).dx, 0);
    expect(labelOpacity(tester, 'Anime'), 1);
    // The rail's own animation is already at its end (the segment's ink highlight may still fade out).
    final panel = find.ancestor(of: find.byKey(const ValueKey('rail-panel')), matching: find.byType(SlideTransition)).first;
    expect(tester.widget<SlideTransition>(panel).position.status, AnimationStatus.completed);
  });

  testWidgets('a page above the shell can ask for the Downloads tab', (tester) async {
    await pumpApp(tester, tv: false);
    shellTab.value = downloadsTab;
    await tester.pump();
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, downloadsTab);
    expect(shellTab.value, isNull);
  });
}
