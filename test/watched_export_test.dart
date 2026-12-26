import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _titles = ['Pilot', 'The Long Way Round to Somewhere Else Entirely', 'Cat and Mouse', 'Night Shift', 'The Morning After',
  'Loose Ends'];

class _Addons extends Addons {
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async => (id: id, type: type, name: 'Slow Horses',
    poster: null, background: null, logo: null, description: null, scope: null, releaseInfo: '2022', runtime: '45 min',
    imdbRating: null, credits: null, genres: const <String>[], trailers: const <Trailer>[], videos: [
      for (var e = 1; e <= 6; e++) (id: 'tt1:1:$e', title: _titles[e - 1], season: 1, episode: e,
        released: DateTime(2022, 4, e), thumbnail: null, imdb: null),
      (id: 'tt1:1:7', title: 'Not yet', season: 1, episode: 7, released: DateTime(2099), thumbnail: null, imdb: null),
    ]);
  @override
  Future<Meta> meta(String type, String id) => scopedMeta(type, id, null);
  @override
  List<Addon> streamSources(String type, String videoId) => const [];
}

/// Layout evidence for design review: flutter test --dart-define=EXPORT_WATCHED=true test/watched_export_test.dart
/// Rows: E1 watched, E2 next, E3-E4 untouched, E5 in progress, E6 marked by hand, E7 unaired.
void main() {
  if (!const bool.fromEnvironment('EXPORT_WATCHED')) return;

  testWidgets('export episode rows in every state on phone and TV', (tester) async {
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
    SharedPreferences.setMockInitialValues({});
    await history.load();
    await saved.load();
    await settings.load();
    addons = _Addons();
    await history.save(const WatchProgress(type: 'series', videoId: 'tt1:1:5', title: 'Slow Horses',
      position: Duration(minutes: 18), duration: Duration(minutes: 45)));
    await history.save(const WatchProgress(type: 'series', videoId: 'tt1:1:1', title: 'Slow Horses',
      position: Duration(minutes: 45), duration: Duration(minutes: 45)), next: const WatchProgress(type: 'series',
      videoId: 'tt1:1:2', title: 'Slow Horses', position: Duration.zero, duration: Duration.zero, isNext: true));
    await history.setWatched('series', 'tt1:1:6', true);

    Future<void> export(String name, Size size, {double scale = 1, bool tv = false}) async {
      device.tv = tv;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final boundary = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: tv),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: size, textScaler: TextScaler.linear(scale)), child: navigator!),
        home: const TitleScreen((id: 'tt1', type: 'series', name: 'Slow Horses', poster: null, releaseInfo: '2022', scope: null)))));
      await tester.pumpAndSettle();
      if (!tv) {
        await tester.ensureVisible(find.text('Episodes'));
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() async {
        final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/watched').create(recursive: true);
          await File('build/watched/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        } finally { image.dispose(); }
      });
      expect(tester.takeException(), isNull);
    }

    await export('phone-1.0', const Size(360, 640));
    await export('phone-1.3', const Size(360, 640), scale: 1.3);
    await export('tv-1.0', const Size(960, 540), tv: true);
    await export('tv-1.3', const Size(960, 540), scale: 1.3, tv: true);
    device.tv = false;
    tester.view.reset();
  });
}
