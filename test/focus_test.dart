import 'package:flick/kit/focus.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void highlight(FocusHighlightStrategy strategy) {
    FocusManager.instance.highlightStrategy = strategy;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
  }

  Future<void> pump(WidgetTester tester, Widget frame, {Map<ShortcutActivator, Intent>? shortcuts, bool reduceMotion = false}) =>
      tester.pumpWidget(MaterialApp(
        theme: flickTheme(tv: true),
        shortcuts: shortcuts,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Center(child: SizedBox(width: 140, height: 210, child: frame)),
        ),
      ));

  final ring = find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusRing);

  testWidgets('the ring shows while focused in traditional highlight mode, not in touch mode', (tester) async {
    highlight(FocusHighlightStrategy.alwaysTraditional);
    final node = FocusNode();
    addTearDown(node.dispose);
    await pump(tester, FocusFrame(outline: true, focusNode: node, child: const SizedBox.expand()));
    expect(ring, findsNothing, reason: 'not focused yet');

    node.requestFocus();
    await tester.pump();
    expect(ring, findsOneWidget);

    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
    await tester.pump();
    expect(node.hasFocus, isTrue);
    expect(ring, findsNothing);
  });

  testWidgets('a frame handed another node shows that node\'s state, not the old ring', (tester) async {
    highlight(FocusHighlightStrategy.alwaysTraditional);
    final a = FocusNode(debugLabel: 'a'), b = FocusNode(debugLabel: 'b'), c = FocusNode(debugLabel: 'c');
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    addTearDown(c.dispose);
    // The same element is reused for each pump: only the node changes.
    Future<void> frame(FocusNode node, {bool other = false}) => pump(
        tester,
        Column(children: [
          Expanded(child: FocusFrame(outline: true, focusNode: node, child: const SizedBox.expand())),
          if (other) Focus(focusNode: c, child: const SizedBox(height: 10)),
        ]));

    await frame(a);
    a.requestFocus();
    await tester.pump();
    expect(ring, findsOneWidget);

    await frame(b);
    await tester.pump();
    expect(b.hasFocus, isFalse);
    expect(ring, findsNothing, reason: 'b is not focused');
    await tester.pump(const Duration(seconds: 2));
    expect(ring, findsNothing, reason: 'still no stale ring');

    b.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(ring, findsOneWidget, reason: 'b focused');
    b.unfocus();
    await tester.pump();
    await tester.pump();
    expect(ring, findsNothing, reason: 'b unfocused');

    // Handed a node that already has focus: the ring shows at once.
    await frame(b, other: true);
    c.requestFocus();
    await tester.pump();
    expect(ring, findsNothing);
    await frame(c);
    await tester.pump();
    expect(c.hasFocus, isTrue);
    expect(ring, findsOneWidget, reason: 'c is focused');
  });

  testWidgets('a mouse over a frame shows the ring and a click cursor without taking focus', (tester) async {
    // Desktop starts in traditional mode, and a mouse keeps it there.
    highlight(FocusHighlightStrategy.alwaysTraditional);
    final node = FocusNode();
    addTearDown(node.dispose);
    await pump(tester, FocusFrame(outline: true, focusNode: node, onActivate: () {}, child: const SizedBox.expand()));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await tester.pump();
    expect(ring, findsNothing);

    await mouse.moveTo(tester.getCenter(find.byType(FocusFrame)));
    await tester.pump();
    expect(ring, findsOneWidget);
    expect(node.hasFocus, isFalse, reason: 'hovering never moves focus, so rows do not scroll under the mouse');
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.click);

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(ring, findsNothing);
  });

  testWidgets('a left click focuses a frame; a touch or another mouse button does not', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pump(tester, FocusFrame(outline: true, focusNode: node, onActivate: () {}, child: const SizedBox.expand()));
    final at = tester.getCenter(find.byType(FocusFrame));
    await tester.tapAt(at);
    await tester.pump();
    expect(node.hasFocus, isFalse, reason: 'touch');
    await tester.tapAt(at, kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await tester.pump();
    expect(node.hasFocus, isFalse, reason: 'right click');
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(node.hasFocus, isTrue);
  });

  test('Escape is Back under tvShortcuts on Windows only', () {
    Intent? escape() => tvShortcuts.entries
        .where((e) => e.key.triggers?.contains(LogicalKeyboardKey.escape) ?? false)
        .map((e) => e.value)
        .singleOrNull;
    expect(escape(), isA<DismissIntent>(), reason: 'Android TV keeps the default; its Back arrives as popRoute');
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      expect(escape(), isA<BackIntent>());
      expect(tvShortcuts[tvShortcuts.keys.firstWhere((a) => a.triggers?.contains(LogicalKeyboardKey.f11) ?? false)],
          isA<FullscreenIntent>());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Select and Enter activate once per press', (tester) async {
    var activations = 0;
    await pump(tester, FocusFrame(outline: true, autofocus: true, onActivate: () => activations++, child: const SizedBox.expand()),
        shortcuts: tvShortcuts);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(activations, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(activations, 2);
  });

  testWidgets('a held Select activates once under tvShortcuts', (tester) async {
    var activations = 0;
    await pump(tester, FocusFrame(outline: true, autofocus: true, onActivate: () => activations++, child: const SizedBox.expand()),
        shortcuts: tvShortcuts);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(activations, 1);
  });

  testWidgets('a focused lift frame scales by 1.03, and not at all with reduced motion', (tester) async {
    highlight(FocusHighlightStrategy.alwaysTraditional);
    double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

    await pump(tester, const FocusFrame(outline: true, autofocus: true, lift: true, child: SizedBox.expand()));
    await tester.pump();
    expect(scale(), FlickTv.lift);

    await pump(tester, const FocusFrame(outline: true, autofocus: true, lift: true, child: SizedBox.expand()), reduceMotion: true);
    await tester.pump();
    expect(scale(), 1);
    expect(ring, findsOneWidget, reason: 'reduced motion keeps the ring');
  });

  testWidgets('FocusFrame.button has exactly one focusable node', (tester) async {
    // Focus nodes inside the frame (the Navigator owns one too).
    int focusable() => FocusManager.instance.rootScope.descendants
        .where((n) => n.canRequestFocus && n.context?.findAncestorWidgetOfExactType<FocusFrame>() != null)
        .length;

    var taps = 0;
    await pump(tester, FocusFrame.button(onActivate: () => taps++, child: const SizedBox.expand()));
    expect(focusable(), 1);
    await tester.tap(find.byType(FocusFrame));
    expect(taps, 1, reason: 'touch still works through the frame');

    // The count sees a stray focus owner: an InkWell that may take focus adds a second node.
    await pump(tester, FocusFrame(outline: true, child: Material(child: InkWell(onTap: () {}, child: const SizedBox.expand()))));
    expect(focusable(), 2);
  });

  testWidgets('a row with no action is passed over, and only the focused button inside it shows', (tester) async {
    highlight(FocusHighlightStrategy.alwaysTraditional);
    final inner = FocusNode(), row = FocusNode();
    addTearDown(inner.dispose);
    addTearDown(row.dispose);
    Future<void> show(VoidCallback? onRow) => pump(tester, FocusFrame.button(outline: true, focusableWhenDisabled: false,
      focusNode: row, onActivate: onRow, child: Center(child: FocusFrame.button(focusNode: inner, onActivate: () {},
        child: const SizedBox.square(dimension: 48)))));
    int painted<T>() => tester.widgetList<CustomPaint>(find.byType(CustomPaint)).where((w) => w.foregroundPainter is T).length;

    await show(null);
    row.requestFocus(); await tester.pump();
    expect(row.hasPrimaryFocus, isFalse);
    inner.requestFocus(); await tester.pump();
    expect(inner.hasPrimaryFocus, isTrue, reason: 'its buttons stay reachable');

    await show(() {});
    expect((painted<FocusTint>(), painted<FocusRing>()), (1, 0), reason: 'the row stays quiet around its button');
    row.requestFocus(); await tester.pump(); await tester.pump();
    expect((painted<FocusTint>(), painted<FocusRing>()), (0, 1));
  });

  testWidgets('the ring paints ringWidth + ringGap outside the child on every side', (tester) async {
    highlight(FocusHighlightStrategy.alwaysTraditional);
    await pump(tester, const FocusFrame(outline: true, autofocus: true, child: SizedBox.expand()));
    await tester.pump();

    const r = FlickTokens.artworkRadius, gap = FlickTv.ringGap, w = FlickTv.ringWidth;
    const child = Rect.fromLTWH(0, 0, 140, 210);
    expect(
      ring,
      paints
        ..drrect(
          outer: RRect.fromRectAndRadius(child.inflate(gap + w), const Radius.circular(r + gap + w)),
          inner: RRect.fromRectAndRadius(child.inflate(gap), const Radius.circular(r + gap)),
          color: FlickTokens.textPrimary,
        ),
    );
  });

  test('Material focus uses a quiet tint on phone and TV', () {
    const focused = {WidgetState.focused};
    for (final tv in [false, true]) {
      final theme = flickTheme(tv: tv);
      final tint = FlickTokens.textPrimary.withValues(alpha: 0.08);
      expect(theme.focusColor, tint);
      for (final style in [theme.filledButtonTheme.style!, theme.outlinedButtonTheme.style!,
        theme.textButtonTheme.style!, theme.iconButtonTheme.style!]) {
        expect(style.overlayColor!.resolve(focused), tint);
      }
      expect(theme.inputDecorationTheme.focusedBorder!.borderSide, BorderSide.none);
      expect((theme.inputDecorationTheme.fillColor! as WidgetStateColor).resolve(focused),
        Color.alphaBlend(tint, FlickTokens.surface2));
      expect(theme.inputDecorationTheme.focusedErrorBorder!.borderSide.color, FlickTokens.danger);
    }
  });

  testWidgets('default controls tint on keyboard focus and hover without an outline', (tester) async {
    highlight(FocusHighlightStrategy.alwaysTraditional);
    final node = FocusNode();
    addTearDown(node.dispose);
    var activations = 0;
    await pump(tester, FocusFrame.button(focusNode: node, onActivate: () => activations++,
      child: const SizedBox.expand()), shortcuts: tvShortcuts);
    final tint = find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusTint);
    node.requestFocus();
    await tester.pump();
    expect(ring, findsNothing);
    expect(tint, findsOneWidget);
    expect(tint, paints..rrect(color: FlickTokens.textPrimary.withValues(alpha: 0.08)));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(activations, 1);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
    await tester.pump();
    expect(tint, findsNothing);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(FocusFrame)));
    await tester.pump();
    expect(ring, findsNothing);
    expect(tint, findsOneWidget);
    await mouse.removePointer();
  });

  testWidgets('Windows matches Android TV: page transition, no scrollbars, TV proportions', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final transitions = flickTheme(tv: true).pageTransitionsTheme.builders;
      expect(transitions[TargetPlatform.windows].runtimeType, transitions[TargetPlatform.android].runtimeType);
      expect(tvScale(const Size(960, 540)), 1);
      expect(tvScale(const Size(1920, 1080)), 2);
      expect(tvScale(const Size(1280, 650)), closeTo(650 / 540, 1e-9));
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Size? seen;
      var taps = 0;
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), scrollBehavior: const DesktopScroll(),
        builder: (_, child) => TvScale(child: child!),
        home: Builder(builder: (context) {
          seen = MediaQuery.sizeOf(context);
          return Scaffold(body: Stack(children: [
            ListView(children: [for (var i = 0; i < 50; i++) const SizedBox(height: 40)]),
            Positioned(left: 100, top: 100, width: 100, height: 50, child: GestureDetector(onTap: () => taps++)),
          ]));
        })));
      expect(seen, const Size(960, 540));
      expect(find.byType(Scrollbar), findsNothing);
      expect(find.byType(StretchingOverscrollIndicator), findsOneWidget);
      await tester.tapAt(const Offset(300, 250)); // (150, 125) at TV scale
      expect(taps, 1);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
