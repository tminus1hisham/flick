// Layout evidence only: flutter test --dart-define=EXPORT_CINEMATIC=true test/cinematic_export_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/kit/focus.dart';
import 'package:flick/downloads.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/screens/player_tools.dart';
import 'package:flick/screens/speed.dart';
import 'package:flick/screens/volume.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_screen_test.dart' show FakeEngine;
import 'multiview_test.dart' as multiview_fixture;
import 'package:flick/screens/live_multiview.dart';

class _NoDownloads extends Downloads {
  @override
  Future<void> beginPlayback(Object owner, {int? torrentId}) async {}
  @override
  Future<void> endPlayback(Object owner) async {}
}

class _SceneEngine extends FakeEngine {
  _SceneEngine(this.bright);
  final bool bright;
  @override
  Widget video({Key? key, required BoxFit fit, required SubtitleViewConfiguration subtitleViewConfiguration,
      bool pauseUponEnteringBackgroundMode = true, VideoControlsBuilder? controls,
      Future<void> Function()? onEnterFullscreen, Future<void> Function()? onExitFullscreen}) =>
    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: bright
      ? [FlickTokens.textPrimary, FlickTokens.textSecondary, FlickTokens.surface2]
      : [FlickTokens.surface2, FlickTokens.background, FlickTokens.surface1])), child: const SizedBox.expand());
}

void main() {
  if (!const bool.fromEnvironment('EXPORT_CINEMATIC')) return;
  testWidgets('export instruments and integrated player at real fonts and larger text', (tester) async {
    await tester.runAsync(() async {
      final font = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) { font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf')); }
      await font.load();
      await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
      final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter';
      await (FontLoader('MaterialIcons')..addFont(File('$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)))).load();
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'),
      (call) async => call.method == 'online' ? true : null);
    final originalDownloads = downloads;
    downloads = _NoDownloads();
    final original = newPlayerEngine;
    addTearDown(() { newPlayerEngine = original; downloads = originalDownloads; device.tv = false; debugDefaultTargetPlatformOverride = null; tester.view.reset(); });
    final out = Directory('build/cinematic-visual')..createSync(recursive: true);
    final boundary = GlobalKey();
    Future<void> capture(String name) async {
      await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: name);
      await tester.runAsync(() async {
        final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final picture = await render.toImage();
        final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        picture.dispose();
      });
    }
    Future<void> mount(Size size, double scale, Widget home) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      tester.view.physicalSize = size; tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: device.tv), shortcuts: tvShortcuts,
        debugShowCheckedModeBanner: false, builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!), home: home)));
      await tester.pump(); await tester.pump();
    }
    for (final size in [const Size(360, 640), const Size(640, 360)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        device.tv = false;
        await mount(size, scale, Scaffold(body: Align(alignment: Alignment.bottomRight, child: Builder(builder: (anchor) =>
          TextButton(onPressed: () => showSpeedPopover(anchor, rate: 1.25, onChanged: (_) async {}), child: const Text('Speed'))))));
        await tester.tap(find.text('Speed')); await tester.pumpAndSettle();
        await capture('speed-${size.width.toInt()}-$scale');
      }
    }
    for (final sample in [('tv', const Size(960, 540), TargetPlatform.android),
        ('desktop', const Size(1280, 720), TargetPlatform.windows), ('desktop-large', const Size(1920, 1080), TargetPlatform.windows)]) {
      for (final scale in [1.0, 1.3]) {
        for (final bright in [false, true]) {
          device.tv = true; debugDefaultTargetPlatformOverride = sample.$3;
          SharedPreferences.setMockInitialValues({}); await settings.load();
          final engine = _SceneEngine(bright);
          engine.state = engine.state.copyWith(tracks: const Tracks(audio: [AudioTrack('a', 'Original', 'en')],
            subtitle: [SubtitleTrack('s', 'English', 'en')]));
          newPlayerEngine = () => engine;
          await mount(sample.$2, scale, const PlayerScreen(title: 'The Kid', source: 'https://example.test/film.mp4'));
          engine.duration(const Duration(hours: 1)); engine.playing(true);
          engine.position(const Duration(seconds: 2)); engine.position(const Duration(minutes: 3));
          await tester.pump();
          await engine.observers['chapter-list']!('[{"time":0,"title":"Opening"},{"time":60,"title":"The street"},{"time":1800,"title":"Home"}]');
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
          final prefix = '${sample.$1}-$scale-${bright ? 'bright' : 'dark'}';
          await capture('$prefix-player');
          await tester.tap(find.byTooltip('Player tools')); await tester.pumpAndSettle();
          await capture('$prefix-tools');
          expect(find.byType(PlayerToolsPanel), findsOneWidget);
          await tester.tap(find.text('Picture')); await tester.pumpAndSettle();
          await capture('$prefix-picture');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
          await tester.tap(find.text('Sleep timer')); await tester.pumpAndSettle();
          await capture('$prefix-sleep');
          await tester.tap(find.byTooltip('Close Player tools')); await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Speed')); await tester.pumpAndSettle();
          await capture('$prefix-speed');
          await tester.tap(find.byIcon(Icons.close)); await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Volume')); await tester.pumpAndSettle();
          expect(find.byType(VolumePanel), findsOneWidget);
          await capture('$prefix-volume');
          await tester.tap(find.byTooltip('Close volume')); await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Subtitles')); await tester.pumpAndSettle();
          await capture('$prefix-subtitles');
          await tester.tap(find.text('Audio')); await tester.pumpAndSettle();
          await capture('$prefix-audio');
          await tester.tap(find.text('Subtitles')); await tester.pumpAndSettle();
          await tester.tap(find.text('Adjustments')); await tester.pumpAndSettle();
          await capture('$prefix-adjustments');
          await tester.pumpWidget(const SizedBox()); await tester.pump(const Duration(seconds: 5));
        }
      }
    }
    for (final sample in [('phone', const Size(360, 640), false, TargetPlatform.android, 2),
        ('phone-landscape', const Size(640, 360), false, TargetPlatform.android, 2),
        ('tv', const Size(960, 540), true, TargetPlatform.android, 6),
        ('desktop', const Size(1280, 720), true, TargetPlatform.windows, 6),
        ('desktop-large', const Size(1920, 1080), true, TargetPlatform.windows, 6)]) {
      for (final scale in [1.0, 1.3]) {
        device.tv = sample.$3; debugDefaultTargetPlatformOverride = sample.$4;
        final fixture = multiview_fixture.Fixture();
        for (var i = 1; i <= sample.$5; i++) { fixture.view.add(multiview_fixture.event(i), sample.$5); }
        await mount(sample.$2, scale, LiveMultiviewScreen(controller: fixture.view, managePriority: false));
        await tester.pumpAndSettle();
        await capture('${sample.$1}-$scale-multiview');
        await tester.tapAt(tester.getCenter(find.byKey(ObjectKey(fixture.view.tiles.first))));
        await capture('${sample.$1}-$scale-multiview-controls');
        await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
      }
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
