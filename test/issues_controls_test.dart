import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flick/kit/choice.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/hover_icon.dart';
import 'package:flick/theme.dart';
import 'package:flick/screens/picture_fit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('icon hover grows without a ring or layout shift and respects reduced motion', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    Future<void> pump({bool reduce = false}) => tester.pumpWidget(MaterialApp(home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce), child: Center(child: FocusFrame.button(
        iconOnly: true, focusNode: node, onActivate: () {},
        child: const SizedBox.square(dimension: 48, child: Icon(Icons.tune)))))));
    await pump();
    final bounds = tester.getRect(find.byType(FocusFrame));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: bounds.center);
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale).first).scale, greaterThan(1));
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusRing), findsNothing);
    expect(tester.getRect(find.byType(FocusFrame)), bounds);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    node.requestFocus(); await tester.pump(); await tester.pump();
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusTint), findsOneWidget);
    await pump(reduce: true); await tester.pump();
    // The frame's own growth, then the press feedback inside it.
    expect(tester.widgetList<AnimatedScale>(find.byType(AnimatedScale)).map((w) => w.scale), everyElement(1));
    await mouse.removePointer();
  });

  testWidgets('disabled Material icon does not grow on hover', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const Center(child: HoverIcon(
      child: IconButton(onPressed: null, tooltip: 'Disabled', icon: Icon(Icons.tune))))));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(IconButton)));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    await mouse.removePointer();
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('slash keeps its angle in a stretched row at text scale $scale', (tester) async {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: const Center(child: SizedBox(width: 160, height: 100, child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [SlashMarker(), Expanded(child: Text('Long label'))]))))));
      final painter = find.descendant(of: find.byType(SlashMarker), matching: find.byType(CustomPaint));
      final size = tester.getSize(painter);
      expect(size.height, FlickTv.slashHeight * scale);
      expect(size.width / size.height, closeTo(FlickTv.slashWidth / FlickTv.slashHeight + math.tan(FlickTv.slashLean * math.pi / 180), .001));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('changing a choice keeps the label position stable at larger text', (tester) async {
    Future<void> pump(bool selected) => tester.pumpWidget(MaterialApp(home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.3)), child: Center(child: SizedBox(width: 140,
        child: FlickChoice(label: const Text('Long subtitle language'), selected: selected, onSelected: (_) {}))))));
    await pump(false);
    final before = tester.getRect(find.text('Long subtitle language'));
    await pump(true);
    expect(tester.getRect(find.text('Long subtitle language')), before);
    final marker = tester.getRect(find.byType(SlashMarker));
    expect(marker.right, lessThan(before.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('picture selection marks the text below its preview at larger text', (tester) async {
    final picture = ValueNotifier(BoxFit.contain);
    addTearDown(picture.dispose);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.3)), child: Scaffold(body: Center(
        child: SizedBox(width: 360, child: PictureFitRow(picture: picture, onChanged: (fit) => picture.value = fit)))))));
    for (final label in ['Fit', 'Fill', 'Stretch']) {
      if (label != 'Fit') { await tester.tap(find.text(label)); await tester.pumpAndSettle(); }
      final selected = find.byWidgetPredicate((w) => w is FlickChoice && w.selected);
      final marker = find.descendant(of: selected, matching: find.byType(SlashMarker));
      expect(tester.getCenter(marker).dy, closeTo(tester.getCenter(find.text(label)).dy, 1));
      expect(tester.getRect(marker).right, lessThan(tester.getRect(find.text(label)).left));
      expect(tester.takeException(), isNull);
    }
  });
}
