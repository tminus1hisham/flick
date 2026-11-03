import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/kit/live_loading.dart';
import 'package:flick/kit/refresh.dart';
import 'package:flick/live.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/stall.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => device.tv = false);

  Future<void> pump(WidgetTester tester, Widget child, {bool reduced = false, bool ticking = true}) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced), child: TickerMode(enabled: ticking,
        child: Scaffold(body: Center(child: SizedBox(width: 300, child: child)))))));
    await tester.pump();
  }

  testWidgets('all sports have a local scene and a single spoken status; unknown uses Other', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final sport in [...liveSports.keys, -1]) {
      await pump(tester, LiveLoading(sport: sport, label: 'Loading events…'), reduced: true);
      expect(find.bySemanticsLabel('${liveSports[sport] ?? 'Other'}, Loading events…'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    }
    semantics.dispose();
  });

  testWidgets('motion advances, reduced motion and hidden mode stop, disposal removes ticker', (tester) async {
    const loader = LiveLoading(sport: 7, label: 'Opening live stream…');
    await pump(tester, loader);
    final transform = find.descendant(of: find.byType(LiveLoading), matching: find.byType(Transform)).first;
    final before = tester.widget<Transform>(transform).transform.clone();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.widget<Transform>(transform).transform, isNot(before));
    await pump(tester, loader, reduced: true);
    final still = tester.widget<Transform>(transform).transform.clone();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Transform>(transform).transform, still);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await pump(tester, loader, ticking: false);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await pump(tester, loader);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('every sport paints a different frame as its animation advances', (tester) async {
    final boundary = GlobalKey();
    Future<List<int>> pixels() async => (await tester.runAsync(() async {
      final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
      try {
        return (await image.toByteData())!.buffer.asUint8List();
      } finally { image.dispose(); }
    }))!;
    for (final sport in liveSports.keys) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(tester, RepaintBoundary(key: boundary, child: LiveLoading(sport: sport, label: '')));
      final before = await pixels();
      await tester.pump(const Duration(milliseconds: 350));
      expect(await pixels(), isNot(orderedEquals(before)), reason: liveSports[sport]);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('buffering keeps recovery and changes sport without changing movie artwork', (tester) async {
    var switches = 0;
    Widget panel(int? sport) => BufferingPanel(liveSport: sport, title: 'Game',
      view: (phase: BufferPhase.stalled, progress: null, stats: null, offerSwitch: true),
      onSwitch: () => switches++);
    await pump(tester, panel(1), reduced: true);
    await tester.pumpAndSettle();
    expect(tester.widget<LiveLoading>(find.byType(LiveLoading)).sport, 1);
    await pump(tester, panel(7), reduced: true);
    await tester.pumpAndSettle();
    expect(tester.widget<LiveLoading>(find.byType(LiveLoading)).sport, 7);
    await tester.tap(find.text('Try another source'));
    expect(switches, 1);
    await pump(tester, panel(null), reduced: true);
    await tester.pumpAndSettle();
    expect(find.byType(ArtworkProgress), findsOneWidget);
    expect(find.byType(LiveLoading), findsNothing);
  });

  testWidgets('refresh accepts sport feedback and removes it on completion', (tester) async {
    await pump(tester, SizedBox(height: 300, child: FlickRefresh(onRefresh: () async {},
      feedback: const LiveLoading(sport: 2, label: 'Refreshing events…', compact: true),
      child: ListView(children: const [Text('Game')]))), reduced: true);
    await tester.drag(find.byType(ListView), const Offset(0, 180));
    await tester.pump();
    expect(find.byType(LiveLoading), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(LiveLoading), findsNothing);
  });

  if (const bool.fromEnvironment('EXPORT_LIVE_LOADING')) {
    testWidgets('export every sport and phone TV layouts with real fonts', (tester) async {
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
      Future<void> export(String name, Size size, Widget content, {double scale = 1, bool tv = false}) async {
        device.tv = tv;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final boundary = GlobalKey();
        await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(key: boundary, child: Material(color: FlickTokens.background, child: content)))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
          try {
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory('build/live-loading').create(recursive: true);
            await File('build/live-loading/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
          } finally { image.dispose(); }
        });
        expect(tester.takeException(), isNull);
      }
      addTearDown(tester.view.reset);
      await export('sports', const Size(960, 800), GridView.count(crossAxisCount: 4, childAspectRatio: 1.5,
        children: [for (final sport in liveSports.entries) LiveLoading(sport: sport.key, label: sport.value)]));
      for (final tv in [false, true]) {
        for (final scale in [1.0, 1.3]) {
          await export('${tv ? 'tv' : 'phone'}-$scale', tv ? const Size(960, 540) : const Size(360, 640),
            Center(child: SizedBox(width: tv ? 400 : 300, child: Column(mainAxisSize: MainAxisSize.min, children: const [
              LiveLoading(sport: 7, label: 'Opening live stream…'),
              SizedBox(height: 24),
              LiveLoading(sport: 2, label: 'Switching live source…', compact: true),
            ]))), scale: scale, tv: tv);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
