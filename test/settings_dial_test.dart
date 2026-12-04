import 'dart:ui' show SemanticsAction;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flick/addons.dart';
import 'package:flick/kit/dial.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/sources.dart' show LedgerSwitch, ToggleRow, UpdateRow, rowEdgeInset;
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

/// Whether the primary focus owner contains [target].
bool _focusOn(Finder target) {
  final owner = FocusManager.instance.primaryFocus!.context!;
  return find.descendant(of: find.byElementPredicate((e) => e == owner), matching: target).evaluate().isNotEmpty;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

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

    test('major ticks mark the stops and nothing else', () {
      expect([for (var tick = -90; tick < 90; tick++) if (dialMajorTick(tick, 4)) tick], [0, 12, 24, 36]);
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
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      final gesture = await tester.startGesture(tester.getCenter(find.byType(PageView)));
      await gesture.moveBy(const Offset(200, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();
      expect(pages.position.pixels, 0, reason: 'no overshoot while dragging past the start');
      await gesture.up();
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

    testWidgets('On and Off cross-fade with the thumb; reduced motion swaps them at once', (tester) async {
      for (final reduced in [false, true]) {
        await _pump(tester, reduced: reduced);
        await tester.tap(find.text('Autoplay next episode'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final row = find.ancestor(of: find.text('Autoplay next episode'), matching: find.byType(InkWell));
        expect(find.descendant(of: row, matching: find.text('On')), reduced ? findsNothing : findsOneWidget, reason: 'reduced: $reduced');
        expect(find.descendant(of: row, matching: find.text('Off')), findsOneWidget, reason: 'reduced: $reduced');
        await tester.pumpAndSettle();
        expect(find.descendant(of: row, matching: find.text('On')), findsNothing);
      }
    });

    testWidgets('the add form opens over time, or at once under reduced motion', (tester) async {
      for (final reduced in [false, true]) {
        await _pump(tester, reduced: reduced);
        tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(2);
        await tester.pumpAndSettle();
        double label() => tester.getTopLeft(find.text('Added by you')).dy;
        final closed = label();
        await tester.tap(find.byTooltip('Add a source'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final mid = label();
        await tester.pumpAndSettle();
        final open = label();
        expect(open, greaterThan(closed));
        if (reduced) {
          expect(mid, open, reason: 'reduced motion: open on the next frame');
        } else {
          expect(mid, allOf(greaterThan(closed), lessThan(open)), reason: 'the rows below move down with the form');
        }
      }
    });

    testWidgets('the dial sinks away for the keyboard, or goes at once under reduced motion', (tester) async {
      for (final reduced in [false, true]) {
        await _pump(tester, reduced: reduced);
        final full = tester.getSize(find.byType(SettingsDial)).height;
        // The test's Scaffold lifts the whole screen for the keyboard at once, so measure the dial's own space.
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        if (reduced) {
          expect(find.byType(SettingsDial), findsNothing);
        } else {
          final space = find.ancestor(of: find.byType(SettingsDial), matching: find.byType(AnimatedSize));
          expect(tester.getSize(space).height, allOf(greaterThan(0), lessThan(full)), reason: 'part way down');
        }
        await tester.pumpAndSettle();
        expect(find.byType(SettingsDial), findsNothing);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('rows pass behind the curve: above it a tap reaches the row, and the list still ends clear of the dial', (tester) async {
      await _pump(tester);
      tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(2);
      await tester.pumpAndSettle();
      final dial = tester.getRect(find.byType(SettingsDial));
      // Inside the strip's top, at the screen's edge: outside the rim's circle.
      final corner = Offset(4, dial.top + 8);
      final list = find.ancestor(of: find.byTooltip('Add a source'), matching: find.byType(Scrollable)).first;
      final position = tester.state<ScrollableState>(list).position;
      // Bring a row under the corner.
      final rows = find.byType(ToggleRow);
      final row = tester.getRect(rows.first);
      position.jumpTo(position.pixels + row.center.dy - corner.dy);
      await tester.pump();
      final under = rows.evaluate().map((e) => e.widget as ToggleRow).firstWhere((r) => tester.getRect(find.byWidget(r)).contains(corner));
      final before = addons.isEnabled(addons.all.firstWhere((a) => a.name == under.title));
      await tester.tapAt(corner);
      await tester.pumpAndSettle();
      expect(addons.isEnabled(addons.all.firstWhere((a) => a.name == under.title)), !before, reason: 'the row behind took the tap');
      expect(_page(tester), 2, reason: 'the dial did not');

      // The extent of rows not yet built is an estimate: jump again once they are, so the true end is reached.
      for (var i = 0; i < 3; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
      }
      expect(tester.getRect(rows.last).bottom, lessThanOrEqualTo(dial.top), reason: 'the last row ends above the dial');
    });

    testWidgets('inside the rim the dial still takes touches', (tester) async {
      await _pump(tester);
      final dial = tester.getRect(find.byType(SettingsDial));
      await tester.dragFrom(Offset(dial.center.dx, dial.top + 30), const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(_page(tester), 1);
    });

    testWidgets('under reduced motion auto-skip leaves on the next frame', (tester) async {
      await _pump(tester, reduced: true, prefs: {'autoSkip': true});
      await tester.tap(find.text('Skip intro button'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Auto-skip intros and recaps'), findsNothing);
    });

    testWidgets('auto-skip is indented 12 dp under its parent', (tester) async {
      await _pump(tester);
      expect(tester.getTopLeft(find.text('Auto-skip intros and recaps')).dx - tester.getTopLeft(find.text('Skip intro button')).dx,
        FlickTokens.railGap);
    });

    testWidgets('switches, chevrons and the stepper share one right edge, at the gutter', (tester) async {
      await _pump(tester);
      const edge = 360 - FlickTokens.pageGutter;
      final track = find.descendant(of: find.byType(LedgerSwitch), matching: find.byType(AnimatedContainer));
      expect(tester.getRect(track.first).right, edge, reason: 'switch');
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byIcon(Icons.chevron_right).first).right - rowEdgeInset, edge, reason: 'chevron point');
      final plus = find.ancestor(of: find.byIcon(Icons.add), matching: find.byType(Material)).first;
      expect(tester.getRect(plus).right, edge, reason: 'stepper');
      expect(tester.getRect(track.last).right, edge, reason: 'background switch');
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

    testWidgets('Playback fits 360×640 without scrolling; Language scrolls by no more than its Stereo and Subtitle options rows', (tester) async {
      await _pump(tester);
      final playback = find.ancestor(of: find.text('Autoplay previews'), matching: find.byType(Scrollable)).first;
      expect(tester.state<ScrollableState>(playback).position.maxScrollExtent, 0);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      // Stereo audio sits with Audio language, so Language scrolls a little at this size (the user's choice).
      final language = find.ancestor(of: find.text('Audio language'), matching: find.byType(Scrollable)).first;
      double row(String title) => tester.getSize(find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first).height;
      // Subtitle options joined later, behind one row (the user's choice).
      expect(tester.state<ScrollableState>(language).position.maxScrollExtent,
        lessThanOrEqualTo(row('Stereo audio') + row('Subtitle options')));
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
        // The Text's own height is clamped by its parent, so measure the natural height at the box's real width.
        // ponytail: uses the test font; real Manrope is not loaded in this file.
        final box = tester.getSize(find.ancestor(of: find.text('Sample subtitle'), matching: find.byType(Container)).first);
        expect(box.height, 104);
        final painter = TextPainter(
          text: TextSpan(text: 'Sample subtitle', style: sample.style),
          textAlign: TextAlign.center, textDirection: TextDirection.ltr, textScaler: TextScaler.noScaling,
        )..layout(maxWidth: box.width);
        expect(painter.height, lessThanOrEqualTo(104), reason: 'size $size must fit whole');
        painter.dispose();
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

    testWidgets('the labels within the strip are tabs for Switch Access; the one clipped off is not', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      pages.jumpToPage(1);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDial), findsOneWidget);
      expect(find.bySemanticsLabel('Playback, tab 1 of 4'), findsOneWidget);
      expect(find.bySemanticsLabel('Sources, tab 3 of 4'), findsOneWidget);
      expect(find.bySemanticsLabel('App, tab 4 of 4'), findsNothing);
      final language = tester.getSemantics(find.bySemanticsLabel('Language, tab 2 of 4'));
      expect(language.getSemanticsData().flagsCollection.isSelected.toBoolOrNull(), isTrue);
      final sources = tester.getSemantics(find.bySemanticsLabel('Sources, tab 3 of 4'));
      sources.owner!.performAction(sources.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(pages.page, 2);
      semantics.dispose();
    });

    testWidgets('the keyboard hides the dial and locks paging, and the draft survives', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add a source'));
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
      await tester.tap(find.byTooltip('Add a source'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'https://draft.example');
      await tester.pumpAndSettle();
      final list = find.ancestor(of: find.byTooltip('Add a source'), matching: find.byType(Scrollable)).first;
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

    testWidgets('going flat mid-drag ends the drag, so the panels settle on a stop', (tester) async {
      await _pump(tester);
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      final gesture = await tester.startGesture(tester.getCenter(find.byType(SettingsDial)));
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(pages.page, greaterThan(0));

      tester.view.physicalSize = const Size(640, 360);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsStops), findsOneWidget);
      expect(pages.page, pages.page!.roundToDouble());
      expect(pages.position.isScrollingNotifier.value, isFalse);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(pages.page, pages.page!.roundToDouble());
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 1.3× with TalkBack, a selected tab is revealed in the scrolling row', (tester) async {
      await _pump(tester, text: 1.3, talkBack: true);
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      for (final (page, stop) in const [(3, 'App'), (1, 'Language'), (2, 'Sources'), (0, 'Playback')]) {
        pages.jumpToPage(page);
        await tester.pumpAndSettle();
        final tab = tester.getRect(find.ancestor(of: find.text(stop), matching: find.byType(InkWell)));
        expect(tab.left, greaterThanOrEqualTo(0), reason: stop);
        expect(tab.right, lessThanOrEqualTo(360), reason: stop);
      }
    });

    testWidgets('a row that goes flat on a far stop opens with that tab revealed', (tester) async {
      await _pump(tester, text: 1.3);
      tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(3);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(360, 470);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.ancestor(of: find.text('App'), matching: find.byType(InkWell))).right, lessThanOrEqualTo(360));
    });
  });

  group('TV', () {
    testWidgets('D-pad: tabs change stop, Down enters, and panels never change stop', (tester) async {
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
      expect(tester.takeException(), isNull);
    });

    testWidgets('Up from the first row returns to the selected tab, on every stop', (tester) async {
      await _pump(tester, tv: true, size: const Size(960, 540));
      await _key(tester, LogicalKeyboardKey.tab);
      final stops = <String, Finder>{
        'Playback': find.text('Autoplay previews'),
        'Language': find.text('Audio language'),
        'Sources': find.byTooltip('Add a source'),
        'App': find.byType(UpdateRow),
      };
      for (final MapEntry(key: stop, value: panel) in stops.entries) {
        expect(_focusOn(find.text(stop)), isTrue, reason: stop);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_focusOn(find.text(stop)), isFalse, reason: '$stop: Down enters the panel');
        expect(panel.hitTestable(), findsOneWidget, reason: stop);
        if (stop == 'Sources') expect(_focusOn(find.byIcon(Icons.add)), isTrue, reason: 'Down enters the compact first action');
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(_focusOn(find.text(stop)), isTrue, reason: '$stop: the same tab has focus');
        expect(panel.hitTestable(), findsOneWidget, reason: '$stop: the same stop is selected');
        if (stop != 'App') await _key(tester, LogicalKeyboardKey.arrowRight);
      }
    });

    testWidgets('Up from a later row stays in the panel', (tester) async {
      await _pump(tester, tv: true, size: const Size(960, 540));
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusOn(find.text('Autoplay previews')), isTrue);
    });

    testWidgets('the size buttons: Left and Right move between them, OK steps, and the outer arrows stay', (tester) async {
      await _pump(tester, tv: true, size: const Size(960, 540));
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 5; i++) {
        // Audio language, Stereo audio, Subtitle language, Subtitle options, then the stepper.
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusOn(find.byIcon(Icons.remove)) || _focusOn(find.byIcon(Icons.add)), isTrue);

      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusOn(find.byIcon(Icons.add)), isTrue);
      await _key(tester, LogicalKeyboardKey.select);
      expect(settings.subtitleAppearance.size, 125);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusOn(find.byIcon(Icons.add)), isTrue, reason: 'Right on + stays');

      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusOn(find.byIcon(Icons.remove)), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusOn(find.byIcon(Icons.remove)), isTrue, reason: 'Left on − stays');
      await _key(tester, LogicalKeyboardKey.select);
      expect(settings.subtitleAppearance.size, 100);
      expect(settings.subtitleAppearance.background, isTrue, reason: 'OK did not reach Subtitle background');
    });

    testWidgets('the tab strip fits the width and does not scroll', (tester) async {
      await _pump(tester, tv: true, size: const Size(816, 540));
      final strip = find.descendant(of: find.byType(SettingsStops), matching: find.byType(Scrollable));
      expect(tester.state<ScrollableState>(strip).position.maxScrollExtent, 0);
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
      expect(find.byTooltip('Add a source').hitTestable(), findsNothing);
    });

    testWidgets('OK toggles the focused row', (tester) async {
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

  // Last: a loaded font stays loaded for every later test in this file.
  group('real Manrope', () {
    testWidgets('the dial holds to 1.6× with its labels whole, then goes flat', (tester) async {
      await tester.runAsync(() async {
        final font = FontLoader('Manrope');
        for (final weight in [400, 500, 600, 700, 800]) {
          font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
        }
        await font.load();
      });
      await _pump(tester, text: 1.6);
      expect(find.byType(SettingsStops), findsNothing);
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      for (final (page, labels) in const [(1, ['Playback', 'Language', 'Sources']), (2, ['Language', 'Sources', 'App'])]) {
        pages.jumpToPage(page);
        await tester.pumpAndSettle();
        final strip = tester.getRect(find.byType(SettingsDial));
        for (final label in labels) {
          final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
          final text = TextSelection(baseOffset: 0, extentOffset: label.length);
          expect(paragraph.getBoxesForSelection(text), hasLength(1), reason: '$label is on one line');
          final rect = tester.getRect(find.text(label));
          expect(rect.top, greaterThanOrEqualTo(strip.top), reason: label);
          expect(rect.bottom, lessThanOrEqualTo(strip.bottom), reason: label);
        }
      }
      expect(tester.takeException(), isNull);

      await _pump(tester, text: 1.7);
      expect(find.byType(SettingsStops), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
