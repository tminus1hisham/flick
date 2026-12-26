import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/history.dart' show ContentScope, WatchProgress;
import 'package:flick/kit/cached_image.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/quick_look.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Real-font renders for review and the QA critic: flutter test --dart-define=EXPORT_QUICK_LOOK=true test/quick_look_export_test.dart
/// Artwork is an optional build-only fixture in build/quick-look-art (public Cinemeta images); renders land in build/quick-look-visual.
const art = 'build/quick-look-art';
const wanda = (id: 'tt9140560', type: 'series', name: 'WandaVision', poster: null, scope: null, releaseInfo: '2021');
const standalone = (id: 'tt0000001', type: 'movie', name: 'A Standalone Film', poster: null, scope: null, releaseInfo: '2020');
const winterSoldier = (id: 'tt1843866', type: 'movie', name: 'Captain America: The Winter Soldier', poster: 'https://ql.test/tt1843866.jpg',
  scope: null, releaseInfo: '2014');

class _Addons extends Addons {
  _Addons(this.info);
  final Map<String, dynamic> info;
  String mode = 'success';
  final hold = Completer<Meta>();
  @override
  List<Catalog> get catalogs => [(addon: Addon({'id': 'x', 'name': 'x', 'resources': [], 'catalogs': []}, 'https://ql.test'),
    type: 'movie', id: 'top', name: 'Top', searchable: false, genres: ['Action'])];
  final pending = Completer<List<MetaPreview>>();
  static const names = {'tt1270798': 'X-Men: First Class', 'tt1877832': 'X-Men: Days of Future Past', 'tt0468569': 'The Dark Knight'};
  static const years = {'tt1270798': '2011', 'tt1877832': '2014', 'tt0468569': '2008'};
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async {
    if (mode == 'pending-more') return pending.future;
    return [for (final id in names.keys)
      (id: id, type: 'movie', name: names[id]!, poster: 'https://ql.test/$id.jpg', releaseInfo: years[id], scope: null)];
  }
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) {
    if (mode == 'loading' && id == winterSoldier.id) return hold.future;
    if (mode == 'offline') return Future.error(StateError('offline'));
    if (id == wanda.id || id == standalone.id) {
      final series = id == wanda.id;
      return Future.value((id: id, type: type, name: series ? wanda.name : standalone.name, scope: null, poster: null,
        background: null, logo: null, description: 'A preview description for this title.', releaseInfo: series ? '2021' : '2020',
        runtime: series ? null : '98 min', imdbRating: '7.9', credits: null, genres: const ['Action'], trailers: const <Trailer>[],
        videos: series ? <Video>[for (var e = 1; e <= 9; e++) (id: '${wanda.id}:1:$e', title: 'Episode $e', season: 1, episode: e,
          released: DateTime(2021, 1, e), thumbnail: null, imdb: null)] : const <Video>[]));
    }
    final main = id == winterSoldier.id;
    return Future.value((id: id, type: type, name: main ? winterSoldier.name : names[id] ?? id, scope: null,
      poster: File('$art/$id.jpg').existsSync() ? 'https://ql.test/$id.jpg' : null,
      background: main ? 'https://ql.test/tt1843866-bg.jpg' : null, logo: null,
      description: main ? info['description'] as String : null, releaseInfo: main ? '2014' : years[id],
      runtime: main ? info['runtime'] as String : null, imdbRating: main ? info['imdbRating'] as String : null, credits: null,
      genres: const ['Action', 'Adventure', 'Sci-Fi'], trailers: const <Trailer>[], videos: const <Video>[]));
  }
}

void main() {
  if (!const bool.fromEnvironment('EXPORT_QUICK_LOOK')) return;
  testWidgets('export Quick Look on phone, desktop and TV', (tester) async {
    final previousClient = CachedImage.client;
    final previousHighlight = FocusManager.instance.highlightStrategy;
    addTearDown(() { CachedImage.client = previousClient; FocusManager.instance.highlightStrategy = previousHighlight; });
    final original = addons;
    addTearDown(() => addons = original);
    late Map<String, dynamic> info;
    await tester.runAsync(() async {
      info = jsonDecode(await File('$art/tt1843866.json').readAsString()) as Map<String, dynamic>;
      CachedImage.client = MockClient((r) async {
        final file = File('$art/${r.url.pathSegments.last}');
        return file.existsSync() ? http.Response.bytes(await file.readAsBytes(), 200) : http.Response('', 404);
      });
      final font = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) { font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf')); }
      await font.load();
      await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
      final icons = FontLoader('MaterialIcons')..addFont(File(
        '${Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter'}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      await icons.load();
      SharedPreferences.setMockInitialValues({});
      await settings.load(); await history.load(); await saved.load();
      for (final id in ['tt0371746', 'tt0800080', 'tt1228705', 'tt0800369', 'tt0458339', 'tt0848228', 'tt1300854', 'tt1981115']) {
        await history.setWatched('movie', id, true);
      }
    });
    addTearDown(tester.view.reset);
    addTearDown(() { device.tv = false; sagaStoryOrder.value = false; debugDefaultTargetPlatformOverride = null; });
    final boundary = GlobalKey();
    for (final mode in [
      (name: 'phone', size: const Size(360, 640), tv: false),
      (name: 'desktop', size: const Size(960, 540), tv: true),
      (name: 'tv', size: const Size(1280, 720), tv: true),
    ]) {
      for (final scale in [1.0, 1.3]) {
        // The first 'release' pass only warms the image cache; the second overwrites it.
        for (final state in ['release', 'release', 'story', 'loading', 'offline', 'swapped', 'more', 'series', 'resume',
            'standalone', 'standalone-more', 'pending-more', if (mode.tv) 'focused', if (mode.tv) 'play-focused',
            if (mode.tv) 'retry-focused']) {
          debugClearSagaPosters();
          final preview = state == 'series' ? wanda : state.startsWith('standalone') ? standalone : winterSoldier;
          await tester.runAsync(() async {
            await history.setWatched('series', '${wanda.id}:1:1', state == 'series');
            await history.setWatched('series', '${wanda.id}:1:2', state == 'series');
            if (state == 'resume') {
              await history.save(WatchProgress(type: 'movie', videoId: winterSoldier.id, title: winterSoldier.name,
                position: const Duration(minutes: 42, seconds: 10), duration: const Duration(minutes: 136)));
            } else {
              await history.remove('movie', winterSoldier.id);
            }
          });
          if (state == 'play-focused' || state == 'retry-focused') FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
          debugDefaultTargetPlatformOverride = mode.name == 'desktop' ? TargetPlatform.windows : TargetPlatform.android;
          device.tv = mode.tv;
          tester.view.physicalSize = mode.size; tester.view.devicePixelRatio = 1;
          addons = _Addons(info)..mode = state == 'retry-focused' ? 'offline' : state;
          sagaStoryOrder.value = state != 'release';
          await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(debugShowCheckedModeBanner: false,
            theme: flickTheme(tv: mode.tv), shortcuts: mode.tv ? tvShortcuts : null,
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale), disableAnimations: true), child: child!),
            home: Scaffold(body: Builder(builder: (context) => Center(child: TextButton(
              onPressed: () => openQuickLook(context, preview), child: const Text('Open'))))))));
          await tester.tap(find.text('Open'));
          for (var n = 0; n < 4; n++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
            await tester.pump(const Duration(milliseconds: 300));
          }
          if (state == 'swapped') {
            final guardians = find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').contains('Guardians of the Galaxy, 2014'));
            await tester.ensureVisible(guardians.first); await tester.pump();
            await tester.tap(guardians.first, warnIfMissed: false);
            for (var n = 0; n < 3; n++) {
              await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
              await tester.pump(const Duration(milliseconds: 300));
            }
          }
          if (state == 'retry-focused') { await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pump(const Duration(milliseconds: 200)); }
          if (state == 'more' || state.endsWith('-more')) {
            final more = find.text('More like this');
            await tester.scrollUntilVisible(more, 200, scrollable: find.descendant(of: find.byType(QuickLook),
              matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)).first);
            await tester.pump(const Duration(milliseconds: 400));
          }
          if (state == 'focused') {
            FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
            for (final key in [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowRight]) {
              await tester.sendKeyEvent(key); await tester.pump(const Duration(milliseconds: 200));
            }
          }
          expect(tester.takeException(), isNull, reason: '${mode.name} $scale $state');
          await tester.runAsync(() async {
            final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
            try {
              final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
              final file = File('build/quick-look-visual/${mode.name}-$scale-$state.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List());
            } finally { image.dispose(); }
          });
          await tester.pumpWidget(const SizedBox()); await tester.pump(const Duration(milliseconds: 400));
          FocusManager.instance.highlightStrategy = previousHighlight;
        }
      }
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
