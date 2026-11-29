// The Reel Ledger button kit (design/stock-spec.md §1).
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    device.tv = false;
    debugDefaultTargetPlatformOverride = null;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  Future<void> pump(WidgetTester tester, Widget button, {bool reduceMotion = false, double textScale = 1}) =>
      tester.pumpWidget(MaterialApp(
        theme: flickTheme(tv: device.tv),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion, textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: Center(child: button)),
        ),
      ));

  double scaleOf(WidgetTester tester) => tester
      .widget<AnimatedScale>(find.descendant(of: find.byType(Pressable), matching: find.byType(AnimatedScale)).first)
      .scale;

  testWidgets('a pointer press scales to 0.97 and releases back; no ripple', (tester) async {
    var taps = 0;
    await pump(tester, FlickButton('Retry', kind: FlickButtonKind.primary, onPressed: () => taps++));
    expect(find.byType(InkWell), findsNothing);
    expect(find.byType(InkResponse), findsNothing);

    final gesture = await tester.startGesture(tester.getCenter(find.byType(FlickButton)));
    await tester.pump();
    expect(scaleOf(tester), FlickTokens.pressScale);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
    expect(taps, 1);
  });

  testWidgets('keyboard activation fires without any press animation', (tester) async {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    var taps = 0;
    final node = FocusNode();
    addTearDown(node.dispose);
    await pump(tester, FlickButton('Retry', focusNode: node, onPressed: () => taps++));
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);
    expect(scaleOf(tester), 1);
  });

  testWidgets('busy holds the idle size, even when built busy, and ignores every activation path', (tester) async {
    var taps = 0;
    await pump(tester, FlickButton('Choose another server', onPressed: () => taps++));
    final idle = tester.getSize(find.byType(FlickButton));

    await pump(tester, FlickButton('Choose another server', busy: true, busyLabel: 'Retrying', onPressed: () => taps++));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSize(find.byType(FlickButton)), idle);
    expect(find.byType(SprocketMark), findsOneWidget);

    await tester.tap(find.byType(FlickButton), warnIfMissed: false);
    final semantics = tester.getSemantics(find.byType(FlickButton));
    expect(semantics.getSemanticsData().label, 'Retrying');
    tester.binding.rootPipelineOwner.semanticsOwner!.performAction(semantics.id, SemanticsAction.tap);
    await tester.pump();
    expect(taps, 0);
  });

  testWidgets('busy keeps the fill and enabled semantics when the caller drops onPressed', (tester) async {
    await pump(tester, const FlickButton('Retry', kind: FlickButtonKind.primary, busy: true, onPressed: null));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSemantics(find.byType(FlickButton)), isSemantics(
        label: 'Retry, busy', isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true));
    final faded = tester.widget<Opacity>(find.descendant(of: find.byType(FlickButton), matching: find.byType(Opacity)).first);
    expect(faded.opacity, 1);
  });

  testWidgets('disabled is 38% and announced disabled', (tester) async {
    await pump(tester, const FlickButton('Retry', onPressed: null));
    final faded = tester.widget<Opacity>(find.descendant(of: find.byType(FlickButton), matching: find.byType(Opacity)).first);
    expect(faded.opacity, 0.38);
    expect(tester.getSemantics(find.byType(FlickButton)),
        isSemantics(label: 'Retry', isButton: true, hasEnabledState: true, isEnabled: false));
  });

  testWidgets('reduced motion never scales on press', (tester) async {
    await pump(tester, FlickButton('Retry', onPressed: () {}), reduceMotion: true);
    final gesture = await tester.startGesture(tester.getCenter(find.byType(FlickButton)));
    await tester.pump();
    expect(scaleOf(tester), 1);
    await gesture.up();
  });

  testWidgets('targets: 48 on phone, notice actions at least 88 wide, 64 on TV', (tester) async {
    await pump(tester, FlickButton('OK', onPressed: () {}));
    expect(tester.getSize(find.byType(FlickButton)).height, greaterThanOrEqualTo(48));
    await pump(tester, FlickButton('OK', notice: true, onPressed: () {}));
    expect(tester.getSize(find.byType(FlickButton)).width, greaterThanOrEqualTo(88));
    device.tv = true;
    await pump(tester, FlickButton('OK', notice: true, onPressed: () {}));
    expect(tester.getSize(find.byType(FlickButton)).height, greaterThanOrEqualTo(64));
    expect(tester.getSize(find.byType(FlickButton)).width, greaterThanOrEqualTo(120));
  });

  testWidgets('icon buttons default to quiet and keep a 48 target around the 32 desktop visual', (tester) async {
    expect(FlickButton.icon(Icons.close, label: 'Close', onPressed: () {}).kind, FlickButtonKind.quiet);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await pump(tester, FlickButton.icon(Icons.close, label: 'Close', onPressed: () {}));
    expect(tester.getSize(find.byType(FlickButton)), const Size(48, 48));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('focus is visible on every kind; TV lifts, Windows never does; play uses the light-surface tint',
      (tester) async {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    final tint = find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusTint);
    for (final tv in [true, false]) {
      device.tv = tv;
      debugDefaultTargetPlatformOverride = tv ? null : TargetPlatform.windows;
      for (final kind in FlickButtonKind.values) {
        final node = FocusNode();
        await pump(tester, kind == FlickButtonKind.play
            ? FlickButton.icon(Icons.play_arrow, label: 'Play', kind: kind, focusNode: node, onPressed: () {})
            : FlickButton('Retry', kind: kind, focusNode: node, onPressed: () {}));
        node.requestFocus();
        await tester.pumpAndSettle();
        expect(tint, findsOneWidget, reason: '$kind tv=$tv');
        final painter = tester.widget<CustomPaint>(tint).foregroundPainter! as FocusTint;
        expect(painter.tint, kind == FlickButtonKind.play ? FlickTokens.focusFillOnLight : FlickTokens.focusFill);
        final frame = tester.widget<FocusFrame>(find.byType(FocusFrame));
        expect(frame.lift, tv, reason: '$kind tv=$tv');
        expect(frame.plate, kind != FlickButtonKind.quiet && kind != FlickButtonKind.dangerQuiet, reason: 'filled kinds get the surface2 plate');
        expect(frame.outline, isFalse);
        node.dispose();
      }
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('SprocketMark is still under reduced motion and has no semantics', (tester) async {
    await pump(tester, const SprocketMark(color: FlickTokens.textPrimary), reduceMotion: true);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel(RegExp('.')), findsNothing);
  });

  testWidgets('screen readers see keyboard focus: the button is focusable and reports focused', (tester) async {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    final node = FocusNode();
    addTearDown(node.dispose);
    await pump(tester, FlickButton('Retry', focusNode: node, onPressed: () {}));
    expect(tester.getSemantics(find.byType(FlickButton)), isSemantics(label: 'Retry', isFocusable: true, isFocused: false));
    node.requestFocus();
    await tester.pump();
    expect(tester.getSemantics(find.byType(FlickButton)), isSemantics(label: 'Retry', isFocusable: true, isFocused: true));
  });

  testWidgets('a disabled button has no tap action at all', (tester) async {
    await pump(tester, const FlickButton('Retry', onPressed: null));
    expect(tester.getSemantics(find.byType(FlickButton)), isSemantics(label: 'Retry', hasTapAction: false));
  });

  testWidgets('dangerQuiet: danger-coloured icon on no filled background', (tester) async {
    await pump(tester, FlickButton.icon(Icons.remove_circle_outline, label: 'Remove', kind: FlickButtonKind.dangerQuiet, onPressed: () {}));
    expect(tester.widget<Icon>(find.byIcon(Icons.remove_circle_outline)).color, FlickTokens.danger);
    final fills = tester.widgetList<Container>(find.descendant(of: find.byType(FlickButton), matching: find.byType(Container)))
        .map((c) => c.decoration).whereType<BoxDecoration>().map((d) => d.color);
    expect(fills, isNot(contains(FlickTokens.danger)));
    expect(fills.where((c) => c != null && c.a > 0), isEmpty);
  });
}
