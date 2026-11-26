import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/history.dart' show ContentScope;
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
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async => [
    for (final id in ['tt1270798', 'tt1877832', 'tt0468569'])
      (id: id, type: 'movie', name: id, poster: 'https://ql.test/$id.jpg', releaseInfo: null, scope: null)];
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) {
    if (mode == 'loading' && id == winterSoldier.id) return hold.future;
    if (mode == 'offline') return Future.error(StateError('offline'));
    final main = id == winterSoldier.id;
    final names = {'tt1270798': 'X-Men: First Class', 'tt1877832': 'X-Men: Days of Future Past', 'tt0468569': 'The Dark Knight'};
    return Future.value((id: id, type: type, name: main ? winterSoldier.name : names[id] ?? id, scope: null,
      poster: File('$art/$id.jpg').existsSync() ? 'https://ql.test/$id.jpg' : null,
      background: main ? 'https://ql.test/tt1843866-bg.jpg' : null, logo: null,
      description: main ? info['description'] as String : null, releaseInfo: main ? '2014' : names[id] == null ? null : '2011',
      runtime: main ? info['runtime'] as String : null, imdbRating: main ? info['imdbRating'] as String : null,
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
        for (final state in ['release', 'release', 'story', 'loading', 'offline', 'swapped', if (mode.tv) 'focused']) {
          debugDefaultTargetPlatformOverride = mode.name == 'desktop' ? TargetPlatform.windows : TargetPlatform.android;
          device.tv = mode.tv;
          tester.view.physicalSize = mode.size; tester.view.devicePixelRatio = 1;
          addons = _Addons(info)..mode = state;
          sagaStoryOrder.value = state != 'release';
          await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(debugShowCheckedModeBanner: false,
            theme: flickTheme(tv: mode.tv), shortcuts: mode.tv ? tvShortcuts : null,
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale), disableAnimations: true), child: child!),
            home: Scaffold(body: Builder(builder: (context) => Center(child: TextButton(
              onPressed: () => openQuickLook(context, winterSoldier), child: const Text('Open'))))))));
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
