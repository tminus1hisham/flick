import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/kit/cached_image.dart';
import 'package:flick/kit/focus.dart';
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
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'restart_test.dart' show episode, show;

void main() {
  if (!const bool.fromEnvironment('EXPORT_COMPLETION')) return;
  testWidgets('export completion and restart on phone, desktop and TV', (tester) async {
    const artwork = bool.fromEnvironment('EXPORT_COMPLETION_ART');
    final previousClient = CachedImage.client;
    final previousHighlight = FocusManager.instance.highlightStrategy;
    addTearDown(() { CachedImage.client = previousClient; });
    addTearDown(() { FocusManager.instance.highlightStrategy = previousHighlight; });
    await tester.runAsync(() async {
      if (artwork) {
        final images = <String, Uint8List>{};
        for (final file in ['background', 'tt1211837', 'tt9419884', 'tt9140560', 'tt6710474']) {
          images['https://completion.test/$file.jpg'] = await File('build/completion-art/$file.jpg').readAsBytes();
        }
        CachedImage.client = MockClient((request) async => http.Response.bytes(images[request.url.toString()]!, 200));
      }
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
    final Meta completed = (id: 'tt1211837', type: 'movie', name: 'Doctor Strange', scope: null,
      poster: artwork ? 'https://completion.test/tt1211837.jpg' : null,
      background: artwork ? 'https://completion.test/background.jpg' : null,
      logo: null, description: null, releaseInfo: '2016', runtime: null, imdbRating: null, credits: null,
      genres: ['Action', 'Fantasy'], trailers: [], videos: []);
    final MetaPreview successor = (id: 'tt9419884', type: 'movie', name: 'Doctor Strange in the Multiverse of Madness',
      poster: artwork ? 'https://completion.test/tt9419884.jpg' : null, releaseInfo: '2022', scope: null);
    final TitleSuggestions suggestions = (story: successor, others: [
      (id: 'tt9140560', type: 'series', name: 'WandaVision', poster: artwork ? 'https://completion.test/tt9140560.jpg' : null, releaseInfo: '2021', scope: null),
      (id: 'tt6710474', type: 'movie', name: 'Everything Everywhere All at Once', poster: artwork ? 'https://completion.test/tt6710474.jpg' : null, releaseInfo: '2022', scope: null),
      for (var n = 0; n < 10; n++) (id: 'ttfixture$n', type: n.isEven ? 'movie' : 'series',
        name: 'Another adventure $n', poster: null, releaseInfo: '2020', scope: null),
    ]);
    for (final mode in [
      (name: 'phone', size: const Size(360, 640), tv: false),
      (name: 'desktop', size: const Size(960, 540), tv: true),
      (name: 'tv', size: const Size(1280, 720), tv: true),
    ]) {
      for (final scale in [1.0, 1.3]) {
        debugDefaultTargetPlatformOverride = mode.name == 'desktop' ? TargetPlatform.windows : TargetPlatform.android;
        device.tv = mode.tv;
        tester.view.physicalSize = mode.size; tester.view.devicePixelRatio = 1;
        for (final state in ['suggestions', 'ranked', 'focused', 'loading', 'error', 'empty', 'restart', 'episodes']) {
          await history.setWatched('movie', successor.id, state == 'suggestions');
          final meta = show([episode(1), episode(2)]);
          await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(debugShowCheckedModeBanner: false, theme: flickTheme(tv: mode.tv),
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: true), child: child!),
            home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () {
              if (state == 'restart' || state == 'episodes') {
                chooseRestartVideo(context, meta);
              } else {
                showCompletion(context, (_) => CompletionPanel(playback: titlePlayback(completed), meta: completed,
                  suggestions: state == 'loading' ? Completer<TitleSuggestions>().future :
                    state == 'error' ? Future<TitleSuggestions>.error(StateError('offline')) :
                    Future.value(state == 'empty' ? noSuggestions : state == 'ranked' ?
                      (story: null, others: [successor, ...suggestions.others]) : suggestions)));
              }
            }, child: const Text('Open')))))));
          await tester.tap(find.text('Open')); await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
          if (artwork) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
            await tester.pump();
          }
          if (state == 'focused') {
            final frame = find.ancestor(of: find.text('Another adventure 9'), matching: find.byType(FocusFrame)).first;
            final detector = find.descendant(of: frame, matching: find.byType(FocusableActionDetector));
            FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
            tester.widget<FocusableActionDetector>(detector).focusNode!.requestFocus();
            await tester.pump(); await tester.pump(const Duration(milliseconds: 200));
            expect(find.text('Another adventure 9').hitTestable(), findsOneWidget);
            expect(find.text('Back').hitTestable(), findsOneWidget);
          }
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
