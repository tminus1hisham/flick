import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/screens/season_action.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/addons.dart';
import 'package:flick/history.dart' show ContentScope;
import 'package:flick/season_download.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _SeasonAddons extends Addons {
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async => (
    scope: null, id: id, type: type, name: 'The season', poster: null, background: null, logo: null,
    description: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null, genres: const <String>[], trailers: const <Trailer>[],
    videos: [for (var n = 1; n <= 8; n++)
      (id: '$id:2:$n', title: 'Episode $n', season: 2, episode: n, released: null, thumbnail: null, imdb: null)],
  );

  @override
  List<Addon> streamSources(String type, String videoId) => [
    Addon({'id': 'org.test', 'name': 'Test', 'resources': const []}, 'https://example.invalid'),
  ];
}

/// Layout evidence for design review: flutter test --dart-define=EXPORT_SEASON=true test/season_export_test.dart
void main() {
  if (!const bool.fromEnvironment('EXPORT_SEASON')) return;

  SeasonView view(SeasonPhase phase, {int eligible = 8, int found = 3, int queued = 6, int failed = 2, int? busy}) =>
      (phase: phase, season: 2, eligible: eligible, found: found, total: 8, queued: queued, failed: failed, busySeason: busy);

  testWidgets('export the season row in every phase, and the sheet', (tester) async {
    await tester.runAsync(() async {
      final text = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) {
        text.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
      }
      await text.load();
      await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
      final icons = FontLoader('MaterialIcons')..addFont(File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      await icons.load();
    });
    addTearDown(tester.view.reset);
    addTearDown(() => device.tv = false);
    final out = Directory('design/critic/season')..createSync(recursive: true);

    Future<void> export(String name, Widget Function(BuildContext) body,
        {Size size = const Size(360, 640), double scale = 1, bool tv = false, Future<void> Function()? then}) async {
      device.tv = tv;
      FocusManager.instance.highlightStrategy = tv ? FocusHighlightStrategy.alwaysTraditional : FocusHighlightStrategy.automatic;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final boundary = GlobalKey();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: tv),
        debugShowCheckedModeBanner: false,
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: navigator!),
        home: Scaffold(body: Builder(builder: body)))));
      await tester.pump(const Duration(milliseconds: 400));
      await then?.call();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() async {
        final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await render.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    final phases = [
      view(SeasonPhase.idle),
      view(SeasonPhase.searching),
      view(SeasonPhase.waiting),
      view(SeasonPhase.done, queued: 8, failed: 0),
      view(SeasonPhase.partial),
      view(SeasonPhase.stopped, queued: 3, failed: 0),
      view(SeasonPhase.storageFull, queued: 3, failed: 0),
      view(SeasonPhase.downloaded, eligible: 0),
      view(SeasonPhase.downloading, eligible: 0),
      view(SeasonPhase.busy, busy: 1),
    ];
    Widget rows(BuildContext context) => SingleChildScrollView(child: Column(children: [
      for (final v in phases) Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
          child: SeasonAction(v, onAction: () {})),
    ]));

    await export('01-phone-phases', rows, size: const Size(360, 760));
    await export('02-phone-phases-1.3x', rows, size: const Size(360, 900), scale: 1.3);
    await export('03-tv-phases', rows, size: const Size(960, 900), tv: true);

    Widget opener(BuildContext context) => Center(child: TextButton(
      onPressed: () => showSeasonSheet(context, season: 2, episodes: 10, eligible: 8, quality: DownloadQuality.balanced, save: (_) async {}),
      child: const Text('open')));
    Future<void> open() async {
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
    await export('04-phone-sheet', opener, then: open);
    await export('05-phone-sheet-1.3x', opener, scale: 1.3, then: open);
    await export('06-tv-sheet', opener, size: const Size(960, 540), tv: true, then: open);
    Widget none(BuildContext context) => Center(child: TextButton(
      onPressed: () => showSeasonSheet(context, season: 2, episodes: 10, eligible: 0, quality: DownloadQuality.balanced, save: (_) async {}),
      child: const Text('open')));
    await export('07-phone-sheet-nothing-left', none, then: open);
    await export('08-tv-row-focused', (context) => Center(child: SeasonAction(view(SeasonPhase.idle), onAction: () {})),
        size: const Size(960, 200), tv: true, then: () async { await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); });
    Widget failedSave(BuildContext context) => Center(child: TextButton(
      onPressed: () => showSeasonSheet(context, season: 2, episodes: 10, eligible: 8,
          quality: DownloadQuality.balanced, save: (_) async => throw StateError('storage unavailable')),
      child: const Text('open')));
    await export('09-phone-sheet-save-failure', failedSave, then: () async {
      await open();
      await tester.tap(find.text('Best · up to 1080p', findRichText: true));
      await tester.pumpAndSettle();
    });
    final originalAddons = addons;
    addons = _SeasonAddons();
    addTearDown(() => addons = originalAddons);
    Widget title(BuildContext context) => const TitleScreen(
        (id: 'tt1', type: 'series', name: 'The season', poster: null, scope: null, releaseInfo: null));
    await export('10-phone-title', title);
    await export('11-phone-title-1.3x', title, scale: 1.3);
    await export('12-tv-title', title, size: const Size(960, 540), tv: true);
  });
}
