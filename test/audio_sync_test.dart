import 'dart:async';

import 'package:flick/audio_sync.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/audio_sync_row.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Holds each write open until the test finishes it.
class _Mpv {
  final writes = <double>[];
  final _open = <Completer<void>>[];

  Future<void> call(double seconds) {
    writes.add(seconds);
    final write = Completer<void>();
    _open.add(write);
    return write.future;
  }

  Future<void> finish() async {
    _open.removeAt(0).complete();
    await pumpEventQueue();
  }

  Future<void> fail() async {
    _open.removeAt(0).completeError(StateError('mpv'));
    await pumpEventQueue();
  }

  /// For widget tests, whose fake clock never runs [pumpEventQueue]'s timer.
  void release() => _open.removeAt(0).complete();
  void reject() => _open.removeAt(0).completeError(StateError('mpv'));
}

Future<void> _pumpRow(WidgetTester tester, AudioSync sync, {double scale = 1}) async {
  tester.view.physicalSize = const Size(640, 360);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    shortcuts: tvShortcuts,
    theme: flickTheme(tv: device.tv),
    home: MediaQuery(
      data: MediaQueryData(size: const Size(640, 360), textScaler: TextScaler.linear(scale)),
      child: Scaffold(body: SingleChildScrollView(child: AudioSyncRow(sync: sync))),
    ),
  ));
  await tester.pump();
}

Finder _frame(String label) => find.byWidgetPredicate((w) => w is FocusFrame && w.semanticLabel == label);

Future<void> _focus(WidgetTester tester, String label) async {
  tester.widget<Focus>(find.descendant(of: _frame(label), matching: find.byType(Focus)).first).focusNode!.requestFocus();
  await tester.pump();
}

String? _focused() =>
    FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<FocusFrame>()?.semanticLabel;

Future<void> _select(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pump();
}

void main() {
  tearDown(() => device.tv = false);

  group('the row', () {
    testWidgets('shows a change without its parent rebuilding', (tester) async {
      final sync = AudioSync((_) async {});
      addTearDown(sync.dispose);
      await _pumpRow(tester, sync);
      expect(find.text('In sync'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.pump();
      expect(find.text('+0.10 s · later'), findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pump();
      expect(find.text('In sync'), findsOneWidget);
    });

    testWidgets('a failure shows the old value and Retry, and Retry clears it', (tester) async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      addTearDown(sync.dispose);
      await _pumpRow(tester, sync);
      expect(find.text('Retry'), findsNothing);
      await tester.tap(find.text('Later'));
      await tester.pump();
      mpv.reject();
      await tester.pump(); // delivers the error; no frame is scheduled yet
      await tester.pump();
      expect(find.text('Could not change audio sync.'), findsOneWidget);
      expect(find.text('In sync'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      mpv.release();
      await tester.pump();
      expect(find.text('Could not change audio sync.'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('+0.10 s · later'), findsOneWidget);
    });

    testWidgets('on a phone the end stops are disabled', (tester) async {
      final writes = <double>[];
      final sync = AudioSync((s) async => writes.add(s));
      addTearDown(sync.dispose);
      for (var i = 0; i < 50; i++) {
        await sync.later();
      }
      writes.clear();
      await _pumpRow(tester, sync);
      expect(tester.widget<FocusFrame>(_frame('Later')).onActivate, isNull);
      expect(tester.widget<FocusFrame>(_frame('Earlier')).onActivate, isNotNull);
      await tester.tap(find.text('Later'));
      await tester.pump();
      expect(writes, isEmpty);
      expect(find.text('+5.00 s · later'), findsOneWidget);
    });

    testWidgets('has spoken labels for every control', (tester) async {
      final handle = tester.ensureSemantics();
      final sync = AudioSync((_) async {});
      addTearDown(sync.dispose);
      await _pumpRow(tester, sync);
      for (final label in ['Audio sync', 'In sync', 'Earlier', 'Later', 'Reset']) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      handle.dispose();
    });

    for (final tv in [false, true]) {
      testWidgets('fits a landscape screen at 1.3x with the failure showing, tv: $tv', (tester) async {
        device.tv = tv;
        final mpv = _Mpv();
        final sync = AudioSync(mpv.call);
        addTearDown(sync.dispose);
        await _pumpRow(tester, sync, scale: 1.3);
        await tester.tap(find.text('Later'));
        await tester.pump();
        mpv.reject();
        await tester.pump(); // delivers the error; no frame is scheduled yet
        await tester.pump();
        expect(find.text('Could not change audio sync.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('on TV', () {
    testWidgets('Select keeps focus on Later across a slow write, and presses add up', (tester) async {
      device.tv = true;
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      addTearDown(sync.dispose);
      await _pumpRow(tester, sync);
      await _focus(tester, 'Earlier');
      await _focus(tester, 'Later');

      await _select(tester);
      expect(mpv.writes, [0.1], reason: 'the write is still open');
      expect(_focused(), 'Later');
      await _select(tester);
      await _select(tester);
      expect(_focused(), 'Later');
      expect(find.text('+0.30 s · later'), findsOneWidget);

      mpv.release();
      await tester.pump();
      expect(mpv.writes, [0.1, 0.3]);
      mpv.release();
      await tester.pump();
      expect(_focused(), 'Later');
      expect(sync.milliseconds, 300);
    });

    testWidgets('the end stop keeps focus, so one press too many cannot hit Reset', (tester) async {
      device.tv = true;
      final sync = AudioSync((_) async {});
      addTearDown(sync.dispose);
      for (var i = 0; i < 49; i++) {
        await sync.later();
      }
      await _pumpRow(tester, sync);
      await _focus(tester, 'Reset');
      await _focus(tester, 'Later');

      await _select(tester);
      await tester.pump();
      expect(sync.milliseconds, audioSyncLimit);
      expect(_focused(), 'Later');
      await _select(tester);
      await tester.pump();
      expect(sync.milliseconds, audioSyncLimit);
      expect(_focused(), 'Later');
    });

    testWidgets('Reset keeps focus', (tester) async {
      device.tv = true;
      final sync = AudioSync((_) async {});
      addTearDown(sync.dispose);
      await sync.later();
      await _pumpRow(tester, sync);
      await _focus(tester, 'Reset');
      await _select(tester);
      await tester.pump();
      expect(sync.milliseconds, 0);
      expect(_focused(), 'Reset');
    });

    testWidgets('Retry leaves focus inside the row when it succeeds or fails', (tester) async {
      device.tv = true;
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      addTearDown(sync.dispose);
      await _pumpRow(tester, sync);
      await _focus(tester, 'Later');
      await _select(tester);
      mpv.reject();
      await tester.pump();
      await tester.pump();
      expect(_focused(), 'Later', reason: 'the failure appearing does not move focus');

      await _focus(tester, 'Retry');
      await _select(tester);
      await tester.pump();
      expect(_focused(), isNotNull, reason: 'Retry has gone while the write is open');
      mpv.reject();
      await tester.pump();
      await tester.pump();
      expect(_focused(), isNotNull, reason: 'failed again');

      await _focus(tester, 'Retry');
      await _select(tester);
      await tester.pump();
      mpv.release();
      await tester.pump();
      expect(sync.failed, isFalse);
      expect(_focused(), isNotNull, reason: 'succeeded');
    });
  });

  group('label', () {
    test('reads In sync, later and earlier in two decimals', () {
      expect(audioSyncLabel(0), 'In sync');
      expect(audioSyncLabel(200), '+0.20 s · later');
      expect(audioSyncLabel(-1500), '−1.50 s · earlier');
      expect(audioSyncLabel(5000), '+5.00 s · later');
    });
  });

  group('steps', () {
    Future<void> instant(double _) async {}

    test('move by 100 ms and send seconds to mpv', () async {
      final writes = <double>[];
      final sync = AudioSync((s) async => writes.add(s));
      await sync.later();
      await sync.later();
      await sync.earlier();
      await sync.earlier();
      await sync.earlier();
      expect(sync.milliseconds, -100);
      expect(writes, [0.1, 0.2, 0.1, 0, -0.1]);
    });

    test('stop at +5 s and -5 s', () async {
      final sync = AudioSync(instant);
      for (var i = 0; i < 49; i++) {
        await sync.later();
      }
      expect(sync.milliseconds, 4900);
      expect(sync.canStepLater, isTrue);
      await sync.later();
      expect(sync.milliseconds, audioSyncLimit);
      expect(sync.canStepLater, isFalse);
      await sync.later();
      expect(sync.milliseconds, audioSyncLimit);
      expect(sync.canStepEarlier, isTrue);

      await sync.reset();
      for (var i = 0; i < 51; i++) {
        await sync.earlier();
      }
      expect(sync.milliseconds, -audioSyncLimit);
      expect(sync.canStepEarlier, isFalse);
    });

    test('never drift, however many steps are taken', () async {
      final writes = <double>[];
      final sync = AudioSync((s) async => writes.add(s));
      for (var i = 0; i < 30; i++) {
        await sync.later();
      }
      expect(writes.last, 3.0);
      expect(writes[2], 0.3);
    });

    test('a repeated reset writes nothing', () async {
      final writes = <double>[];
      final sync = AudioSync((s) async => writes.add(s));
      await sync.reset();
      await sync.newVideo();
      expect(writes, isEmpty);
    });

    test('tell listeners at once, before mpv has answered', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      var heard = 0;
      sync.addListener(() => heard++);
      unawaited(sync.later());
      expect(heard, 1);
      expect(sync.label, '+0.10 s · later');
      await pumpEventQueue();
      await mpv.finish();
    });
  });

  group('writes', () {
    test('run one at a time and drop a stale queued value', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      unawaited(sync.later());
      unawaited(sync.later());
      unawaited(sync.later());
      await pumpEventQueue();
      expect(mpv.writes, [0.1], reason: 'the first is still in flight');
      expect(sync.milliseconds, 400, reason: 'presses add up while it is');

      await mpv.finish();
      expect(mpv.writes, [0.1, 0.4], reason: '0.2 and 0.3 never reach mpv');
      await mpv.finish();
      expect(sync.milliseconds, 400);
      expect(sync.failed, isFalse);
    });

    test('a stale write failing reports nothing when a newer one succeeds', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      unawaited(sync.later());
      await mpv.fail();
      expect(sync.failed, isFalse);
      await mpv.finish();
      expect(sync.failed, isFalse);
      expect(sync.milliseconds, 200);
    });

    test('nothing queued reaches a disposed player', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      unawaited(sync.later());
      sync.dispose();
      await mpv.finish();
      expect(mpv.writes, [0.1]);
    });

    test('a press after dispose is ignored', () async {
      final writes = <double>[];
      final sync = AudioSync((s) async => writes.add(s));
      sync.dispose();
      await sync.later();
      expect(writes, isEmpty);
    });

    test('a failure after dispose does not notify', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      sync.dispose();
      await mpv.fail();
      expect(mpv.writes, [0.1]);
    });
  });

  group('failure', () {
    test('keeps the old value and offers Retry', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      await mpv.finish();
      unawaited(sync.later());
      await pumpEventQueue();
      expect(sync.milliseconds, 200);

      await mpv.fail();
      expect(sync.failed, isTrue);
      expect(sync.milliseconds, 100, reason: 'mpv still has the old value');
      expect(sync.label, '+0.10 s · later');
    });

    test('Retry sends the value that failed and clears the failure', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      await mpv.fail();
      expect(sync.milliseconds, 0);

      unawaited(sync.retry());
      expect(sync.failed, isFalse);
      await pumpEventQueue();
      expect(mpv.writes, [0.1, 0.1]);
      await mpv.finish();
      expect(sync.milliseconds, 100);
    });

    test('Retry can fail again and stays on the old value', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      await mpv.fail();
      unawaited(sync.retry());
      await pumpEventQueue();
      await mpv.fail();
      expect(sync.failed, isTrue);
      expect(sync.milliseconds, 0);
    });

    test('Retry with nothing failed writes nothing', () async {
      final writes = <double>[];
      final sync = AudioSync((s) async => writes.add(s));
      await sync.retry();
      expect(writes, isEmpty);
    });

    test('a step after a failure counts from what mpv has', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      await mpv.fail();
      unawaited(sync.earlier());
      expect(sync.failed, isFalse);
      expect(sync.milliseconds, -100);
      await pumpEventQueue();
      expect(mpv.writes.last, -0.1);
      await mpv.finish();
    });

    test('a later queue still runs after a failure', () async {
      var failing = true;
      final writes = <double>[];
      final sync = AudioSync((s) async {
        writes.add(s);
        if (failing) throw StateError('mpv');
      });
      await sync.later();
      expect(sync.failed, isTrue);
      failing = false;
      await sync.later();
      expect(sync.failed, isFalse);
      expect(sync.milliseconds, 100);
      expect(writes, [0.1, 0.1]);
    });
  });

  group('a new video', () {
    test('goes back to in sync', () async {
      final writes = <double>[];
      final sync = AudioSync((s) async => writes.add(s));
      await sync.later();
      await sync.newVideo();
      expect(sync.milliseconds, 0);
      expect(sync.label, 'In sync');
      expect(writes, [0.1, 0]);
    });

    test('replaces a stale queued value', () async {
      final mpv = _Mpv();
      final sync = AudioSync(mpv.call);
      unawaited(sync.later());
      await pumpEventQueue();
      unawaited(sync.later());
      unawaited(sync.newVideo());
      await mpv.finish();
      expect(mpv.writes, [0.1, 0]);
      await mpv.finish();
      expect(sync.milliseconds, 0);
    });

    test('clears an old failure once the reset lands', () async {
      final writes = <double>[];
      var failing = true;
      final sync = AudioSync((s) async {
        writes.add(s);
        if (failing) throw StateError('mpv');
      });
      await sync.later();
      expect(sync.failed, isTrue);
      failing = false;
      await sync.newVideo();
      expect(sync.failed, isFalse);
      expect(sync.milliseconds, 0);
    });
  });
}
