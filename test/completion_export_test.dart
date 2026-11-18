import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/kit/sheet.dart';
import 'package:flick/screens/completion.dart';
import 'package:flick/screens/replay.dart';
import 'package:flick/state.dart';
import 'package:flick/suggestions.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'completion_test.dart' show film;
import 'restart_test.dart' show episode, show;

void main() {
  if (!const bool.fromEnvironment('EXPORT_COMPLETION')) return;
  testWidgets('export completion and restart on phone, desktop and TV', (tester) async {
    await tester.runAsync(() async {
      final font = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) { font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf')); }
      await font.load();
      await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
      final icons = FontLoader('MaterialIcons')..addFont(File(
        '${Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter'}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      await icons.load();
      SharedPreferences.setMockInitialValues({});
      await settings.load(); await history.load();
    });
    addTearDown(tester.view.reset);
    addTearDown(() => device.tv = false);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final boundary = GlobalKey();
    const MetaPreview successor = (id: 'tt1055369', type: 'movie', name: 'Transformers: Revenge of the Fallen',
      poster: null, releaseInfo: '2009', scope: null);
    const TitleSuggestions suggestions = (story: successor, others: [
      (id: 'tt3', type: 'movie', name: 'A different adventure', poster: null, releaseInfo: '2020', scope: null),
      (id: 'tt4', type: 'movie', name: 'Another story', poster: null, releaseInfo: '2021', scope: null),
      (id: 'tt5', type: 'movie', name: 'The next discovery', poster: null, releaseInfo: '2022', scope: null),
    ]);
    await history.setWatched('movie', successor.id, true);
    for (final mode in [
      (name: 'phone', size: const Size(360, 640), tv: false),
      (name: 'desktop', size: const Size(960, 540), tv: true),
      (name: 'tv', size: const Size(1280, 720), tv: true),
    ]) {
      for (final scale in [1.0, 1.3]) {
        debugDefaultTargetPlatformOverride = mode.name == 'desktop' ? TargetPlatform.windows : TargetPlatform.android;
        device.tv = mode.tv;
        tester.view.physicalSize = mode.size; tester.view.devicePixelRatio = 1;
        for (final state in ['suggestions', 'empty', 'restart', 'episodes']) {
          final meta = show([episode(1), episode(2)]);
          await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: mode.tv),
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: true), child: child!),
            home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () {
              if (state == 'restart' || state == 'episodes') {
                chooseRestartVideo(context, meta);
              } else {
                showFlickSheet<Object>(context, (_) => CompletionPanel(playback: titlePlayback(film), meta: film,
                  suggestions: Future.value(state == 'empty' ? noSuggestions : suggestions)));
              }
            }, child: const Text('Open')))))));
          await tester.tap(find.text('Open')); await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
          if (state == 'episodes') { await tester.tap(find.text('Choose season / episode')); await tester.pump(); await tester.pump(const Duration(milliseconds: 500)); }
          expect(tester.takeException(), isNull, reason: '${mode.name} $scale $state');
          await tester.runAsync(() async {
            final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
            try {
              final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
              final file = File('build/completion-visual/${mode.name}-$scale-$state.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List());
            } finally { image.dispose(); }
          });
          await tester.pumpWidget(const SizedBox()); await tester.pump(const Duration(milliseconds: 400));
        }
      }
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
