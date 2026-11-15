import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flick/kit/focus.dart';
import 'package:flick/screens/speed.dart';
import 'package:flick/theme.dart';

void main() {
  Future<void> open(WidgetTester tester, Future<void> Function(double) changed,
      {double scale = 1, bool fullscreen = false}) async {
    Widget button() => Align(alignment: Alignment.bottomRight, child: Builder(builder: (context) =>
      TextButton(autofocus: true, onPressed: () => showSpeedPopover(context, rate: 1, onChanged: changed),
        child: const Text('Speed'))));
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), shortcuts: tvShortcuts,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: fullscreen ? Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(fullscreenDialog: true,
          builder: (_) => Scaffold(body: button()))), child: const Text('Fullscreen'))) : button())));
    if (fullscreen) {
      await tester.tap(find.text('Fullscreen'));
      await tester.pumpAndSettle();
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speed'));
    await tester.pumpAndSettle();
  }

  Slider slider(WidgetTester tester) => tester.widget<Slider>(find.byType(Slider));

  testWidgets('slider applies the full quarter-step range immediately', (tester) async {
    final applied = <double>[];
    await open(tester, (rate) async { applied.add(rate); });
    expect(slider(tester).min, 0.25);
    expect(slider(tester).max, 4);
    expect(slider(tester).divisions, 15);
    for (final rate in [0.25, 1.0, 4.0]) {
      slider(tester).onChanged!(rate);
      await tester.pumpAndSettle();
      expect(slider(tester).value, rate);
      expect(find.text(speedLabel(rate)), findsOneWidget);
    }
    expect(applied, [0.25, 1.0, 4.0]);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(applied.last, 4);
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNotNull);
  });

  testWidgets('remote adjusts exactly one quarter and Escape restores Speed focus', (tester) async {
    final applied = <double>[];
    await open(tester, (rate) async { applied.add(rate); });
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(applied, [1.25]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(applied, [1.25, 1]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SpeedPanel), findsNothing);
    final buttonContext = tester.element(find.text('Speed'));
    expect(Focus.of(buttonContext).hasFocus, isTrue);
  });

  testWidgets('rapid adjustments serialize and keep the latest request', (tester) async {
    final pending = Completer<void>();
    final applied = <double>[];
    await open(tester, (rate) async {
      applied.add(rate);
      if (applied.length == 1) await pending.future;
    });
    slider(tester).onChanged!(1.25);
    slider(tester).onChanged!(1.5);
    slider(tester).onChanged!(2);
    await tester.pump();
    expect(applied, [1.25]);
    expect(slider(tester).value, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(applied, [1.25, 2]);
    expect(slider(tester).value, 2);
  });

  testWidgets('failure retains the last successful speed and allows another adjustment', (tester) async {
    var fail = true;
    await open(tester, (_) async { if (fail) throw StateError('engine failure'); });
    slider(tester).onChanged!(2);
    await tester.pumpAndSettle();
    expect(slider(tester).value, 1);
    expect(find.text('Could not change playback speed. Try again.'), findsOneWidget);
    fail = false;
    slider(tester).onChanged!(1.5);
    await tester.pumpAndSettle();
    expect(slider(tester).value, 1.5);
    expect(find.text('Could not change playback speed. Try again.'), findsNothing);
  });

  testWidgets('remote burst keeps every quarter step and Up reaches the close X', (tester) async {
    final pending = Completer<void>();
    final applied = <double>[];
    await open(tester, (rate) async {
      applied.add(rate);
      if (applied.length == 1) await pending.future;
    });
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    expect(applied, [1.25]);
    pending.complete();
    await tester.pumpAndSettle();
    expect(applied, [1.25, 2]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(SpeedPanel), findsNothing);
  });

  testWidgets('screen reader increase and decrease apply quarter steps', (tester) async {
    final semantics = tester.ensureSemantics();
    final applied = <double>[];
    await open(tester, (rate) async { applied.add(rate); });
    for (final action in [SemanticsAction.increase, SemanticsAction.decrease]) {
      final node = tester.getSemantics(find.byType(Slider));
      node.owner!.performAction(node.id, action);
      await tester.pumpAndSettle();
    }
    expect(applied, [1.25, 1]);
    semantics.dispose();
  });

  testWidgets('outside tap and system Back dismiss without changing speed', (tester) async {
    final applied = <double>[];
    await open(tester, (rate) async { applied.add(rate); });
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(SpeedPanel), findsNothing);
    await tester.tap(find.text('Speed'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SpeedPanel), findsNothing);
    expect(applied, isEmpty);
  });

  for (final size in [const Size(360, 640), const Size(640, 360), const Size(960, 540)]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('popover fits $size at $scale within fullscreen', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await open(tester, (_) async {}, scale: scale, fullscreen: true);
        final panel = tester.getRect(find.byType(SpeedPanel));
        final anchor = tester.getRect(find.widgetWithText(TextButton, 'Speed'));
        expect(panel.width, lessThanOrEqualTo(360));
        expect(panel.height, lessThan(200));
        expect(panel.bottom, lessThanOrEqualTo(anchor.top));
        expect(panel.left, greaterThanOrEqualTo(12));
        expect(panel.right, lessThanOrEqualTo(size.width - 12));
        expect(tester.takeException(), isNull);
        final route = ModalRoute.of(tester.element(find.byType(SpeedPanel)))!;
        expect(route.barrierColor, isNull);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(find.text('Speed'), findsOneWidget);
        expect(find.text('Fullscreen'), findsNothing);
      });
    }
  }
}
