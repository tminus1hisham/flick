import 'dart:async';

import 'package:flick/kit/refresh.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => device.tv = false);

  Future<void> pump(WidgetTester tester, Future<void> Function() refresh, Widget child,
      {bool scrollable = true}) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(body: FlickRefresh(
      onRefresh: refresh, scrollable: scrollable, child: child))));
  }

  for (final empty in [false, true]) {
    testWidgets('pull refreshes ${empty ? 'empty' : 'short'} lists and waits for completion', (tester) async {
      var calls = 0;
      final pending = Completer<void>();
      await pump(tester, () { calls++; return pending.future; }, ListView(children: [
        if (!empty) const Text('One item'),
      ]));
      expect(find.byIcon(Icons.refresh), findsNothing);
      final gesture = await tester.startGesture(tester.getCenter(find.byType(ListView)));
      await gesture.moveBy(const Offset(0, 100));
      await tester.pump();
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(tester.getRect(find.byIcon(Icons.refresh)).top, greaterThan(0));
      await gesture.moveBy(const Offset(0, 300));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(find.bySemanticsLabel('Refreshing'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pump();
      expect(calls, 1);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Refreshing'), findsNothing);
      expect(find.byIcon(Icons.refresh), findsNothing);
    });
  }

  testWidgets('pull feedback follows the drag instead of jumping to its resting position', (tester) async {
    await pump(tester, () async {}, ListView(children: const [Text('Content')]));
    final gesture = await tester.startGesture(tester.getCenter(find.byType(ListView)));
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump();
    final first = tester.getTopLeft(find.byIcon(Icons.refresh)).dy;
    await gesture.moveBy(const Offset(0, 50));
    await tester.pump();
    expect(tester.getTopLeft(find.byIcon(Icons.refresh)).dy, greaterThan(first));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('repeated refresh callbacks share the pending request', (tester) async {
    var calls = 0;
    final pending = Completer<void>();
    await pump(tester, () { calls++; return pending.future; }, ListView());
    final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh;
    final first = refresh();
    final second = refresh();
    expect(calls, 1);
    pending.complete();
    await Future.wait([first, second]);
    await tester.pumpAndSettle();
  });

  testWidgets('placeholder can be pulled; refresh failures remain retryable', (tester) async {
    var calls = 0;
    await pump(tester, () async { if (++calls == 1) throw StateError('offline'); },
      const Center(child: Text('No results')), scrollable: false);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('Could not refresh. Pull down to try again.'), findsOneWidget);
    expect(find.text('No results'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Could not refresh. Pull down to try again.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nested horizontal rows do not trigger page refresh', (tester) async {
    var calls = 0;
    await pump(tester, () async { calls++; }, ListView(children: [
      SizedBox(height: 100, child: ListView(scrollDirection: Axis.horizontal, children: const [SizedBox(width: 1600)])),
    ]));
    await tester.drag(find.byType(ListView).last, const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('scrolling below the top does not refresh', (tester) async {
    var calls = 0;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pump(tester, () async { calls++; }, ListView(controller: scroll,
      children: [for (var i = 0; i < 100; i++) SizedBox(height: 50, child: Text('Item $i'))]));
    scroll.jumpTo(500);
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(scroll.offset, greaterThan(0));
  });

  testWidgets('screen readers have a refresh action', (tester) async {
    var calls = 0;
    await pump(tester, () async { calls++; }, ListView(children: const [Text('Content')]));
    final semantics = tester.widget<Semantics>(find.byWidgetPredicate((w) => w is Semantics &&
      w.properties.customSemanticsActions?.keys.any((a) => a.label == 'Refresh') == true));
    semantics.properties.customSemanticsActions!.values.single();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Content'), findsOneWidget);
  });

  testWidgets('completion after disposal is safe', (tester) async {
    final pending = Completer<void>();
    await pump(tester, () => pending.future, ListView());
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    pending.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV retains its existing child and remote behavior', (tester) async {
    device.tv = true;
    await pump(tester, () async {}, const Text('Remote content'));
    expect(find.byType(RefreshIndicator), findsNothing);
    expect(find.text('Remote content'), findsOneWidget);
  });
}
