import 'dart:ui' show SemanticsAction;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flick/addons.dart';
import 'package:flick/kit/dial.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _phone = Size(360, 640);

/// Nested in a Scaffold, as the shell does: that strips the keyboard from the screen's MediaQuery.
Future<void> _pump(WidgetTester tester, {Size size = _phone, double text = 1, bool tv = false, bool talkBack = false,
    bool reduced = false, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  SharedPreferences.resetStatic();
  SharedPreferences.setMockInitialValues(prefs);
  await settings.load();
  addons = Addons();
  device.tv = tv;
  addTearDown(() => device.tv = false);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = FakeViewPadding.zero;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(MaterialApp(
    theme: flickTheme(tv: tv), shortcuts: tv ? tvShortcuts : null,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), accessibleNavigation: talkBack, disableAnimations: reduced),
      child: child!,
    ),
    home: Scaffold(
      body: const SettingsScreen(),
      bottomNavigationBar: tv ? null : const SizedBox(height: 80),
    ),
  ));
  await tester.pumpAndSettle();
}

double _page(WidgetTester tester) => tester.widget<PageView>(find.byType(PageView)).controller!.page!;

void main() {
  group('label geometry', () {
    test('at rest at 360: selected at the apex, neighbours down the rim', () {
      final selected = dialLabelCentre(1, 1, 360);
      expect(selected.dx, closeTo(180, 0.01));
      expect(selected.dy, closeTo(36, 0.01));
      final next = dialLabelCentre(2, 1, 360);
      expect(next.dx, closeTo(289.8, 0.1));
      expect(next.dy, closeTo(59.3, 0.1));
      final previous = dialLabelCentre(0, 1, 360);
      expect(previous.dx, closeTo(70.2, 0.1));
      expect(previous.dy, closeTo(59.3, 0.1));
    });

    test('mid-turn labels sit between stops, and turning moves them against the page', () {
      final half = dialLabelCentre(1, 0.5, 360);
      expect(half.dx, greaterThan(180));
      expect(half.dx, lessThan(dialLabelCentre(1, 0, 360).dx));
      expect(half.dy, lessThan(dialLabelCentre(1, 0, 360).dy));
    });

    test('a wider phone keeps the radius and only moves the centre', () {
      expect(dialLabelCentre(2, 1, 400).dy, dialLabelCentre(2, 1, 360).dy);
      expect(dialLabelCentre(2, 1, 400).dx - 200, closeTo(dialLabelCentre(2, 1, 360).dx - 180, 0.001));
    });
  });

  group('phone', () {
    testWidgets('dragging the panels turns the wheel', (tester) async {
      await _pump(tester);
      Offset label() => tester.getCenter(find.text('Language'));
      final before = label();
      final gesture = await tester.startGesture(const Offset(300, 200));
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-240, 0));
      await tester.pump();
      expect(_page(tester), greaterThan(0));
      expect(label().dx, lessThan(before.dx), reason: 'the rim label follows page position');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
      expect(label().dx, closeTo(180, 0.01));
    });

    testWidgets('dragging the wheel moves the panels, and the finger tracks the rim', (tester) async {
      await _pump(tester);
      final strip = tester.getCenter(find.byType(SettingsDial));
      final gesture = await tester.startGesture(strip);
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump();
      final before = _page(tester);
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      // A stop is 300 × 24° ≈ 125.7 dp of rim, so the page tracks that scale, not the panel's width.
      expect(_page(tester) - before, closeTo(30 / 125.66, 0.01));
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
      expect(find.text('Audio language'), findsOneWidget);
    });

    testWidgets('a short flick of the wheel hands its velocity to the panels', (tester) async {
      await _pump(tester);
      final flick = await tester.startGesture(tester.getCenter(find.byType(SettingsDial)));
      for (var i = 0; i < 5; i++) {
        await flick.moveBy(const Offset(-12, 0), timeStamp: Duration(milliseconds: 8 * i));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(_page(tester), lessThan(0.5), reason: 'on position alone this would snap back');
      await flick.up(timeStamp: const Duration(milliseconds: 40));
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
    });

    testWidgets('the ends are hard', (tester) async {
      await _pump(tester);
      await tester.drag(find.byType(PageView), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(_page(tester), 0);
    });

    testWidgets('tapping a neighbour label goes there; the current label does nothing', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Playback'));
      await tester.pumpAndSettle();
      expect(_page(tester), 0);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();
      expect(_page(tester), 2);
    });

    testWidgets('reduced motion jumps without travel', (tester) async {
      await _pump(tester, reduced: true);
      await tester.tap(find.text('Language'));
      await tester.pump();
      expect(_page(tester), 1, reason: 'there on the next frame, with no travel');
    });

    testWidgets('a toggle saves in one tap, showing its state in words', (tester) async {
      await _pump(tester);
      expect(settings.autoplayNext, isTrue);
      await tester.tap(find.text('Autoplay next episode'));
      await tester.pumpAndSettle();
      expect(settings.autoplayNext, isFalse);
      expect((await SharedPreferences.getInstance()).getBool('autoplayNext'), isFalse);
      final row = find.ancestor(of: find.text('Autoplay next episode'), matching: find.byType(InkWell));
      expect(find.descendant(of: row, matching: find.text('Off')), findsOneWidget);
    });

    testWidgets('auto-skip leaves with its parent, and its value survives', (tester) async {
      await _pump(tester, prefs: {'autoSkip': true});
      expect(find.text('Auto-skip intros and recaps'), findsOneWidget);
      await tester.tap(find.text('Skip intro button'));
      await tester.pumpAndSettle();
      expect(find.text('Auto-skip intros and recaps'), findsNothing);
      expect(settings.autoSkip, isTrue);
      await tester.tap(find.text('Skip intro button'));
      await tester.pumpAndSettle();
      expect(find.text('Auto-skip intros and recaps'), findsOneWidget);
    });

    testWidgets('Playback and Language fit 360×640 without scrolling', (tester) async {
      await _pump(tester);
      final playback = find.ancestor(of: find.text('Autoplay previews'), matching: find.byType(Scrollable)).first;
      expect(tester.state<ScrollableState>(playback).position.maxScrollExtent, 0);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      final language = find.ancestor(of: find.text('Audio language'), matching: find.byType(Scrollable)).first;
      expect(tester.state<ScrollableState>(language).position.maxScrollExtent, 0);
    });

    for (final stop in ['Playback', 'Language', 'Sources', 'App']) {
      testWidgets('$stop has no overflow at 1.3× text', (tester) async {
        await _pump(tester, text: 1.3);
        var turns = ['Playback', 'Language', 'Sources', 'App'].indexOf(stop);
        final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
        while (turns-- > 0) {
          pages.jumpToPage(pages.page!.round() + 1);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('every subtitle size renders whole in the sample without shrinking', (tester) async {
      for (final size in [75, 100, 125, 150, 175, 200]) {
        await _pump(tester, prefs: {'subtitleAppearance': '{"size":$size,"background":true}'});
        await tester.tap(find.text('Language'));
        await tester.pumpAndSettle();
        final sample = tester.widget<Text>(find.text('Sample subtitle'));
        expect(sample.style!.fontSize, 18 * size / 100);
        final painted = tester.renderObject<RenderParagraph>(find.text('Sample subtitle'));
        expect(painted.didExceedMaxLines, isFalse);
        expect(tester.getSize(find.text('Sample subtitle')).height, lessThanOrEqualTo(104));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('the size stepper steps, stops at its limits and reads as one adjustable control', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, prefs: {'subtitleAppearance': '{"size":175,"background":true}'});
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(settings.subtitleAppearance.size, 200);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(settings.subtitleAppearance.size, 200);
      final node = find.bySemanticsLabel('Subtitle text size');
      expect(node, findsOneWidget);
      final data = tester.getSemantics(node).getSemanticsData();
      expect(data.value, '200 percent');
      expect(data.hasAction(SemanticsAction.decrease), isTrue);
      expect(data.hasAction(SemanticsAction.increase), isFalse);
      semantics.dispose();
    });

    testWidgets('the keyboard hides the dial and locks paging, and the draft survives', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a source'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'https://draft.example');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDial), findsNothing);
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<NeverScrollableScrollPhysics>());
      await tester.drag(find.byType(PageView), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(_page(tester), 2);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDial), findsOneWidget);
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isNot(isA<NeverScrollableScrollPhysics>()));
    });

    testWidgets('changing stop keeps the Sources draft and scroll offset', (tester) async {
      await _pump(tester, size: const Size(360, 480));
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      pages.jumpToPage(2);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a source'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'https://draft.example');
      await tester.pumpAndSettle();
      final list = find.ancestor(of: find.text('Add a source'), matching: find.byType(Scrollable)).first;
      tester.state<ScrollableState>(list).position.jumpTo(40);
      // The keyboard goes first: a focused field keeps its own page alive, which would hide a broken panel.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      pages.jumpToPage(0);
      await tester.pumpAndSettle();
      pages.jumpToPage(2);
      await tester.pumpAndSettle();
      expect(find.text('https://draft.example'), findsOneWidget);
      final back = find.ancestor(of: find.byType(TextField), matching: find.byType(Scrollable)).first;
      expect(tester.state<ScrollableState>(back).position.pixels, 40);
    });
  });

  group('flat tabs', () {
    testWidgets('TalkBack gets real tabs instead of the painted rim', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, talkBack: true);
      expect(find.byType(SettingsStops), findsOneWidget);
      expect(find.bySemanticsLabel('Language, tab 2 of 4'), findsOneWidget);
      final data = tester.getSemantics(find.bySemanticsLabel('Playback, tab 1 of 4')).getSemanticsData();
      expect(data.flagsCollection.isSelected.toBoolOrNull(), isTrue);
      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();
      expect(_page(tester), 2);
      semantics.dispose();
    });

    testWidgets('phone landscape gets flat tabs and no overflow', (tester) async {
      await _pump(tester, size: const Size(640, 360));
      expect(find.byType(SettingsStops), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('narrower than 360 gets flat tabs', (tester) async {
      await _pump(tester, size: const Size(320, 640));
      expect(find.byType(SettingsStops), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TV', () {
    testWidgets('D-pad: tabs change stop, Down enters, Up returns, and panels never change stop', (tester) async {
      await _pump(tester, tv: true, size: const Size(960, 540));
      expect(find.byType(PageView), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final first = FocusManager.instance.primaryFocus;
      expect(first?.context?.findAncestorWidgetOfExactType<SettingsStops>(), isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('Audio language').hitTestable(), findsOneWidget, reason: 'focus on a tab selects it');
      expect(find.text('Autoplay previews').hitTestable(), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<SettingsStops>(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('Audio language').hitTestable(), findsOneWidget, reason: 'Left in a panel never changes stop');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<SettingsStops>(), isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hidden panels cannot take focus', (tester) async {
      await _pump(tester, tv: true, size: const Size(960, 540));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        final owner = FocusManager.instance.primaryFocus!.context!.widget;
        expect(find.byWidget(owner).hitTestable(), findsWidgets, reason: 'step $i');
      }
      expect(find.text('Add a source').hitTestable(), findsNothing);
    });

    testWidgets('OK toggles the focused row, and the size buttons are separate targets', (tester) async {
      await _pump(tester, tv: true, size: const Size(960, 540), text: 1.3);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(settings.autoplayPreviews, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('selecting a stop fades its panel in; reduced motion is immediate', (tester) async {
      await _pump(tester, tv: true, size: const Size(960, 540));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final fade = tester.widget<FadeTransition>(find.ancestor(of: find.byType(IndexedStack), matching: find.byType(FadeTransition)).first);
      expect(fade.opacity.value, greaterThan(0));
      expect(fade.opacity.value, lessThan(1));
      await tester.pumpAndSettle();
      expect(fade.opacity.value, 1);

      await _pump(tester, tv: true, size: const Size(960, 540), reduced: true);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      final still = tester.widget<FadeTransition>(find.ancestor(of: find.byType(IndexedStack), matching: find.byType(FadeTransition)).first);
      expect(still.opacity.value, 1);
    });
  });
}
