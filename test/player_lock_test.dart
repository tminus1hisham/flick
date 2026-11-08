import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flick/screens/lock_layer.dart';
import 'package:flick/screens/player_tools.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/touch_lock.dart';

void main() {
  late TouchLock lock;

  /// Ends the chip's timer before the test binding checks for pending ones.
  void lockTest(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) async {
    await body(tester);
    lock.unlock();
    await tester.pump();
  });

  group('lockShown', () {
    test('only while locked and outside picture-in-picture', () {
      expect(lockShown(locked: true, pip: false), isTrue);
      expect(lockShown(locked: false, pip: false), isFalse);
      expect(lockShown(locked: true, pip: true), isFalse);
      expect(lockShown(locked: false, pip: true), isFalse);
    });
  });

  group('TouchLock', () {
    setUp(() => lock = TouchLock());

    lockTest('locking shows the chip for three seconds, then hides it', (tester) async {
      lock.lock();
      expect(lock.locked, isTrue);
      expect(lock.chipVisible, isTrue);
      await tester.pump(TouchLock.chipTime - const Duration(milliseconds: 1));
      expect(lock.chipVisible, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(lock.chipVisible, isFalse);
      expect(lock.locked, isTrue, reason: 'the chip hides, the lock stays');
    });

    lockTest('a touch brings the chip back and restarts its time', (tester) async {
      lock.lock();
      await tester.pump(TouchLock.chipTime);
      lock.touch();
      expect(lock.chipVisible, isTrue);
      await tester.pump(const Duration(seconds: 2));
      lock.touch();
      await tester.pump(const Duration(seconds: 2));
      expect(lock.chipVisible, isTrue, reason: 'a held chip must not time out from the earlier touch');
      await tester.pump(const Duration(seconds: 1));
      expect(lock.chipVisible, isFalse);
    });

    lockTest('unlocking ends the chip and its timer', (tester) async {
      lock.lock();
      lock.unlock();
      expect(lock.locked, isFalse);
      expect(lock.chipVisible, isFalse);
      var notified = 0;
      lock.addListener(() => notified++);
      await tester.pump(TouchLock.chipTime);
      expect(notified, 0);
    });

    lockTest('a touch while unlocked does nothing', (tester) async {
      lock.touch();
      expect(lock.chipVisible, isFalse);
      await tester.pump(TouchLock.chipTime);
    });

    test('Back is held only while locked, and frees in the same tick as unlock', () {
      expect(lock.canPop.value, isTrue);
      expect(lock.holdsBack, isFalse);
      lock.lock();
      expect(lock.canPop.value, isFalse);
      expect(lock.holdsBack, isTrue);
      // A failure unlocks and exits fullscreen with no frame in between.
      lock.unlock();
      expect(lock.canPop.value, isTrue);
      expect(lock.holdsBack, isFalse);
    });

    test("the app's own exit passes the guard and the lock stays on afterwards", () async {
      lock.lock();
      bool? during;
      bool? heldDuring;
      await lock.leave(() async {
        during = lock.canPop.value;
        heldDuring = lock.holdsBack;
      });
      expect(during, isTrue, reason: 'media_kit exits through maybePop, or Up Next never leaves fullscreen');
      expect(heldDuring, isFalse, reason: 'the page presentation has to be restored on a real exit');
      expect(lock.locked, isTrue, reason: 'it survives the next-episode handoff');
      expect(lock.canPop.value, isFalse);
    });

    test('a failed exit still restores the guard', () async {
      lock.lock();
      await expectLater(lock.leave(() async => throw StateError('no route')), throwsStateError);
      expect(lock.canPop.value, isFalse);
    });
  });

  group('TouchLockLayer', () {
    const size = Size(640, 360);
    late int presses;
    final chip = find.text('Hold to unlock');

    setUp(() {
      lock = TouchLock();
      presses = 0;
    });

    /// A button with the layer over it, last in its Stack, as in the player.
    Widget page({bool pip = false}) => Scaffold(
      body: Stack(children: [
        Positioned.fill(child: TextButton(onPressed: () => presses++, child: const Text('Under'))),
        Positioned.fill(child: TouchLockLayer(lock: lock, pip: pip)),
      ]),
    );

    Future<GlobalKey<NavigatorState>> pump(WidgetTester tester, {bool pip = false, bool still = false}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        theme: flickTheme(tv: device.tv),
        builder: (_, child) => MediaQuery(data: MediaQueryData(size: size, disableAnimations: still), child: child!),
        home: const Scaffold(body: Text('Below')),
      ));
      navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => page(pip: pip)));
      await tester.pumpAndSettle();
      return navigator;
    }

    /// Past the chip's first showing, so it is hidden.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump(TouchLock.chipTime);
      await tester.pump(const Duration(milliseconds: 300));
    }

    lockTest('unlocked, it lets every touch through and Back works', (tester) async {
      final navigator = await pump(tester);
      await tester.tap(find.text('Under'));
      expect(presses, 1);
      expect(chip, findsNothing);
      await navigator.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Below'), findsOneWidget);
    });

    lockTest("locked, touches can't reach the button and bring the chip back", (tester) async {
      await pump(tester);
      lock.lock();
      await tester.pump();
      await settle(tester);
      expect(lock.chipVisible, isFalse);
      await tester.tap(find.text('Under'), warnIfMissed: false);
      await tester.pump();
      expect(presses, 0);
      expect(lock.chipVisible, isTrue);
    });

    lockTest('holding the chip for 800 ms unlocks and frees the page', (tester) async {
      await pump(tester);
      lock.lock();
      await tester.pump();
      final gesture = await tester.startGesture(tester.getCenter(chip));
      await tester.pump(); // The hold's clock starts on its first frame.
      await tester.pump(unlockHold - const Duration(milliseconds: 50));
      expect(lock.locked, isTrue);
      await tester.pump(const Duration(milliseconds: 100));
      expect(lock.locked, isFalse);
      await tester.pump();
      expect(chip, findsNothing);
      await gesture.up();
      await tester.pump();
      expect(presses, 0, reason: 'lifting the holding finger must not press what was underneath');
      await tester.tap(find.text('Under'));
      expect(presses, 1);
    });

    lockTest('an early release stays locked', (tester) async {
      await pump(tester);
      lock.lock();
      await tester.pump();
      final gesture = await tester.startGesture(tester.getCenter(chip));
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
      expect(lock.locked, isTrue);
      expect(presses, 0);
    });

    lockTest('a screen reader unlocks with one activation', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      lock.lock();
      await tester.pump();
      await settle(tester);
      tester.semantics.tap(find.semantics.byLabel('Unlock screen'));
      await tester.pump();
      expect(lock.locked, isFalse);
      handle.dispose();
    });

    lockTest('a screen reader finds only the unlock action while locked', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      expect(find.semantics.byLabel('Under'), findsOne);
      lock.lock();
      await tester.pump();
      expect(find.semantics.byLabel('Under'), findsNothing);
      expect(find.semantics.byLabel('Unlock screen'), findsOne);
      handle.dispose();
    });

    lockTest('reduced motion has no fill growth and still unlocks', (tester) async {
      await pump(tester, still: true);
      lock.lock();
      await tester.pump();
      Finder fill() => find.byWidgetPredicate((w) => w is ColoredBox && w.color == FlickTokens.accent);
      final gesture = await tester.startGesture(tester.getCenter(chip));
      await tester.pump(); // The hold's clock starts on its first frame.
      await tester.pump(const Duration(milliseconds: 100));
      expect(fill(), findsNothing);
      expect(find.text('Keep holding'), findsOneWidget);
      await tester.pump(unlockHold);
      expect(lock.locked, isFalse);
      await gesture.up();
    });

    lockTest('Back stays on the page and shows the chip', (tester) async {
      final navigator = await pump(tester);
      lock.lock();
      await tester.pump();
      await settle(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Under'), findsOneWidget);
      expect(lock.chipVisible, isTrue);
      lock.unlock();
      await navigator.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Below'), findsOneWidget);
    });

    lockTest('unlock and exit in the same tick is not refused', (tester) async {
      final navigator = await pump(tester);
      lock.lock();
      await tester.pump();
      // A playback failure in fullscreen: no frame between the two.
      lock.unlock();
      await navigator.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Below'), findsOneWidget);
    });

    group('fullscreen route', () {
      /// media_kit's route: a layer of its own, and a PopScope that calls
      /// onExitFullscreen whether or not the pop went through.
      Future<List<bool>> enter(WidgetTester tester, GlobalKey<NavigatorState> navigator) async {
        final held = <bool>[];
        navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => PopScope(
          onPopInvokedWithResult: (_, _) => held.add(lock.holdsBack),
          child: Scaffold(body: Stack(children: [
            const Positioned.fill(child: Text('Fullscreen')),
            Positioned.fill(child: TouchLockLayer(lock: lock)),
          ])),
        )));
        await tester.pumpAndSettle();
        return held;
      }

      lockTest('Back is refused in the route too, and says nothing is leaving', (tester) async {
        final navigator = await pump(tester);
        final held = await enter(tester, navigator);
        lock.lock();
        await tester.pump();
        await settle(tester);
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.text('Fullscreen'), findsOneWidget);
        expect(lock.chipVisible, isTrue);
        expect(held, [true], reason: 'the player must not restore page presentation here');
      });

      lockTest("the app's own exit leaves the route, still locked, the page's layer taking over", (tester) async {
        final navigator = await pump(tester);
        final held = await enter(tester, navigator);
        lock.lock();
        await tester.pump();
        await lock.leave(() => navigator.currentState!.maybePop());
        await tester.pumpAndSettle();
        expect(find.text('Fullscreen'), findsNothing);
        expect(held, [false]);
        expect(lock.locked, isTrue);
        await tester.tap(find.text('Under'), warnIfMissed: false);
        await tester.pump();
        expect(presses, 0);
      });
    });

    lockTest('hidden in picture-in-picture, touches pass; the lock itself stays', (tester) async {
      await pump(tester, pip: true);
      lock.lock();
      await tester.pump();
      expect(chip, findsNothing);
      await tester.tap(find.text('Under'));
      expect(presses, 1);
      expect(lock.locked, isTrue);
    });

    lockTest('moving to a new screen keeps the lock on the new layer', (tester) async {
      final navigator = await pump(tester);
      lock.lock();
      await tester.pump();
      // The next episode replaces the screen and shares the same lock.
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => page()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Under'), warnIfMissed: false);
      await tester.pump();
      expect(presses, 0);
      expect(lock.locked, isTrue);
    });
  });
}
