import 'dart:async';

import 'package:flick/stall.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026);

  test('three stalls inside two minutes trigger', () {
    final d = StallDetector();
    expect(d.record(t0), isFalse);
    expect(d.record(t0.add(const Duration(seconds: 40))), isFalse);
    expect(d.record(t0.add(const Duration(seconds: 100))), isTrue);
  });

  test('spread-out stalls do not trigger', () {
    final d = StallDetector();
    expect(d.record(t0), isFalse);
    expect(d.record(t0.add(const Duration(minutes: 2, seconds: 10))), isFalse);
    expect(d.record(t0.add(const Duration(minutes: 4, seconds: 20))), isFalse);
  });

  test('reset clears history', () {
    final d = StallDetector()
      ..record(t0)
      ..record(t0)
      ..reset();
    expect(d.record(t0), isFalse);
  });

  group('PauseWait', () {
    Duration s(int n) => Duration(seconds: n);
    DateTime at(int sec, [int ms = 0]) => t0.add(Duration(seconds: sec, milliseconds: ms));

    // Stalls from [from] for [secs] seconds; returns whether it escalated.
    bool stall(PauseWait w, int from, int secs) {
      w.buffering(true, at(from));
      return w.buffering(false, at(from + secs));
    }

    test('explicit seeks raise the wait only while buffering and reset after recovery', () {
      final w = PauseWait()..position(s(10), at(0));
      w.seek(at(1));
      expect(w.seconds, 3); // cached seeks do not wait
      w.buffering(true, at(1));
      expect(w.seconds, 8);
      w.buffering(false, at(5));
      expect(w.seconds, 3);
      expect(w.repeated, isFalse);
      w.seek(at(6));
      w.reset();
      w.buffering(true, at(6));
      expect(w.seconds, 3);
    });

    test('late position jumps raise an existing wait and permanent escalation survives a seek', () {
      final w = PauseWait()..position(s(10), at(0));
      w.buffering(true, at(1));
      w.position(s(600), at(1, 200));
      expect(w.seconds, 8);
      w.buffering(false, at(5));
      expect(w.seconds, 3);
      stall(w, 20, 3);
      stall(w, 40, 3);
      w.seek(at(45));
      w.buffering(true, at(45));
      w.buffering(false, at(50));
      expect(w.seconds, 8);
      w.reset();
      expect(w.seconds, 3);
    });

    test('two genuine stalls inside 60 s escalate once', () {
      final w = PauseWait()..position(s(10), at(0));
      expect(w.seconds, 3);
      expect(stall(w, 0, 3), isFalse);
      expect(stall(w, 40, 3), isTrue);
      expect(w.seconds, 8);
      expect(stall(w, 50, 3), isFalse); // already escalated
      expect(w.seconds, 8);
    });

    test('two stalls 61 s apart do not escalate', () {
      final w = PauseWait()..position(s(10), at(0));
      expect(stall(w, 0, 3), isFalse);
      expect(stall(w, 61, 3), isFalse);
      expect(w.seconds, 3);
    });

    test('a stall right after a seek jump does not count', () {
      final w = PauseWait()..position(s(10), at(0));
      expect(stall(w, 0, 3), isFalse);
      w.position(s(20), at(30));
      w.position(s(600), at(30, 500)); // seek
      w.buffering(true, at(31));
      expect(w.buffering(false, at(36)), isFalse);
      expect(w.seconds, 3);
    });

    test('a seek jump reported after buffering began does not count', () {
      final w = PauseWait()..position(s(10), at(0));
      expect(stall(w, 0, 3), isFalse);
      w.position(s(19), at(29));
      w.position(s(20), at(30)); // normal playback: no jump just before the stall
      w.buffering(true, at(31));
      w.position(s(600), at(31, 200));
      expect(w.buffering(false, at(36)), isFalse);
    });

    test('a stall of 2 s or less does not count', () {
      final w = PauseWait()..position(s(10), at(0));
      expect(stall(w, 0, 3), isFalse);
      expect(stall(w, 30, 2), isFalse);
      expect(w.seconds, 3);
    });

    test('buffering before playback starts does not count', () {
      final w = PauseWait();
      w.buffering(true, at(0));
      w.buffering(false, at(10));
      w.position(s(10), at(10));
      expect(stall(w, 20, 3), isFalse);
    });

    test('three genuine stalls inside 2 min set repeated; seeks and short stalls do not count', () {
      final w = PauseWait()..position(s(10), at(0));
      stall(w, 0, 3);
      stall(w, 20, 2); // short
      w.position(s(600), at(39, 500)); // seek
      stall(w, 40, 3);
      stall(w, 60, 3);
      expect(w.repeated, isFalse);
      stall(w, 100, 3); // escalated already; still counted
      expect(w.repeated, isTrue);
      expect(w.seconds, 8);
    });
  });

  group('EarlyEndCheck', () {
    testWidgets('confirms idle only after one second', (tester) async {
      final check = EarlyEndCheck();
      addTearDown(check.cancel);
      var ends = 0, checks = 0;
      check.schedule(const Duration(minutes: 40), idle: () async { checks++; return true; },
        ended: () => ends++, recovered: () => fail('unexpected recovery'));
      await tester.pump(const Duration(milliseconds: 999));
      expect(checks, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(ends, 1);
      expect(check.pending, isFalse);
    });

    testWidgets('position progress, seeking/retry/disposal cancellation and late replies cannot end a new session', (tester) async {
      final check = EarlyEndCheck();
      addTearDown(check.cancel);
      var ends = 0;
      void schedule(Future<bool> Function() idle) => check.schedule(const Duration(minutes: 40),
        idle: idle, ended: () => ends++, recovered: () {});
      schedule(() async => true);
      check.position(Duration.zero); // mpv close reset is not progress
      expect(check.pending, isTrue);
      check.position(const Duration(minutes: 40, seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(ends, 0);
      final idle = Completer<bool>();
      schedule(() => idle.future);
      await tester.pump(const Duration(seconds: 1));
      check.cancel();
      idle.complete(true);
      await tester.pump();
      expect(ends, 0);
      schedule(() async => true);
      check.cancel();
      await tester.pump(const Duration(seconds: 1));
      expect(ends, 0);
    });

    testWidgets('the last frame reporting just after end of file is not progress', (tester) async {
      final check = EarlyEndCheck();
      addTearDown(check.cancel);
      var ends = 0;
      const stopped = Duration(minutes: 1, seconds: 43, milliseconds: 288);
      check.schedule(stopped, idle: () async => true, ended: () => ends++, recovered: () => fail('unexpected recovery'));
      check.position(stopped + const Duration(milliseconds: 63)); // measured on an emulator when a stream died
      expect(check.pending, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(ends, 1);
    });

    testWidgets('a transient EOF or unavailable idle query recovers', (tester) async {
      final check = EarlyEndCheck();
      addTearDown(check.cancel);
      var recoveries = 0;
      for (final idle in <Future<bool> Function()>[() async => false, () async => throw StateError('disposed')]) {
        check.schedule(const Duration(minutes: 40), idle: idle,
          ended: () => fail('unexpected end'), recovered: () => recoveries++);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(recoveries, 2);
    });
  });

  group('StartSettle', () {
    const start = Duration(minutes: 3);
    test('holds until playback has moved far enough', () {
      final settle = StartSettle()..start(start);
      expect(settle.holding, isTrue);
      expect(settle.position(start + const Duration(milliseconds: 400), buffering: false), isFalse);
      expect(settle.holding, isTrue);
      expect(settle.position(start + settleAdvance, buffering: false), isTrue);
      expect(settle.holding, isFalse);
      expect(settle.position(start + settleAdvance * 2, buffering: false), isFalse);
    });

    test('a pause to buffer straight after the first position does not end it', () {
      final settle = StartSettle()..start(start);
      expect(settle.position(start + settleAdvance, buffering: true), isFalse);
      expect(settle.holding, isTrue);
      expect(settle.position(start + settleAdvance, buffering: false), isTrue);
    });

    test('a seek either way ends it, and so does cancel', () {
      expect((StartSettle()..start(start)).position(start - settleAdvance, buffering: false), isTrue);
      expect((StartSettle()..start(start)).position(start + const Duration(minutes: 1), buffering: false), isTrue);
      final settle = StartSettle()..start(start);
      settle.cancel();
      expect(settle.holding, isFalse);
      expect(settle.position(start + settleAdvance, buffering: false), isFalse);
    });
  });

  test('bufferView keeps Starting up while playback settles, with nothing buffering', () {
    BufferView settling({bool online = true}) => bufferView(started: true, settling: true, buffering: false,
      waited: Duration.zero, percent: 0, lastProgress: null, online: online);
    expect(settling().phase, BufferPhase.starting);
    expect(settling(online: false).phase, BufferPhase.offline);
  });

  group('bufferView', () {
    const ms = Duration(milliseconds: 1);
    BufferView view({
      bool started = true,
      bool buffering = true,
      Duration waited = const Duration(seconds: 1),
      double percent = 0,
      double? lastProgress,
      bool online = true,
    }) => bufferView(
          started: started,
          buffering: buffering,
          waited: waited,
          percent: percent,
          lastProgress: lastProgress,
          online: online,
        );

    test('a mid-play stall stays hidden before 600 ms', () {
      expect(view(waited: ms * 599).phase, BufferPhase.hidden);
      expect(view(waited: ms * 600).phase, BufferPhase.stalled);
      expect(view(buffering: false, waited: const Duration(seconds: 5)).phase, BufferPhase.hidden);
    });

    test('starting shows before the first frame whatever buffering says', () {
      expect(view(started: false, buffering: false, waited: Duration.zero).phase, BufferPhase.starting);
      expect(view(started: false, buffering: true, waited: Duration.zero).phase, BufferPhase.starting);
    });

    test('offline replaces only a visible phase', () {
      expect(view(started: false, online: false, waited: Duration.zero).phase, BufferPhase.offline);
      expect(view(online: false).phase, BufferPhase.offline);
      expect(view(online: false, waited: ms * 100).phase, BufferPhase.hidden);
      expect(view(online: false, buffering: false).phase, BufferPhase.hidden);
    });

    test('progress comes from percent, is kept offline and is null at 0', () {
      expect(view(percent: 40).progress, closeTo(.4, 1e-9));
      expect(view(percent: 0, lastProgress: .3).progress, isNull);
      expect(view(percent: 0).progress, isNull);
      expect(view(online: false, percent: 0, lastProgress: .3).progress, .3);
      expect(view(online: false, percent: 80, lastProgress: .3).progress, .3);
    });
  });

  group('StuckWatch', () {
    final t0 = DateTime(2026);
    DateTime at(int s) => t0.add(Duration(seconds: s));
    const p = Duration(minutes: 43);

    test('playing at a frozen position for 5 s is stuck, once', () {
      final w = StuckWatch();
      expect(w.tick(p, playing: true, now: at(0)), isFalse);
      expect(w.tick(p, playing: true, now: at(4)), isFalse);
      expect(w.tick(p, playing: true, now: at(5)), isTrue);
      expect(w.stuck, isTrue);
      expect(w.tick(p, playing: true, now: at(10)), isFalse);
    });
    test('a moving position or a pause is never stuck', () {
      final w = StuckWatch();
      for (var i = 0; i < 20; i++) {
        expect(w.tick(p + Duration(seconds: i), playing: true, now: at(i * 5)), isFalse);
      }
      final paused = StuckWatch();
      for (var i = 0; i < 20; i++) {
        expect(paused.tick(p, playing: false, now: at(i * 5)), isFalse);
      }
      expect(paused.stuck, isFalse);
    });
    test('a pause restarts the clock', () {
      final w = StuckWatch();
      w.tick(p, playing: true, now: at(0));
      w.tick(p, playing: false, now: at(4));
      expect(w.tick(p, playing: true, now: at(6)), isFalse);
      expect(w.tick(p, playing: true, now: at(10)), isFalse);
      expect(w.tick(p, playing: true, now: at(11)), isTrue);
    });
    test('the next position report ends it, and only then', () {
      final w = StuckWatch();
      w.tick(p, playing: true, now: at(0));
      w.tick(p, playing: true, now: at(5));
      expect(w.position(p), isFalse);
      expect(w.stuck, isTrue);
      expect(w.position(p + const Duration(seconds: 1)), isTrue);
      expect(w.stuck, isFalse);
      expect(w.position(p + const Duration(seconds: 2)), isFalse);
    });
    test('reset forgets everything', () {
      final w = StuckWatch();
      w.tick(p, playing: true, now: at(0));
      w.tick(p, playing: true, now: at(5));
      w.reset();
      expect(w.stuck, isFalse);
      expect(w.tick(p, playing: true, now: at(6)), isFalse);
    });
  });

  group('onStreamFailure', () {
    FailureStep step({bool starter = true, bool switching = false, bool starting = false, bool retrying = false,
        bool none = false, int switches = 0}) => onStreamFailure(hasStarter: starter, switching: switching,
        starting: starting, retrying: retrying, noMoreStreams: none, switches: switches);

    test('Live, offline and magnets always show it, even during Retry', () {
      expect(step(starter: false), FailureStep.show);
      expect(step(starter: false, retrying: true), FailureStep.show);
      expect(step(starter: false, switching: true), FailureStep.show);
    });
    test('with a starter: switch, note, ignore or show', () {
      expect(step(), FailureStep.trySwitch);
      expect(step(switching: true), FailureStep.note);
      expect(step(starting: true), FailureStep.ignore);
      expect(step(retrying: true), FailureStep.ignore);
      expect(step(none: true), FailureStep.show);
      expect(step(switches: maxSwitches), FailureStep.show);
    });
  });

  group('stallGaveUp', () {
    bool up({bool online = true, bool busy = false, bool paused = false, bool exhausted = true, Duration? waited = giveUpLimit}) =>
        stallGaveUp(online: online, busy: busy, paused: paused, exhausted: exhausted, waited: waited);
    test('only with nothing left, online, not busy or paused, after 90 s of waiting', () {
      expect(up(), isTrue);
      expect(up(paused: true), isFalse);
      expect(up(online: false), isFalse);
      expect(up(busy: true), isFalse);
      expect(up(exhausted: false), isFalse);
      expect(up(waited: const Duration(seconds: 89)), isFalse);
      expect(up(waited: null), isFalse);
    });
  });

  group('switchDue', () {
    bool due({bool online = true, bool busy = false, bool paused = false, int switches = 0, bool repeated = false,
        bool opening = false, bool seeking = false, Duration? waited}) => switchDue(online: online, busy: busy,
        paused: paused, switches: switches, repeatedStalls: repeated, opening: opening, seeking: seeking, waited: waited);

    test('a stall waits 15 s, a seek 30 s and opening 60 s', () {
      expect(due(waited: const Duration(seconds: 14)), isFalse);
      expect(due(waited: stallLimit), isTrue);
      expect(due(seeking: true, waited: const Duration(seconds: 29)), isFalse);
      expect(due(seeking: true, waited: seekLimit), isTrue);
      expect(due(opening: true, waited: const Duration(seconds: 59)), isFalse);
      expect(due(opening: true, waited: openLimit), isTrue);
    });
    test('repeated stalls switch at once, even when not buffering now', () {
      expect(due(repeated: true), isTrue);
      expect(due(), isFalse);
    });
    test('never offline, paused, busy or past the limit', () {
      for (final blocked in [due(online: false, repeated: true), due(paused: true, repeated: true),
          due(busy: true, repeated: true), due(switches: maxSwitches, repeated: true)]) {
        expect(blocked, isFalse);
      }
      expect(due(switches: maxSwitches - 1, repeated: true), isTrue);
    });
  });
}
