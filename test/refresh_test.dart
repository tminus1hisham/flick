import 'dart:async';

import 'package:flick/kit/focus.dart';
import 'package:flick/kit/refresh.dart';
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
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
      expect(find.bySemanticsLabel('Refreshing'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pump();
      expect(calls, 1);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Refreshing'), findsNothing);
    });
  }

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

  testWidgets('completion after disposal is safe', (tester) async {
    final pending = Completer<void>();
    await pump(tester, () => pending.future, ListView());
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump(const Duration(seconds: 1));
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
