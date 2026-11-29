import 'dart:ui' as ui;

import 'package:flick/kit/cached_image.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/live_loading.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/stall.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BufferView view(BufferPhase phase, {double? progress}) => (phase: phase, progress: progress);

Future<void> pump(WidgetTester tester, BufferView v,
    {double textScale = 1, bool reduce = false,
      bool settle = true, String? logo, String? poster, bool waiting = false, bool held = false}) async {
  await tester.binding.setSurfaceSize(const Size(640, 360)); // the player is landscape-only
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    theme: flickTheme(),
    home: MediaQuery(
      data: MediaQueryData(
          size: const Size(640, 360),
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduce),
      child: Scaffold(body: BufferingPanel(view: v, title: 'The Movie',
        logo: logo, poster: poster, waiting: waiting, held: held)),
    ),
  ));
  // Not pumpAndSettle: unknown progress sweeps for as long as it lasts.
  if (settle) await tester.pump(const Duration(seconds: 1));
}

Finder get revealClip => find.descendant(of: find.byType(ArtworkProgress),
  matching: find.byWidgetPredicate((widget) => widget is ClipRect && widget.clipper != null));

Finder get sweepMask => find.descendant(of: find.byType(ArtworkProgress), matching: find.byType(ShaderMask));

Finder get cardSurface => find.byWidgetPredicate((widget) => widget is DecoratedBox
  && widget.decoration is BoxDecoration && (widget.decoration as BoxDecoration).color == FlickTokens.surface1);

/// An image the test delivers when it chooses, as a slow network would.
class _Slow extends ImageStreamCompleter {
  void deliver(ui.Image image) => setImage(ImageInfo(image: image));
}

Rect reveal(WidgetTester tester) => tester.widget<ClipRect>(revealClip).clipper!
  .getClip(tester.getSize(revealClip));

double revealFraction(WidgetTester tester) => reveal(tester).width / tester.getSize(revealClip).width;

void main() {
  testWidgets('artwork reveals exact widths and clamps progress', (tester) async {
    for (final (progress, fraction) in [
      (null, 0.0), (-1.0, 0.0), (0.0, 0.0), (0.5, 0.5), (1.0, 1.0), (2.0, 1.0),
      (double.nan, 0.0),
    ]) {
      await pump(tester, view(BufferPhase.offline, progress: progress), reduce: true);
      final size = tester.getSize(revealClip);
      expect(tester.getSize(find.byType(ArtworkProgress)).width, 272);
      expect(reveal(tester), Rect.fromLTWH(0, 0, size.width * fraction, size.height));
      expect(find.text('The Movie'), findsNWidgets(2));
    }
  });

  testWidgets('logo falls back to cover and then title text on image errors', (tester) async {
    await pump(tester, view(BufferPhase.starting), settle: false,
      logo: 'https://images.example/logo.png', poster: 'https://images.example/cover.jpg');
    final image = tester.widgetList<Image>(find.byType(Image)).first;
    expect((image.image as CachedImage).url, 'https://images.example/logo.png');
    expect(image.fit, BoxFit.contain);
    final context = tester.element(find.byType(Image).first);
    final cover = image.errorBuilder!(context, Exception('logo unavailable'), null) as Image;
    expect((cover.image as CachedImage).url, 'https://images.example/cover.jpg');
    final fallback = cover.errorBuilder!(context, Exception('cover unavailable'), null) as Stack;
    expect((fallback.children.first as Text).data, 'The Movie');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('the poster holds while the logo loads, with no title flash, then crossfades to the logo', (tester) async {
    const posterUrl = 'https://images.example/held-poster.jpg', logoUrl = 'https://images.example/slow-logo.png';
    final images = await tester.runAsync(() async => [await createTestImage(width: 20, height: 30), await createTestImage(width: 40, height: 10)]);
    final posterImage = images![0], logoImage = images[1];
    addTearDown(() {
      imageCache.clear();
      posterImage.dispose();
      logoImage.dispose();
    });
    final slow = _Slow();
    imageCache.putIfAbsent(const CachedImage(posterUrl), () => OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: posterImage.clone()))));
    imageCache.putIfAbsent(const CachedImage(logoUrl), () => slow);
    Iterable<ui.Image> painted() => tester.widgetList<RawImage>(find.byType(RawImage)).map((r) => r.image!);
    bool showing(ui.Image image) => painted().any(image.isCloneOf);

    await pump(tester, view(BufferPhase.starting), settle: false, poster: posterUrl);
    await tester.pump();
    expect(showing(posterImage), isTrue);

    // The title's details arrive with a logo that hasn't loaded yet.
    await pump(tester, view(BufferPhase.starting), settle: false, poster: posterUrl, logo: logoUrl);
    expect(showing(posterImage), isTrue, reason: 'poster, not title text, under a loading logo');
    expect(find.text('The Movie'), findsNothing);

    slow.deliver(logoImage.clone());
    await tester.pump();
    await tester.pump(FlickTokens.artworkFadeDuration ~/ 2);
    expect(showing(posterImage) && showing(logoImage), isTrue, reason: 'crossfading, not a cut');

    await tester.pump(FlickTokens.artworkFadeDuration);
    expect(showing(logoImage), isTrue);
    expect(showing(posterImage), isFalse, reason: 'a transparent logo must not show the poster through it');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a bare title takes only its own lines; artwork gets its fixed height', (tester) async {
    await pump(tester, view(BufferPhase.starting));
    expect(tester.getSize(find.byType(ArtworkProgress)).height, FlickText.railHeading.fontSize! * FlickText.railHeading.height!);
    await pump(tester, view(BufferPhase.starting), settle: false, poster: 'https://images.example/cover.jpg');
    expect(tester.getSize(find.byType(ArtworkProgress)).height, 72);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('a title loads alone and centred: no card behind it, no status words', (tester) async {
    for (final phase in [BufferPhase.starting, BufferPhase.stalled]) {
      await pump(tester, view(phase));
      expect(cardSurface, findsNothing);
      expect(find.text('Starting playback'), findsNothing);
      expect(find.text('Buffering'), findsNothing);
      expect(find.byType(SlashMarker), findsNothing);
      expect(tester.getCenter(find.text('The Movie').first), const Offset(320, 180));
    }
  });

  testWidgets('Live keeps its status and sport scene with no card behind them', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
      data: const MediaQueryData(size: Size(640, 360), disableAnimations: true),
      child: Scaffold(body: BufferingPanel(view: view(BufferPhase.stalled), title: 'Game', liveSport: 1)))));
    await tester.pump(const Duration(seconds: 1));
    expect(cardSurface, findsNothing);
    expect(find.text('Buffering'), findsOneWidget);
    expect(find.byType(SlashMarker), findsOneWidget);
    expect(find.byType(LiveLoading), findsOneWidget);
  });

  test('the sweep band feathers out at both edges and leaves the artwork clear at each end', () {
    final middle = artworkSweep(0.5);
    expect(middle.colors.first.a, 0);
    expect(middle.colors[1].a, 1);
    expect(middle.colors.last.a, 0);
    expect((artworkSweep(0).end as Alignment).x, -1, reason: 'starts wholly off the left edge');
    expect((artworkSweep(1).begin as Alignment).x, closeTo(1, 1e-9), reason: 'ends wholly off the right edge');
    expect((artworkSweep(0.25).begin as Alignment).x, lessThan((middle.begin as Alignment).x));
  });

  testWidgets('held for a sheet: fades out, stops moving, leaves semantics, and comes back', (tester) async {
    final semantics = tester.ensureSemantics();
    double opacity() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    await pump(tester, view(BufferPhase.starting));
    expect(opacity(), 1);
    await pump(tester, view(BufferPhase.starting), held: true);
    expect(opacity(), 0);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no sweep behind the sheet');
    expect(find.bySemanticsLabel('Starting playback'), findsNothing);
    await pump(tester, view(BufferPhase.starting));
    expect(opacity(), 1);
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(find.bySemanticsLabel('Starting playback'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a narrow decoded cover reveals across its own width without stretching', (tester) async {
    await pump(tester, view(BufferPhase.starting, progress: 0.5), reduce: true,
      settle: false, poster: 'https://images.example/narrow-cover.jpg');
    final image = tester.widget<Image>(find.byType(Image));
    final artwork = image.frameBuilder!(tester.element(find.byType(Image)),
      const RawImage(width: 24, height: 72), 0, true);
    await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(
      width: 272, height: 72, child: Center(child: artwork)))));
    final finder = find.byWidgetPredicate((widget) => widget is ClipRect && widget.clipper != null);
    expect(tester.getSize(finder), const Size(24, 72));
    expect(tester.widget<ClipRect>(finder).clipper!.getClip(tester.getSize(finder)),
      const Rect.fromLTWH(0, 0, 12, 72));
  });

  testWidgets('offline retains the last measured fill', (tester) async {
    await pump(tester, view(BufferPhase.stalled, progress: 0.5));
    await pump(tester, bufferView(started: true, buffering: true,
      waited: const Duration(seconds: 2), percent: 90, lastProgress: 0.5,
      online: false));
    expect(revealFraction(tester), 0.5);
  });

  testWidgets('successful resume reveals fully before fading', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, view(BufferPhase.stalled, progress: 0.5));
    await pump(tester, view(BufferPhase.hidden), settle: false);
    expect(find.byType(ArtworkProgress), findsOneWidget);
    await tester.pump();
    await tester.pump(FlickTokens.artworkFadeDuration);
    expect(revealFraction(tester), 1);
    await tester.pump(FlickTokens.stateDuration);
    expect(find.byType(ArtworkProgress), findsNothing);
    semantics.dispose();
  });

  testWidgets('a new stall cancels completion and fade; removal cancels timers', (tester) async {
    for (final elapsed in [const Duration(milliseconds: 60), const Duration(milliseconds: 220)]) {
      await pump(tester, view(BufferPhase.stalled, progress: 0.5));
      await pump(tester, view(BufferPhase.hidden), settle: false);
      await tester.pump(elapsed);
      await pump(tester, view(BufferPhase.stalled, progress: 0.2));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ArtworkProgress), findsOneWidget);
      expect(revealFraction(tester), closeTo(0.2, 0.001));
    }
    await pump(tester, view(BufferPhase.hidden), settle: false);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion completes and removes the panel immediately', (tester) async {
    await pump(tester, view(BufferPhase.stalled, progress: 0.5), reduce: true);
    await pump(tester, view(BufferPhase.hidden), reduce: true, settle: false);
    expect(find.byType(ArtworkProgress), findsNothing);
  });

  testWidgets('a suppressed new stall cancels completion without flashing its panel', (tester) async {
    await pump(tester, view(BufferPhase.stalled, progress: 0.5));
    await pump(tester, view(BufferPhase.hidden), settle: false);
    await tester.pump(const Duration(milliseconds: 60));
    await pump(tester, view(BufferPhase.hidden), waiting: true, settle: false);
    expect(find.byType(ArtworkProgress), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
    await pump(tester, view(BufferPhase.stalled, progress: 0.2), waiting: true);
    expect(revealFraction(tester), closeTo(0.2, 0.001));
  });

  testWidgets('status and artwork taps pass through to the video controls', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque,
        onTap: () => taps++)),
      BufferingPanel(view: view(BufferPhase.offline), title: 'The Movie'),
    ]))));
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(tester.getCenter(find.byType(ArtworkProgress)));
    await tester.tapAt(tester.getCenter(find.text('Waiting for connection')));
    expect(taps, 2);
  });

  testWidgets('a screen reader hears each phase; only offline also says it on screen', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, view(BufferPhase.starting));
    await tester.pump(FlickTokens.artworkFadeDuration); // fully faded in
    expect(find.bySemanticsLabel('Starting playback'), findsOneWidget);
    await pump(tester, view(BufferPhase.stalled));
    expect(find.bySemanticsLabel('Buffering'), findsOneWidget);
    await pump(tester, view(BufferPhase.offline));
    expect(find.bySemanticsLabel('Waiting for connection. Playback will resume automatically.'), findsOneWidget);
    expect(find.text('Waiting for connection'), findsOneWidget);
    expect(find.text('Playback will resume automatically.'), findsOneWidget);
    expect(tester.getCenter(find.text('Waiting for connection')).dx, 320);
    semantics.dispose();
  });

  testWidgets('unknown progress keeps moving, and stops for reduced motion, offline and real progress', (tester) async {
    await pump(tester, view(BufferPhase.starting));
    expect(revealClip, findsNothing, reason: 'a hard clip would slice letters');
    final before = tester.widget<ShaderMask>(sweepMask).shaderCallback;
    await tester.pump(FlickTokens.liveLoadingDuration * 0.25);
    expect(tester.widget<ShaderMask>(sweepMask).shaderCallback, isNot(same(before)));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await pump(tester, view(BufferPhase.stalled, progress: 0.5));
    expect(sweepMask, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await pump(tester, view(BufferPhase.offline));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, view(BufferPhase.starting), reduce: true);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(revealFraction(tester), 1, reason: 'with no sweep the artwork shows whole');
  });

  testWidgets('with no artwork the title stays readable at every moment', (tester) async {
    await pump(tester, view(BufferPhase.starting));
    final base = tester.widget<Text>(find.text('The Movie').first);
    expect(base.style!.color, FlickTokens.textSecondary);
    expect(find.descendant(of: find.byType(ArtworkProgress), matching: find.byType(Opacity)), findsNothing);
  });

  testWidgets('a panel taking over from an identical one does not fade in again', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(body: BufferingPanel(
      view: view(BufferPhase.starting), title: 'The Movie', initiallyShown: true))));
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the panel only shows status: no source action, no peer counts', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final phase in [BufferPhase.starting, BufferPhase.stalled, BufferPhase.offline]) {
      await pump(tester, view(phase));
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.text('Try another source'), findsNothing);
      expect(find.bySemanticsLabel('Try another source'), findsNothing);
      expect(find.textContaining('peer', findRichText: true), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets('hidden panel leaves the tree after its fade', (tester) async {
    await pump(tester, view(BufferPhase.stalled));
    await pump(tester, view(BufferPhase.hidden));
    expect(find.byType(ArtworkProgress), findsNothing);
  });

  testWidgets('fits 640x360 at 1.3x text, also with reduced motion', (tester) async {
    for (final reduce in [false, true]) {
      await pump(tester, view(BufferPhase.offline), textScale: 1.3, reduce: reduce);
      expect(tester.takeException(), isNull);
      // Its own box, not BufferingPanel (which fills the screen to place it).
      final box = tester.getRect(find.byType(StatusCard));
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.bottom, lessThanOrEqualTo(360));
      expect(box.width, 320);
    }
  });
}
