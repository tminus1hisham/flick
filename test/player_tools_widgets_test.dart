import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flick/screens/player_tools.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';

Future<void> pump(WidgetTester tester, Widget child, {Size size = const Size(640, 360), double scale = 1, bool still = false}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: flickTheme(tv: device.tv),
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale), disableAnimations: still),
      child: Scaffold(body: child),
    ),
  ));
  await tester.pump();
}

Widget lock({required VoidCallback onUnlock, VoidCallback? onTouch, bool chipVisible = true}) =>
    LockOverlay(chipVisible: chipVisible, onTouch: onTouch ?? () {}, onUnlock: onUnlock);

void main() {
  tearDown(() => device.tv = false);

  for (final tv in [false, true]) {
    testWidgets('every row fits a landscape screen at 1.3x, tv: $tv', (tester) async {
      device.tv = tv;
      await pump(tester, PlayerToolsPanel(rows: [
        ToolRow(icon: Icons.fit_screen, label: 'Picture', child: ToolChoices<int>(
          label: 'Picture', options: const [(0, 'Fit'), (1, 'Fill'), (2, 'Stretch')], value: 1, onChanged: (_) {})),
        ToolRow(icon: Icons.bedtime_outlined, label: 'Sleep timer', value: '1:29:03', child: ToolChoices<int>(
          label: 'Sleep timer', options: const [(0, 'Off'), (15, '15 min'), (30, '30 min'), (60, '60 min'), (90, '90 min'), (-1, 'End of this video')], value: 0, onChanged: (_) {})),
        ToolRow(icon: Icons.graphic_eq, label: 'Audio sync', child: ToolStepper(
          status: '+0.20 s · later', earlierLabel: 'Earlier', laterLabel: 'Later', onEarlier: () {}, onLater: () {}, onReset: () {},
          error: 'Could not change audio sync.', onRetry: () {})),
        ToolRow(icon: Icons.format_list_numbered, label: 'Chapters', value: '12', onTap: () {}),
        ToolRow(icon: Icons.lock_outline, label: 'Lock screen', onTap: () {}),
      ]), scale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text('Player tools'), findsOneWidget);
    });
  }

  testWidgets('choices announce the selected one, and only a change reports', (tester) async {
    final handle = tester.ensureSemantics();
    final changes = <int>[];
    await pump(tester, ToolChoices<int>(label: 'Picture', options: const [(0, 'Fit'), (1, 'Fill')], value: 0, onChanged: changes.add));
    expect(tester.getSemantics(find.text('Fit')), isSemantics(label: 'Fit', isButton: true, isSelected: true, isEnabled: true, hasTapAction: true));
    expect(tester.getSemantics(find.text('Fill')), isSemantics(label: 'Fill', isButton: true, isSelected: false, isEnabled: true, hasTapAction: true));
    await tester.tap(find.text('Fit'));
    await tester.tap(find.text('Fill'));
    expect(changes, [1]);
    handle.dispose();
  });

  testWidgets('disabled choices and steps do nothing', (tester) async {
    await pump(tester, Column(children: [
      const ToolChoices<int>(label: 'Picture', options: [(0, 'Fit')], value: 0, onChanged: null),
      const ToolStepper(status: 'In sync', earlierLabel: 'Earlier', laterLabel: 'Later'),
    ]));
    await tester.tap(find.text('Earlier'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('every button keeps a 48 dp target', (tester) async {
    await pump(tester, ToolStepper(status: 'In sync', earlierLabel: 'Earlier', laterLabel: 'Later', onEarlier: () {}, onLater: () {}, onReset: () {}));
    for (final label in ['Earlier', 'Later', 'Reset']) {
      expect(tester.getSize(find.ancestor(of: find.text(label), matching: find.byType(Container)).first).height, greaterThanOrEqualTo(48));
    }
  });

  group('LockOverlay', () {
    Finder chip() => find.text('Hold to unlock');

    testWidgets('holding for the full time unlocks once', (tester) async {
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++));
      final gesture = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(unlockHold - const Duration(milliseconds: 50));
      expect(unlocks, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(unlocks, 1);
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
      expect(unlocks, 1);
    });

    testWidgets('an early release never unlocks', (tester) async {
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++));
      final gesture = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
      expect(unlocks, 0);
    });

    testWidgets('sliding off the chip cancels the hold', (tester) async {
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++));
      final gesture = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(-300, 0));
      await tester.pump(const Duration(seconds: 2));
      expect(unlocks, 0);
      await gesture.up();
    });

    testWidgets('a second finger does not restart the hold', (tester) async {
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++));
      final first = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final second = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump(const Duration(milliseconds: 350));
      expect(unlocks, 1);
      await first.up();
      await second.up();
    });

    testWidgets('touches never reach what is underneath and report to the player', (tester) async {
      var below = 0, touches = 0;
      await pump(tester, Stack(children: [
        Positioned.fill(child: TextButton(onPressed: () => below++, child: const Text('Under'))),
        Positioned.fill(child: lock(onUnlock: () {}, onTouch: () => touches++, chipVisible: false)),
      ]));
      await tester.tapAt(const Offset(320, 180));
      await tester.pump();
      expect(below, 0);
      expect(touches, 1);
    });

    testWidgets('a hidden chip cannot be held', (tester) async {
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++, chipVisible: false));
      final gesture = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(unlocks, 0);
      await gesture.up();
    });

    testWidgets('hiding the chip mid-hold cancels it', (tester) async {
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++));
      final gesture = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await pump(tester, lock(onUnlock: () => unlocks++, chipVisible: false));
      await tester.pump(const Duration(seconds: 2));
      expect(unlocks, 0);
      await gesture.up();
    });

    testWidgets('a screen reader unlocks with one activation, even while the chip is hidden', (tester) async {
      final handle = tester.ensureSemantics();
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++, chipVisible: false));
      tester.semantics.tap(find.semantics.byLabel('Unlock screen'));
      await tester.pump();
      expect(unlocks, 1);
      handle.dispose();
    });

    testWidgets('reduced motion has no fill and tells the viewer to keep holding', (tester) async {
      var unlocks = 0;
      await pump(tester, lock(onUnlock: () => unlocks++), still: true);
      Finder fill() => find.descendant(of: find.byType(LockOverlay), matching: find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == FlickTokens.accent));
      expect(fill(), findsNothing);
      final gesture = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Keep holding'), findsOneWidget);
      expect(fill(), findsNothing);
      await tester.pump(unlockHold);
      expect(unlocks, 1);
      await gesture.up();
    });

    testWidgets('with motion, the fill is present while holding', (tester) async {
      await pump(tester, lock(onUnlock: () {}));
      final gesture = await tester.startGesture(tester.getCenter(chip()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final scale = tester.widget<Transform>(find.descendant(of: find.byType(LockOverlay), matching: find.byType(Transform)).first);
      expect(scale.transform.getRow(0).x, closeTo(0.5, 0.05));
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('GestureHud', () {
    AnimatedOpacity fade(WidgetTester tester) => tester.widget(find.byType(AnimatedOpacity));

    testWidgets('sits on its own side, takes no touches and is silent', (tester) async {
      final handle = tester.ensureSemantics();
      for (final (kind, left) in [(GestureKind.brightness, true), (GestureKind.volume, false)]) {
        await pump(tester, GestureHud(kind: kind, level: 0.5, visible: true));
        final x = tester.getCenter(find.byType(Icon)).dx;
        expect(x < 320, left);
      }
      expect(find.descendant(of: find.byType(GestureHud), matching: find.byType(IgnorePointer)), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('.+')), findsNothing);
      handle.dispose();
    });

    testWidgets('appears at once and fades only on the way out', (tester) async {
      await pump(tester, const GestureHud(kind: GestureKind.volume, level: 0.5, visible: true));
      expect(fade(tester).duration, Duration.zero);
      await pump(tester, const GestureHud(kind: GestureKind.volume, level: 0.5, visible: false));
      expect(fade(tester).duration, FlickTokens.stateDuration);
    });

    testWidgets('reduced motion drops the fade', (tester) async {
      await pump(tester, const GestureHud(kind: GestureKind.volume, level: 0.5, visible: false), still: true);
      expect(fade(tester).duration, Duration.zero);
    });

    testWidgets('levels beyond the range are clamped', (tester) async {
      await pump(tester, const GestureHud(kind: GestureKind.volume, level: 3, visible: true));
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.volume_up), findsOneWidget);
      await pump(tester, const GestureHud(kind: GestureKind.volume, level: -1, visible: true));
      expect(find.byIcon(Icons.volume_off), findsOneWidget);
    });
  });

  testWidgets('chapter tile marks the current one and wraps a long title', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await pump(tester, ChapterTile(title: 'A very long chapter title that keeps going and going and going past the width of a phone', time: '12:03', current: true, onTap: () => taps++), scale: 1.3);
    expect(tester.takeException(), isNull);
    expect(tester.getSemantics(find.text('12:03')), isSemantics(isSelected: true, isButton: true, label: 'A very long chapter title that keeps going and going and going past the width of a phone, 12:03', hasTapAction: true));
    await tester.tap(find.byType(ChapterTile));
    expect(taps, 1);
    handle.dispose();
  });
}
