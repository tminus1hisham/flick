import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/kit/cached_image.dart';
import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/player_toast.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/skip_button.dart';
import 'package:flick/screens/torrent_notice.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/screens/watch_now.dart';
import 'package:flick/skip.dart';
import 'package:flick/stall.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailingAddons extends Addons {
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async => throw AddonException(AddonError.timeout);
}

/// Layout evidence for design review: flutter test --dart-define=EXPORT_AUTOSTREAM=true test/autostream_export_test.dart
void main() {
  if (!const bool.fromEnvironment('EXPORT_AUTOSTREAM')) return;

  testWidgets('export the loading panel, toast and notice on phone and TV', (tester) async {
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
      SharedPreferences.setMockInitialValues({});
      await settings.load();

      // Artwork fixtures, decoded and cached as if they had loaded from the network.
      Future<void> cache(String url, Size size, void Function(Canvas) paint) async {
        final recorder = ui.PictureRecorder();
        paint(Canvas(recorder));
        final image = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
        imageCache.putIfAbsent(CachedImage(url), () => OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image))));
      }
      await cache(_poster, const Size(200, 300), (canvas) => canvas.drawRect(const Rect.fromLTWH(0, 0, 200, 300),
        Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(200, 300), [FlickTokens.accent, FlickTokens.surface2])));
      await cache(_logo, const Size(400, 120), (canvas) {
        final paragraph = (ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: 'Manrope', fontSize: 96, fontWeight: FontWeight.w800))
          ..pushStyle(ui.TextStyle(color: FlickTokens.textPrimary))
          ..addText('THE KID')).build()..layout(const ui.ParagraphConstraints(width: 400));
        canvas.drawParagraph(paragraph, Offset.zero);
      });
    });
    addTearDown(tester.view.reset);
    addTearDown(() => device.tv = false);

    // A bright frame, the hardest case for anything laid over video.
    Widget video(Widget child) => Stack(children: [
      Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        colors: [FlickTokens.textPrimary, FlickTokens.surface2]))),
      ),
      Positioned.fill(child: child),
    ]);

    Future<void> export(String name, Size size, Widget Function(BuildContext) content,
        {double scale = 1, bool tv = false, Future<void> Function()? then}) async {
      device.tv = tv;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final boundary = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: tv),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: size, textScaler: TextScaler.linear(scale)), child: navigator!),
        home: Scaffold(backgroundColor: FlickTokens.background, body: Builder(builder: content)))));
      await tester.pump();
      await then?.call();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() async {
        final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/autostream').create(recursive: true);
          await File('build/autostream/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        } finally { image.dispose(); }
      });
      expect(tester.takeException(), isNull);
    }

    const phone = Size(360, 640), wide = Size(640, 360), large = Size(412, 915), tv = Size(960, 540);
    Widget panel(BuildContext _) => const BufferingPanel(view: (phase: BufferPhase.starting, progress: null), title: 'The Kid', waiting: true);
    Widget poster(BuildContext _) => const BufferingPanel(view: (phase: BufferPhase.starting, progress: null), title: 'The Kid', poster: _poster, waiting: true);
    Widget logo(BuildContext _) => const BufferingPanel(view: (phase: BufferPhase.starting, progress: null), title: 'The Kid', poster: _poster, logo: _logo, waiting: true);
    Widget stalled(BuildContext _) => video(const BufferingPanel(view: (phase: BufferPhase.stalled, progress: 0.6), title: 'The Kid', poster: _poster, logo: _logo, waiting: true));
    Widget offline(BuildContext _) => video(const BufferingPanel(view: (phase: BufferPhase.offline, progress: 0.6), title: 'The Kid', poster: _poster, logo: _logo, waiting: true));
    Widget preferences(BuildContext _) => const SettingsScreen();
    // The real TV bar under the toast, with the title and subtitle the toast has to clear.
    Widget barAndToast(BuildContext _) => video(Stack(children: [
      Positioned.fill(child: TvPlayerControls(title: 'Flash Gordon', subtitle: 'S1 E2 · The Tunnel of Terror',
        position: const Duration(minutes: 2), duration: const Duration(minutes: 10), buffer: const Duration(minutes: 3),
        playing: true, panel: false, tracks: const SizedBox(), muted: false, onVolume: (_) async {},
        buffering: (phase: BufferPhase.hidden, progress: null), onToggle: _noop, onSeek: (_) {}, onExit: _noop,
        onTracks: _noop, onCloseTracks: _noop, onRetry: _noop)),
      const Positioned.fill(child: PlayerToast(message: 'Switched to 720p')),
    ]));
    Future<void> showBar() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
    }
    // A key press puts the app in remote mode, which is when the ring shows.
    Future<void> moveFocus() async {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    Future<void> showSettingsRow() async {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.text('Skip intro button'));
      await tester.pump(const Duration(milliseconds: 400));
    }
    Widget switched(BuildContext _) => video(const PlayerToast(message: 'Switched to 720p'));
    // Over the frame's bright end, the hardest case for something translucent.
    // On TV, where the code really puts it, above the real bar.
    Widget skipOverBar(BuildContext _) => video(TvPlayerControls(title: 'Flash Gordon', subtitle: 'S1 E2 · The Tunnel of Terror',
      position: const Duration(minutes: 2), duration: const Duration(minutes: 10), buffer: const Duration(minutes: 3),
      playing: true, panel: false, tracks: const SizedBox(), muted: false, onVolume: (_) async {},
      buffering: (phase: BufferPhase.hidden, progress: null), onToggle: _noop, onSeek: (_) {}, onExit: _noop,
      onTracks: _noop, onCloseTracks: _noop, onRetry: _noop, skip: const SkipButton(kind: SkipKind.intro)));
    Widget skip(BuildContext _) => Stack(children: [
      Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        colors: [FlickTokens.surface2, FlickTokens.textPrimary])))),
      const Positioned(right: FlickTokens.railGap, bottom: 56, child: SkipButton(kind: SkipKind.intro)),
    ]);
    Widget notice(BuildContext context) => TextButton(onPressed: () => showTorrentNotice(context), child: const Text('open'));
    Widget failed(BuildContext _) => const WatchNowScreen((id: 'tt1', type: 'movie', name: 'The Kid', poster: null, releaseInfo: null, scope: null));
    addons = _FailingAddons();
    addTearDown(() => addons = Addons());
    Future<void> openNotice() async {
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    for (final (name, size, scale) in [('phone', phone, 1.0), ('phone-1.3', phone, 1.3), ('large', large, 1.0), ('landscape', wide, 1.0), ('landscape-1.3', wide, 1.3)]) {
      await export('loading-$name', size, panel, scale: scale);
      await export('toast-switched-$name', size, switched, scale: scale);
      await export('skip-$name', size, skip, scale: scale);
      await export('notice-$name', size, notice, scale: scale, then: openNotice);
      await export('error-$name', size, failed, scale: scale);
      await export('loading-poster-$name', size, poster, scale: scale);
      await export('loading-logo-$name', size, logo, scale: scale);
      await export('buffering-$name', size, stalled, scale: scale);
      await export('offline-$name', size, offline, scale: scale);
      await export('settings-$name', size, preferences, scale: scale, then: showSettingsRow);
    }
    for (final (name, scale) in [('tv', 1.0), ('tv-1.3', 1.3)]) {
      await export('loading-$name', tv, panel, scale: scale, tv: true);
      await export('toast-switched-$name', tv, switched, scale: scale, tv: true);
      await export('skip-$name', tv, skipOverBar, scale: scale, tv: true, then: showBar);
      await export('notice-$name', tv, notice, scale: scale, tv: true, then: openNotice);
      await export('error-$name', tv, failed, scale: scale, tv: true);
      await export('error-focus-$name', tv, failed, scale: scale, tv: true, then: moveFocus);
      await export('notice-focus-$name', tv, notice, scale: scale, tv: true, then: () async {
        await openNotice();
        await moveFocus();
      });
      await export('loading-poster-$name', tv, poster, scale: scale, tv: true);
      await export('loading-logo-$name', tv, logo, scale: scale, tv: true);
      await export('buffering-$name', tv, stalled, scale: scale, tv: true);
      await export('offline-$name', tv, offline, scale: scale, tv: true);
      await export('settings-$name', tv, preferences, scale: scale, tv: true, then: showSettingsRow);
      await export('toast-bar-$name', tv, barAndToast, scale: scale, tv: true, then: showBar);
    }
  });
}

const _poster = 'https://images.example/poster.jpg', _logo = 'https://images.example/logo.png';

void _noop() {}
