import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/player_toast.dart';
import 'package:flick/screens/torrent_notice.dart';
import 'package:flick/screens/watch_now.dart';
import 'package:flick/stall.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
      final icons = FontLoader('MaterialIcons')..addFont(File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      await icons.load();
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
    Widget skipped(BuildContext _) => video(const PlayerToast(message: 'Skipped intro', actionLabel: 'Undo', onAction: _noop));
    Widget switched(BuildContext _) => video(const PlayerToast(message: 'Switched to 720p'));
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
      await export('toast-undo-$name', size, skipped, scale: scale);
      await export('toast-switched-$name', size, switched, scale: scale);
      await export('notice-$name', size, notice, scale: scale, then: openNotice);
      await export('error-$name', size, failed, scale: scale);
    }
    for (final (name, scale) in [('tv', 1.0), ('tv-1.3', 1.3)]) {
      await export('loading-$name', tv, panel, scale: scale, tv: true);
      await export('toast-undo-$name', tv, skipped, scale: scale, tv: true);
      await export('toast-switched-$name', tv, switched, scale: scale, tv: true);
      await export('notice-$name', tv, notice, scale: scale, tv: true, then: openNotice);
      await export('error-$name', tv, failed, scale: scale, tv: true);
    }
  });
}

void _noop() {}
