import 'dart:async';
import 'dart:ui' show SemanticsAction;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/speed.dart';
import 'package:flick/theme.dart';

void main() {
  Finder reel() => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Playback speed');
  String current(WidgetTester tester) => tester.widget<Semantics>(reel()).properties.value!;
  Future<void> open(WidgetTester tester, Future<void> Function(double) changed,
      {double scale = 1, bool fullscreen = false}) async {
    Widget button() => Align(alignment: Alignment.bottomRight, child: Builder(builder: (context) =>
      TextButton(autofocus: true, onPressed: () => showSpeedPopover(context, rate: 1, onChanged: changed), child: const Text('Speed'))));
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), shortcuts: tvShortcuts,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: fullscreen ? Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(fullscreenDialog: true,
          builder: (_) => Scaffold(body: button()))), child: const Text('Fullscreen'))) : button())));
    if (fullscreen) { await tester.tap(find.text('Fullscreen')); await tester.pumpAndSettle(); }
    await tester.tap(find.text('Speed')); await tester.pumpAndSettle();
  }
  testWidgets('five values and neighboring click replace the stock slider', (tester) async {
    final applied = <double>[];
    await open(tester, (rate) async { applied.add(rate); });
    expect(find.byType(Slider), findsNothing);
    for (final value in [.5, .75, 1.0, 1.25, 1.5]) { expect(find.text(speedLabel(value)), findsOneWidget); }
    await tester.tap(find.text('1.25×')); await tester.pumpAndSettle();
    expect(applied.last, 1.25); expect(current(tester), '1.25×');
  });
  testWidgets('remote traverses full quarter-step range without wrapping', (tester) async {
    await open(tester, (_) async {});
    for (var i = 0; i < 5; i++) { await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft); }
    await tester.pumpAndSettle(); expect(current(tester), '0.25×');
    for (var i = 0; i < 18; i++) { await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); }
    await tester.pumpAndSettle(); expect(current(tester), '4×'); expect(find.text('4.25×'), findsNothing);
  });
  testWidgets('rapid requests serialize, show pending speed and retain latest', (tester) async {
    final pending = Completer<void>(); final applied = <double>[];
    await open(tester, (rate) async { applied.add(rate); if (applied.length == 1) await pending.future; });
    for (var i = 0; i < 4; i++) { await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); }
    await tester.pump(); expect(applied, [1.25]); expect(current(tester), '2×, applying; currently 1×');
    expect(find.text('Applying 2× · playing 1×'), findsOneWidget);
    pending.complete(); await tester.pumpAndSettle(); expect(applied, [1.25, 2]); expect(current(tester), '2×');
  });
  testWidgets('an older failure does not discard a newer speed request', (tester) async {
    final pending = Completer<void>(); final applied = <double>[];
    await open(tester, (rate) async { applied.add(rate); if (applied.length == 1) await pending.future; });
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    pending.completeError(StateError('older request'));
    await tester.pumpAndSettle();
    expect(applied, [1.25, 1.5]); expect(current(tester), '1.5×');
    expect(find.text('Could not change playback speed. Try again.'), findsNothing);
  });
  testWidgets('dismissing during an engine request does not rebuild disposed state', (tester) async {
    final pending = Completer<void>();
    await open(tester, (_) => pending.future);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); await tester.pump();
    await tester.tapAt(const Offset(10, 10)); await tester.pumpAndSettle();
    pending.complete(); await tester.pumpAndSettle();
    expect(find.byType(SpeedPanel), findsNothing); expect(tester.takeException(), isNull);
  });
  testWidgets('failure restores confirmed speed and permits retry', (tester) async {
    var fail = true;
    await open(tester, (_) async { if (fail) throw StateError('engine'); });
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); await tester.pumpAndSettle();
    expect(current(tester), '1×'); expect(find.text('Could not change playback speed. Try again.'), findsOneWidget);
    fail = false; await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); await tester.pumpAndSettle();
    expect(current(tester), '1.25×');
  });
  testWidgets('drag left increases speed and hovered wheel advances a quarter', (tester) async {
    await open(tester, (_) async {});
    await tester.drag(find.byType(PageView), const Offset(-65, 0)); await tester.pumpAndSettle();
    final before = double.parse(current(tester).replaceAll('×', '')); expect(before, greaterThan(1));
    await tester.sendEventToBinding(PointerScrollEvent(position: tester.getCenter(reel()), scrollDelta: const Offset(0, 30)));
    await tester.pumpAndSettle(); expect(double.parse(current(tester).replaceAll('×', '')), before + .25);
  });
  testWidgets('screen reader can increase and decrease without dragging', (tester) async {
    final handle = tester.ensureSemantics(); await open(tester, (_) async {});
    for (final action in [SemanticsAction.increase, SemanticsAction.decrease]) {
      final node = tester.getSemantics(reel()); node.owner!.performAction(node.id, action); await tester.pumpAndSettle();
    }
    expect(current(tester), '1×'); handle.dispose();
  });
  testWidgets('Up reaches Close and Escape restores trigger focus', (tester) async {
    await open(tester, (_) async {}); await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.select); await tester.pumpAndSettle();
    expect(find.byType(SpeedPanel), findsNothing); expect(Focus.of(tester.element(find.text('Speed'))).hasFocus, isTrue);
    await tester.tap(find.text('Speed')); await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle(); expect(find.byType(SpeedPanel), findsNothing);
  });
  testWidgets('outside tap and system Back dismiss without applying', (tester) async {
    final applied = <double>[]; await open(tester, (rate) async { applied.add(rate); });
    await tester.tapAt(const Offset(10, 10)); await tester.pumpAndSettle(); expect(find.byType(SpeedPanel), findsNothing);
    await tester.tap(find.text('Speed')); await tester.pumpAndSettle(); await tester.binding.handlePopRoute();
    await tester.pumpAndSettle(); expect(find.byType(SpeedPanel), findsNothing); expect(applied, isEmpty);
  });
  for (final size in [const Size(360, 640), const Size(640, 360), const Size(960, 540)]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('reel fits $size at $scale in fullscreen', (tester) async {
        tester.view.physicalSize = size; tester.view.devicePixelRatio = 1; addTearDown(tester.view.reset);
        await open(tester, (_) async {}, scale: scale, fullscreen: true);
        final panel = tester.getRect(find.byType(SpeedPanel)); final anchor = tester.getRect(find.widgetWithText(TextButton, 'Speed'));
        expect(panel.width, lessThanOrEqualTo(360)); expect(panel.height, lessThan(200));
        expect(panel.bottom, lessThanOrEqualTo(anchor.top)); expect(panel.left, greaterThanOrEqualTo(12));
        expect(panel.right, lessThanOrEqualTo(size.width - 12)); expect(tester.takeException(), isNull);
        expect(ModalRoute.of(tester.element(find.byType(SpeedPanel)))!.barrierColor, isNull);
        await tester.tap(find.byIcon(Icons.close)); await tester.pumpAndSettle();
        expect(find.text('Speed'), findsOneWidget); expect(find.text('Fullscreen'), findsNothing);
      });
    }
  }
}
