import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/history.dart';
import 'package:flick/screens/history.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  if (!const bool.fromEnvironment('EXPORT_HISTORY')) return;
  testWidgets('export history layout with real fonts', (tester) async {
    await tester.runAsync(() async {
      final font = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) {
        font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
      }
      await font.load();
      await (FontLoader('MaterialIcons')..addFont(File(
        '${Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter'}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)))).load();
    });
    SharedPreferences.setMockInitialValues({});
    final store = ViewingHistory();
    await store.save(const WatchProgress(type: 'movie', videoId: 'tt0012349', title: 'The Kid',
      position: Duration(minutes: 18, seconds: 42), duration: Duration(minutes: 53)));
    await store.save(const WatchProgress(type: 'series', videoId: 'tt9140560:1:8', title: 'WandaVision',
      subtitle: 'Season 1, Episode 8 · Previously On', position: Duration(minutes: 12, seconds: 26), duration: Duration(minutes: 47)));
    await store.save(const WatchProgress(type: 'series', videoId: 'tt0460649:1:22', title: 'How I Met Your Mother',
      position: Duration(minutes: 22), duration: Duration(minutes: 22)), next:
      const WatchProgress(type: 'series', videoId: 'tt0460649:2:1', title: 'How I Met Your Mother',
      subtitle: 'Season 2, Episode 1 · Where Were We?', position: Duration.zero, duration: Duration.zero, isNext: true));
    addTearDown(tester.view.reset);
    addTearDown(() => device.tv = false);
    final boundary = GlobalKey();
    for (final mode in [
      (name: 'phone', size: const Size(360, 640), tv: false),
      (name: 'desktop', size: const Size(1440, 900), tv: true),
    ]) {
      for (final scale in [1.0, 1.3]) {
        device.tv = mode.tv;
        tester.view.physicalSize = mode.size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(debugShowCheckedModeBanner: false,
          theme: flickTheme(tv: mode.tv),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale), disableAnimations: true), child: child!), home: HistoryScreen(store))));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final capture = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
          try {
            final bytes = await capture.toByteData(format: ui.ImageByteFormat.png);
            final file = File('build/history-layout/${mode.name}-$scale.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
          } finally { capture.dispose(); }
        });
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    }
  });
}
