import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'package:flick/screens/player.dart';

// PlayerScreen can't be pumped headless: Player() needs libmpv, which
// `flutter test` doesn't have. These cover the decisions it delegates to.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('phone Live portrait and fullscreen presentation restore without unlocking rotation', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform, (call) async { calls.add(call); return null; });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform, null));
    for (final portrait in [true, false, true]) {
      calls.clear();
      await setPlayerPresentation(portrait: portrait);
      expect(calls.map((call) => call.method), ['SystemChrome.setEnabledSystemUIMode', 'SystemChrome.setPreferredOrientations']);
      expect(calls.first.arguments, portrait ? 'SystemUiMode.edgeToEdge' : 'SystemUiMode.immersiveSticky');
      expect(calls.last.arguments, portrait ? ['DeviceOrientation.portraitUp']
        : ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight']);
    }
  });

  test('rotation request is dispatched even while system-bar acknowledgement is pending', () async {
    final mode = Completer<void>();
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform, (call) async {
        calls.add(call.method);
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') await mode.future;
        return null;
      });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform, null));
    final pending = setPlayerPresentation(portrait: true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, contains('SystemChrome.setPreferredOrientations'));
    mode.complete();
    await pending;
  });

  group('stoppedEarly', () {
    const d = Duration(minutes: 100);
    test('confirmed premature completion is recoverable without an error or an empty cache', () {
      expect(stoppedEarly(started: true, error: false, confirmed: true,
        position: const Duration(minutes: 40), duration: d, buffer: const Duration(minutes: 45)), isTrue);
      expect(stoppedEarly(started: true, error: false, confirmed: true,
        position: const Duration(minutes: 90), duration: d, buffer: d), isFalse);
      expect(stoppedEarly(started: true, error: false, confirmed: true,
        position: const Duration(minutes: 40), duration: Duration.zero, buffer: Duration.zero), isFalse);
    });
    bool early({
      bool started = true,
      bool error = true,
      Duration position = const Duration(minutes: 40),
      Duration duration = d,
      Duration? buffer,
    }) => stoppedEarly(
      started: started,
      error: error,
      position: position,
      duration: duration,
      buffer: buffer ?? position,
    );

    test('a stop before playback started is a failure', () {
      expect(early(started: false, error: false), isTrue);
    });
    test('past 90% is the end of the video', () {
      expect(early(position: const Duration(minutes: 91)), isFalse);
    });
    test('an unknown duration is the end of the video', () {
      expect(early(duration: Duration.zero), isFalse);
    });
    test('live termination is recoverable even with no duration or error', () {
      expect(stoppedEarly(live: true, started: true, error: false,
        position: Duration.zero, duration: Duration.zero, buffer: Duration.zero), isTrue);
    });
    test('early after a stream error with nothing buffered is a failure', () {
      expect(early(), isTrue);
    });
    test('early without a stream error is the end of the video', () {
      expect(early(error: false), isFalse);
    });
    test('early with data still buffered is not a failure', () {
      expect(early(buffer: const Duration(minutes: 45)), isFalse);
    });
  });

  test('embedded subtitles leave out files added by sub-add', () {
    final tracks = [
      SubtitleTrack.auto(),
      SubtitleTrack.no(),
      SubtitleTrack('1', 'English', 'eng'),
      SubtitleTrack('2', 'en.srt', 'eng'),
      SubtitleTrack.data('1\n00:00:01,000 --> 00:00:02,000\nHi'),
    ];
    expect(embeddedSubtitles(tracks, {'2'}).map((t) => t.id), ['1']);
  });

  group('addedSubtitle', () {
    final list = jsonEncode([
      {'id': 1, 'type': 'video'},
      {'id': 1, 'type': 'sub', 'external': false},
      {'id': 2, 'type': 'sub', 'external': true},
      {'id': 3, 'type': 'sub', 'external': true},
    ]);

    test('returns the newly selected external track', () {
      expect(addedSubtitle(list, '3', {'2'}), '3');
    });
    test(
      'a failed add leaves sid on an embedded track, Off or an earlier file',
      () {
        expect(addedSubtitle(list, '1', {}), isNull);
        expect(addedSubtitle(list, 'no', {}), isNull);
        expect(addedSubtitle(list, '2', {'2'}), isNull);
      },
    );
  });

  group('seekZone', () {
    int zone(double x, double y, Size s) =>
        seekZone(Offset(x, y), s, top: 64, bottom: 100);

    test('thirds of a landscape player', () {
      const s = Size(800, 360);
      expect(zone(100, 180, s), -1);
      expect(zone(400, 180, s), 0);
      expect(zone(700, 180, s), 1);
    });
    test('a narrow player keeps the middle as wide as the buttons', () {
      const s = Size(360, 640);
      expect(zone(20, 320, s), -1);
      expect(zone(60, 320, s), 0);
      expect(zone(300, 320, s), 0);
      expect(zone(340, 320, s), 1);
    });
    test('a tap on the ±10 buttons never seeks, at any width', () {
      for (final w in <double>[360, 480, 640, 800, 915, 1200]) {
        final s = Size(w, 360);
        // The group's outer edges, and just outside them.
        for (final dx in [0.0, 8]) {
          expect(zone(w / 2 - primaryBarWidth / 2 - dx, 180, s), 0, reason: '$w');
          expect(zone(w / 2 + primaryBarWidth / 2 + dx, 180, s), 0, reason: '$w');
        }
      }
    });
    test('a cutout on one side shifts the buttons; skew keeps them out', () {
      // media_kit's fullscreen pads its controls by the insets: a 40 dp cutout
      // on the left moves the group 20 dp right.
      const s = Size(760, 360), shift = 20.0;
      const edge = 760 / 2 + primaryBarWidth / 2 + shift;
      expect(seekZone(const Offset(edge, 180), s, top: 64, bottom: 100), 1);
      expect(
        seekZone(
          const Offset(edge, 180),
          s,
          top: 64,
          bottom: 100,
          skew: shift,
        ),
        0,
      );
    });
    test('the top bar and the seek bar with the bottom bar never seek', () {
      const s = Size(800, 360);
      expect(zone(100, 40, s), 0);
      expect(zone(700, 40, s), 0);
      // 360 - 100: the seek bar starts here.
      expect(zone(100, 270, s), 0);
      expect(zone(700, 350, s), 0);
      expect(zone(100, 70, s), -1);
      expect(zone(700, 250, s), 1);
    });
  });

  group('nudgeTarget', () {
    const duration = Duration(minutes: 40);
    Duration at(int s, {int? pending, required int by}) => nudgeTarget(
      position: Duration(seconds: s),
      pending: pending == null ? null : Duration(seconds: pending),
      duration: duration,
      seconds: by,
    );

    test('moves from the position', () {
      expect(at(100, by: 10), const Duration(seconds: 110));
      expect(at(100, by: -10), const Duration(seconds: 90));
    });
    test('adds up from a seek still pending, not the stale position', () {
      expect(at(100, pending: 120, by: 10), const Duration(seconds: 130));
      expect(at(100, pending: 120, by: -10), const Duration(seconds: 110));
    });
    test('stays within the video', () {
      expect(at(5, by: -10), Duration.zero);
      expect(at(5, pending: 0, by: -10), Duration.zero);
      expect(at(2395, by: 10), duration);
    });
  });

  group('SeekBurst', () {
    test('live nudges clamp to the moving cache boundaries', () {
      final burst = SeekBurst();
      expect(burst.nudge(-10, position: const Duration(seconds: 100),
        duration: const Duration(seconds: 110), start: const Duration(seconds: 95)), isTrue);
      expect(burst.settle(), const Duration(seconds: 95));
      burst.nudge(30, position: const Duration(seconds: 100),
        duration: const Duration(seconds: 110), start: const Duration(seconds: 95));
      expect(burst.settle(), const Duration(seconds: 110));
    });
    const duration = Duration(minutes: 40), at = Duration(seconds: 100);

    test('reopening clears pending seeks and stale landing suppression', () {
      final burst = SeekBurst()..nudge(-10, position: at, duration: duration);
      burst.settle();
      burst.nudge(-10, position: at, duration: duration);
      burst.cancel();
      expect(burst.settle(), isNull);
      expect(burst.current(Duration.zero), isTrue);
      expect((burst.side, burst.total), (0, 0));
    });

    test('taps add up to one target; settle ends the burst', () {
      final burst = SeekBurst();
      for (var i = 0; i < 3; i++) {
        expect(burst.nudge(10, position: at, duration: duration), isTrue);
      }
      expect((burst.side, burst.total), (1, 30));
      expect(burst.settle(), const Duration(seconds: 130));
      // Total stays for the fade-out; the next burst starts afresh.
      expect((burst.side, burst.total), (0, 30));
      expect(burst.settle(), isNull);
      burst.nudge(10, position: at, duration: duration);
      expect(burst.total, 10);
    });
    test('switching sides restarts the total, not the target', () {
      final burst = SeekBurst()
        ..nudge(10, position: at, duration: duration)
        ..nudge(10, position: at, duration: duration)
        ..nudge(-10, position: at, duration: duration);
      expect((burst.side, burst.total), (-1, 10));
      expect(burst.settle(), const Duration(seconds: 110));
    });
    test('a report from before the seek is stale until one lands', () {
      final t0 = DateTime(2026);
      final burst = SeekBurst()..nudge(10, position: at, duration: duration);
      expect(burst.settle(t0), const Duration(seconds: 110));
      // mpv still says 100 s just after seeking to 110 s.
      expect(burst.current(at, t0.add(const Duration(milliseconds: 300))), isFalse);
      // A report near the target lands it; later reports count again.
      expect(burst.current(const Duration(milliseconds: 110500), t0), isTrue);
      expect(burst.current(at, t0), isTrue);
    });
    test('a seek that never reports near its target stops holding after 2 s', () {
      final t0 = DateTime(2026);
      final burst = SeekBurst()..nudge(10, position: at, duration: duration);
      burst.settle(t0);
      expect(burst.current(at, t0.add(const Duration(seconds: 1))), isFalse);
      expect(burst.current(at, t0.add(const Duration(seconds: 3))), isTrue);
    });
    test('nothing before the video has a duration', () {
      final burst = SeekBurst();
      expect(burst.nudge(10, position: at, duration: Duration.zero), isFalse);
      expect((burst.side, burst.total), (0, 0));
      expect(burst.settle(), isNull);
    });
  });

  group('SeekTaps', () {
    const left = Offset(100, 180), right = Offset(700, 180);
    late SeekTaps taps;
    late Duration t;
    setUp(() {
      taps = SeekTaps();
      t = const Duration(seconds: 1);
    });
    // One tap of [held] ms at [p], [after] ms after the last one ended.
    int tap(
      Offset p, {
      int zone = 1,
      int burst = 0,
      int held = 50,
      int after = 100,
      int pointer = 1,
    }) {
      t += Duration(milliseconds: after);
      taps.down(pointer, p, t);
      t += Duration(milliseconds: held);
      return taps.up(pointer, p, t, zone: zone, burst: burst);
    }

    test('a single tap does nothing; a double tap seeks that way', () {
      expect(tap(right), 0);
      expect(tap(right), 1);
      expect(tap(left, zone: -1), 0);
      expect(tap(left, zone: -1), -1);
    });
    test('the second tap must come quickly, on the same side', () {
      expect(tap(right), 0);
      expect(tap(right, after: 400), 0);
      expect(tap(left, zone: -1), 0);
      expect(tap(right), 0);
    });
    test('a slow second tap counts from its press, like Android', () {
      // Pressed 250 ms after the first release, released 100 ms later.
      expect(tap(right), 0);
      expect(tap(right, after: 250, held: 100), 1);
    });
    test('the middle third never seeks', () {
      expect(tap(const Offset(400, 180), zone: 0), 0);
      expect(tap(const Offset(400, 180), zone: 0), 0);
    });
    test('while a burst is open every tap on its side counts', () {
      expect(tap(right, burst: 1), 1);
      expect(tap(right, burst: 1, after: 350), 1);
      expect(tap(left, zone: -1, burst: 1), 0);
    });
    test('a long press, a drag, a second finger or a cancel is no tap', () {
      expect(tap(right), 0);
      expect(tap(right, held: 600), 0);

      expect(tap(right), 0);
      t += const Duration(milliseconds: 100);
      taps.down(1, right, t);
      taps.move(1, right + const Offset(40, 0));
      t += const Duration(milliseconds: 50);
      expect(taps.up(1, right, t, zone: 1, burst: 0), 0);

      expect(tap(right), 0);
      t += const Duration(milliseconds: 100);
      taps.down(1, right, t);
      taps.down(2, left, t);
      t += const Duration(milliseconds: 50);
      expect(taps.up(2, left, t, zone: -1, burst: 0), 0);
      expect(taps.up(1, right, t, zone: 1, burst: 0), 0);

      expect(tap(right), 0);
      taps.down(1, right, t);
      taps.cancel(1);
      expect(tap(right), 0);
    });
  });
}
