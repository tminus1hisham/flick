import 'package:flick/kit/focus.dart';
import 'package:flick/screens/player_tools.dart';
import 'package:flick/screens/sleep_row.dart';
import 'package:flick/sleep_timer.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/upnext.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late SleepTimer timer;

  void pass(Duration d) => now = now.add(d);

  /// Runs a 15 minute timer up to [left] before its end.
  void runTo(Duration left) {
    timer.choose(SleepChoice.min15);
    pass(const Duration(minutes: 15) - left);
  }

  setUp(() {
    now = DateTime(2026, 11, 6, 23);
    timer = SleepTimer(clock: () => now);
  });

  group('choices and labels', () {
    test('every length counts from the moment it is chosen', () {
      for (final (choice, minutes) in [
        (SleepChoice.min15, 15),
        (SleepChoice.min30, 30),
        (SleepChoice.min60, 60),
        (SleepChoice.min90, 90),
      ]) {
        timer.choose(choice);
        expect(timer.left, Duration(minutes: minutes));
      }
    });

    test('off and end of video have no countdown and never expire', () {
      for (final choice in [SleepChoice.off, SleepChoice.endOfVideo]) {
        timer.choose(choice);
        pass(const Duration(days: 1));
        expect(timer.left, isNull);
        expect(timer.expired, isFalse);
        expect(timer.level, 1);
      }
    });

    test('live has no end of this video', () {
      expect(sleepChoices(live: true), isNot(contains(SleepChoice.endOfVideo)));
      expect(sleepChoices(live: false), contains(SleepChoice.endOfVideo));
      expect(sleepChoices(live: false).first, SleepChoice.off);
    });

    test('time left reads as a clock and rounds up', () {
      expect(sleepLeftLabel(const Duration(minutes: 15)), '15:00');
      expect(sleepLeftLabel(const Duration(minutes: 90)), '1:30:00');
      expect(sleepLeftLabel(const Duration(minutes: 4, seconds: 59)), '4:59');
      expect(sleepLeftLabel(const Duration(minutes: 14, seconds: 59, milliseconds: 1)), '15:00');
      expect(sleepLeftLabel(const Duration(hours: 1, seconds: 5)), '1:00:05');
      expect(sleepLeftLabel(const Duration(milliseconds: 1)), '0:01');
      expect(sleepLeftLabel(Duration.zero), '0:00');
    });

    test('a deadline in the past reads as zero left and expired', () {
      runTo(Duration.zero);
      pass(const Duration(minutes: 5));
      expect(timer.left, Duration.zero);
      expect(timer.expired, isTrue);
      expect(timer.level, 0);
    });
  });

  group('fade curve', () {
    test('full volume until the last 30 s, then a straight line to nothing', () {
      runTo(const Duration(seconds: 31));
      expect(timer.level, 1);
      pass(const Duration(seconds: 1));
      expect(timer.left, sleepFadeLength);
      expect(timer.level, 1);
      pass(const Duration(seconds: 15));
      expect(timer.level, closeTo(0.5, 1e-9));
      pass(const Duration(seconds: 12));
      expect(timer.level, closeTo(0.1, 1e-9));
      pass(const Duration(seconds: 3));
      expect(timer.level, 0);
    });

    test('the volume follows the level from where the viewer had it', () {
      final fade = SleepFade();
      expect(fade.step(1, 80), isNull, reason: 'nothing to write before the fade');
      expect(fade.base, isNull);
      expect(fade.step(0.5, 80), 40);
      // The player now reports the faded volume; the base must not follow it down.
      expect(fade.step(0.25, 40), 20);
      expect(fade.base, 80);
      expect(fade.step(0, 20), 0);
    });

    test('expiry restores the volume once', () {
      final fade = SleepFade()..step(0.1, 60);
      expect(fade.end(), 60);
      expect(fade.end(), isNull);
    });

    test('muted before the fade stays muted after it', () {
      final fade = SleepFade();
      expect(fade.step(0.5, 0), 0);
      expect(fade.end(), 0);
    });
  });

  group('off during the fade', () {
    test('restores the volume at once and writes nothing after that', () {
      final fade = SleepFade();
      runTo(const Duration(seconds: 15));
      expect(fade.step(timer.level, 80), closeTo(40, 1e-9));
      timer.choose(SleepChoice.off);
      expect(fade.step(timer.level, 40), 80);
      expect(fade.step(timer.level, 80), isNull);
    });

    test('choosing a longer time also restores it', () {
      final fade = SleepFade();
      runTo(const Duration(seconds: 15));
      fade.step(timer.level, 80);
      timer.choose(SleepChoice.min30);
      expect(fade.step(timer.level, 40), 80);
    });
  });

  group('a volume change during the fade', () {
    test('becomes the new base and is scaled straight away', () {
      final fade = SleepFade()..step(0.5, 80);
      expect(fade.adjust(60, 0.5), 30);
      expect(fade.base, 60);
      expect(fade.step(0.25, 30), 15);
      expect(fade.end(), 60);
    });

    test('muting mid fade stays muted after it', () {
      final fade = SleepFade()..step(0.5, 80);
      expect(fade.adjust(0, 0.5), 0);
      expect(fade.end(), 0);
    });

    test('before the fade it is left alone', () {
      final fade = SleepFade();
      expect(fade.adjust(60, 1), 60);
      expect(fade.base, isNull);
      expect(fade.end(), isNull);
    });
  });

  group('opening a player', () {
    test('clears a deadline that ran out while nothing was playing', () {
      runTo(Duration.zero);
      timer.opened(live: false);
      expect(timer.choice, SleepChoice.off);
      expect(timer.left, isNull);
      expect(timer.expired, isFalse);
    });

    test('keeps a deadline still to come', () {
      runTo(const Duration(minutes: 5));
      timer.opened(live: false);
      expect(timer.choice, SleepChoice.min15);
      expect(timer.left, const Duration(minutes: 5));
    });

    test('a deadline that passes during a handoff still stops the next video', () {
      runTo(const Duration(seconds: 1));
      timer.handOff();
      pass(const Duration(seconds: 5));
      timer.opened(live: false);
      expect(timer.expired, isTrue);
    });

    test('a handoff only counts for the player it hands to', () {
      runTo(Duration.zero);
      timer.handOff();
      expect(timer.handingOff, isTrue);
      timer.opened(live: false);
      expect(timer.handingOff, isFalse);
      timer.opened(live: false);
      expect(timer.expired, isFalse);
      expect(timer.choice, SleepChoice.off);
    });

    test('live drops a leftover end of this video', () {
      timer.choose(SleepChoice.endOfVideo);
      timer.opened(live: true);
      expect(timer.choice, SleepChoice.off);
    });

    test('live keeps a countdown', () {
      timer.choose(SleepChoice.min30);
      timer.opened(live: true);
      expect(timer.choice, SleepChoice.min30);
    });
  });

  group('moving to the next episode', () {
    test('the deadline carries on, and the new player fades from its own volume', () {
      timer.choose(SleepChoice.min15);
      pass(const Duration(minutes: 14, seconds: 45));
      final outgoing = SleepFade()..step(timer.level, 60);
      expect(outgoing.base, 60);
      timer.handOff();
      timer.opened(live: false);
      expect(timer.choice, SleepChoice.min15);
      expect(timer.left, const Duration(seconds: 15));
      final incoming = SleepFade();
      expect(incoming.step(timer.level, 100), closeTo(50, 1e-9));
      expect(incoming.base, 100);
    });

    test('end of this video carries on to a next episode the viewer asked for', () {
      timer.choose(SleepChoice.endOfVideo);
      timer.handOff();
      timer.opened(live: false);
      expect(timer.choice, SleepChoice.endOfVideo);
      expect(timer.allowsAutoplay(true), isFalse);
    });
  });

  group('end of this video', () {
    const duration = Duration(minutes: 45);
    const nearEnd = Duration(minutes: 44, seconds: 50);

    bool countsDown(bool setting) => countdownEligible(
      visible: true,
      autoplay: timer.allowsAutoplay(setting),
      committed: false,
      playing: true,
      buffering: false,
      panel: false,
    );

    UpNextView view(bool setting) => upNextView(
      position: nearEnd,
      duration: duration,
      dismissed: false,
      forced: false,
      autoplay: timer.allowsAutoplay(setting),
      counted: const Duration(seconds: 3),
      resolving: false,
    );

    CompletionStep atEnd(bool setting) => onCompletion(
      stoppedEarly: false,
      visible: true,
      autoplay: timer.allowsAutoplay(setting),
      dismissed: false,
      panel: false,
    );

    test('without it, autoplay counts down and moves on', () {
      expect(view(true).countdown, isNotNull);
      expect(countsDown(true), isTrue);
      expect(atEnd(true), CompletionStep.now);
    });

    test('the autoplay setting still decides by itself', () {
      expect(timer.allowsAutoplay(false), isFalse);
      timer.choose(SleepChoice.min15);
      expect(timer.allowsAutoplay(true), isTrue);
      expect(timer.allowsAutoplay(false), isFalse);
    });

    test('blocks the countdown and autoplay, and the card still offers Next', () {
      timer.choose(SleepChoice.endOfVideo);
      expect(view(true).visible, isTrue);
      expect(view(true).countdown, isNull);
      expect(countsDown(true), isFalse);
      expect(atEnd(true), CompletionStep.no);
    });

    test('fires once at the end and keeps blocking until the next player opens', () {
      expect(timer.videoEnded(), isFalse, reason: 'nothing was asked for');
      timer.choose(SleepChoice.endOfVideo);
      expect(timer.videoEnded(), isTrue);
      expect(timer.videoEnded(), isFalse);
      expect(atEnd(true), CompletionStep.no);
      timer.opened(live: false);
      expect(timer.choice, SleepChoice.off);
      expect(atEnd(true), CompletionStep.now);
    });

    test('does not fire for a countdown', () {
      timer.choose(SleepChoice.min15);
      expect(timer.videoEnded(), isFalse);
    });

    test('choosing it again after it fired works again', () {
      timer.choose(SleepChoice.endOfVideo);
      timer.videoEnded();
      timer.choose(SleepChoice.endOfVideo);
      expect(timer.videoEnded(), isTrue);
    });
  });

  group('the row', () {
    tearDown(() => device.tv = false);

    Future<void> pumpRow(WidgetTester tester, {bool live = false, Size size = const Size(360, 640), double scale = 1}) async {
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: flickTheme(tv: device.tv),
        shortcuts: {...WidgetsApp.defaultShortcuts, ...tvShortcuts},
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: PlayerToolsPanel(rows: [
            SleepRow(timer: timer, live: live, onChanged: timer.choose),
          ])),
        ),
      ));
      await tester.tap(find.text('Sleep timer'));
      await tester.pump();
    }

    testWidgets('opens on Off, and a choice starts the time left, which keeps counting', (tester) async {
      await pumpRow(tester);
      expect(find.text('Stops · Off'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      await tester.tap(find.text('15 min'));
      await tester.pump();
      expect(timer.choice, SleepChoice.min15);
      expect(find.text('Stops · 15:00'), findsOneWidget);
      pass(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Stops · 14:59'), findsOneWidget);
    });

    testWidgets('shows the timer turning off by itself, as the player does at expiry', (tester) async {
      timer.choose(SleepChoice.min15);
      await pumpRow(tester);
      timer.choose(SleepChoice.off);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('15:00'), findsNothing);
      expect(find.text('Stops · Off'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
    });

    testWidgets('end of this video reads as such, and live does not offer it', (tester) async {
      timer.choose(SleepChoice.endOfVideo);
      await pumpRow(tester);
      expect(find.text('Stops · End of video'), findsOneWidget);
      expect(find.text('End of this video'), findsOneWidget);
      await pumpRow(tester, live: true);
      expect(find.text('End of this video'), findsNothing);
    });

    testWidgets('the selected choice is announced, and targets stay 48 dp', (tester) async {
      final handle = tester.ensureSemantics();
      timer.choose(SleepChoice.min30);
      await pumpRow(tester);
      expect(tester.getSemantics(find.text('30 min')),
          isSemantics(label: '30 min', isButton: true, isSelected: true, isEnabled: true, hasTapAction: true));
      expect(tester.getSemantics(find.text('60 min')),
          isSemantics(label: '60 min', isButton: true, isSelected: false, isEnabled: true, hasTapAction: true));
      for (final choice in SleepChoice.values) {
        final target = find.ancestor(of: find.text(choice.label).last, matching: find.byType(FocusFrame)).first;
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      }
      handle.dispose();
    });

    for (final (name, tv, size) in [
      ('a phone', false, const Size(360, 640)),
      ('a landscape phone', false, const Size(640, 360)),
      ('a TV', true, const Size(960, 540)),
    ]) {
      testWidgets('nothing clips on $name at 1.3x, with the longest values', (tester) async {
        device.tv = tv;
        timer.choose(SleepChoice.min90);
        await pumpRow(tester, size: size, scale: 1.3);
        expect(find.text('Stops · 1:30:00'), findsOneWidget);
        expect(tester.takeException(), isNull);
        timer.choose(SleepChoice.endOfVideo);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Stops · End of video'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the remote moves along the choices and Select picks one, keeping focus', (tester) async {
      device.tv = true;
      await pumpRow(tester, size: const Size(960, 540));
      // The frame's node: the InkWell inside it has a Focus of its own that can't take focus.
      FocusNode node(String text) => tester
          .widget<FocusableActionDetector>(find.ancestor(of: find.text(text), matching: find.byType(FocusableActionDetector)).first)
          .focusNode!;
      node('15 min').requestFocus();
      await tester.pump();
      expect(node('15 min').hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(node('30 min').hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(timer.choice, SleepChoice.min30);
      expect(node('30 min').hasPrimaryFocus, isTrue, reason: 'the slash appearing must not rebuild the button away');
    });
  });
}
