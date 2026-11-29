// Layout evidence: flutter test --dart-define=EXPORT_DRAMA_FEED=true test/drama_controls_export_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/kit/progress.dart';
import 'package:flick/screens/drama_controls.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  if (!const bool.fromEnvironment('EXPORT_DRAMA_FEED')) return;
  testWidgets('export portrait feed controls with real fonts, safe areas and larger text', (tester) async {
    await tester.runAsync(() async {
      final font = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) {
        font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
      }
      await font.load();
      final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter';
      await (FontLoader('MaterialIcons')..addFont(File('$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)))).load();
    });
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final out = Directory('build/drama-feed-visual')..createSync(recursive: true);
    for (final size in [const Size(360, 640), const Size(390, 844)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        tester.view.physicalSize = size;
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          debugShowCheckedModeBanner: false, theme: flickTheme(),
          home: MediaQuery(data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale),
            padding: const EdgeInsets.only(top: 24, bottom: 16)), child: Scaffold(body: Stack(children: [
              const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [FlickTokens.textSecondary, FlickTokens.surface2, FlickTokens.background])))),
              DramaPortraitControls(title: 'Slowly, Then Forever', subtitle: 'S1 E2 · Episode 2', playing: false,
                enabled: true, onToggle: () {}, onPrevious: () {}, onNext: () {}, onBack: () {},
                onRewind: () {}, onForward: () {}, timeline: const Center(child: FlickProgress(value: .4, color: FlickTokens.accent)),
                position: Text('0:24 / 1:00', style: FlickText.metadata),
                actions: [for (final (label, icon) in [
                  ('Episodes', Icons.video_library_outlined), ('Subtitles', Icons.closed_caption_outlined),
                  ('Next episode', Icons.skip_next), ('Fullscreen', Icons.fullscreen), ('Player tools', Icons.tune),
                ]) IconButton(tooltip: label, onPressed: () {}, icon: Icon(icon))],
              ),
            ]))))));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in ['Episodes', 'Subtitles', 'Next episode', 'Fullscreen', 'Player tools']) {
          expect(tester.getSize(find.byTooltip(label)).shortestSide, greaterThanOrEqualTo(48));
        }
        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('${out.path}/${size.width.toInt()}-$scale.png').writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
