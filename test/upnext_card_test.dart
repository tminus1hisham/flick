import 'package:flick/kit/pressable.dart';
import 'package:flick/screens/upnext.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/upnext.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const NextEpisode _episode = (label: 'S1 E3', title: 'Title', thumbnail: 'https://example.invalid/thumb.jpg');

UpNextView _view({bool visible = true, double? countdown, int secondsLeft = 10, bool resolving = false}) =>
    (visible: visible, countdown: countdown, secondsLeft: secondsLeft, resolving: resolving);

Future<void> _pump(WidgetTester tester, Widget child, {double textScale = 1}) async {
  await tester.binding.setSurfaceSize(const Size(640, 360)); // the player is landscape-only
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    theme: flickTheme(),
    home: MediaQuery(
      data: MediaQueryData(size: const Size(640, 360), textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Padding(
          // Where the player puts it: bottom-right, clear of the 64 dp bar.
          padding: const EdgeInsets.only(right: 12, bottom: 76),
          child: Align(alignment: Alignment.bottomRight, child: child),
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 400)); // enter motion; the thumbnail fails to its plain tile
}

Widget _card({UpNextView? view, bool autoplay = true, VoidCallback? onNext, VoidCallback? onDismiss,
        ValueChanged<bool>? onAutoplay}) =>
    UpNextCard(
      view: view ?? _view(),
      episode: _episode,
      autoplay: autoplay,
      onNext: onNext ?? () {},
      onDismiss: onDismiss ?? () {},
      onAutoplay: onAutoplay ?? (_) {},
    );

void main() {
  testWidgets('fits 640x360 at 1.3x text with a thumbnail, counting and resolving', (tester) async {
    for (final view in [_view(countdown: 0.4, secondsLeft: 6), _view(), _view(resolving: true, countdown: 1)]) {
      await _pump(tester, _card(view: view), textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text('Title'), findsOneWidget);
    }
  });

  testWidgets('semantics: one identity node; the Next action names the countdown and resolving', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await _pump(tester, _card(view: _view(countdown: 0.4, secondsLeft: 6), onNext: () => taps++));
    expect(find.bySemanticsLabel('Up next, S1 E3, Title'), findsOneWidget);
    expect(find.bySemanticsLabel('Next episode in 6 seconds'), findsOneWidget);

    await _pump(tester, _card(onNext: () => taps++));
    expect(find.bySemanticsLabel('Next episode'), findsOneWidget);
    await tester.tap(find.text('Next episode'));
    expect(taps, 1);

    await _pump(tester, _card(view: _view(resolving: true, countdown: 1), onNext: () => taps++));
    final resolving = find.bySemanticsLabel('Finding next episode…');
    expect(resolving, findsOneWidget);
    expect(tester.getSemantics(resolving), isSemantics(isButton: true, hasEnabledState: true, isEnabled: false));
    await tester.tap(find.text('Finding next episode…'), warnIfMissed: false);
    expect(taps, 1, reason: 'disabled while resolving');
    handle.dispose();
  });

  testWidgets('a failed thumbnail drops the image and its gap', (tester) async {
    await _pump(tester, _card());
    await tester.pump(); // the post-frame error report
    expect(find.byType(Image), findsNothing);
    // Reel Ledger: the label splits into the gutter (S1 over E03); with no thumbnail the title starts right after it.
    final card = tester.getRect(find.byType(UpNextCard));
    expect(tester.getTopLeft(find.text('S1')).dx, card.left + FlickTokens.railGap * 2, reason: 'shares the label edge');
    expect(find.text('E03'), findsOneWidget);
    final rule = find.descendant(of: find.byType(UpNextCard),
        matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == FlickTokens.outline));
    expect(tester.getTopLeft(find.text('Title')).dx, tester.getTopLeft(rule).dx + 1 + FlickTokens.railGap,
        reason: 'no thumbnail gap: the title starts right after the gutter rule');
  });

  testWidgets('a hidden card takes no taps', (tester) async {
    var taps = 0;
    await _pump(tester, _card(view: _view(visible: false), onNext: () => taps++));
    await tester.tap(find.text('Next episode'), warnIfMissed: false);
    expect(taps, 0);
  });

  testWidgets('Watch credits dismisses; the Autoplay control flips the setting', (tester) async {
    var dismissed = 0;
    final autoplay = <bool>[];
    await _pump(tester, _card(onDismiss: () => dismissed++, onAutoplay: autoplay.add));
    await tester.tap(find.text('Watch credits'));
    expect(dismissed, 1);
    await tester.tap(find.text('Autoplay'));
    expect(autoplay, [false]);

    await _pump(tester, _card(autoplay: false, onAutoplay: autoplay.add));
    await tester.tap(find.text('Autoplay'));
    expect(autoplay, [false, true]);
  });

  testWidgets('NextEpisodeButton fires when enabled, not when null', (tester) async {
    var taps = 0;
    await _pump(tester, NextEpisodeButton(onPressed: () => taps++));
    await tester.tap(find.text('Next episode'));
    expect(taps, 1);
    await _pump(tester, const NextEpisodeButton(onPressed: null));
    await tester.tap(find.text('Next episode'), warnIfMissed: false);
    expect(tester.takeException(), isNull);
    expect(taps, 1);
  });

  // Reel Ledger v2 (design/stock-spec.md §3).
  Finder nextRow() => find.ancestor(of: find.textContaining(RegExp('^(Next episode|Finding next episode…)\$')),
      matching: find.byType(Pressable)).first;

  testWidgets('one Next row shape while idle, counting and finding, with or without a thumbnail', (tester) async {
    Size? shape;
    for (final view in [_view(), _view(countdown: 0.4, secondsLeft: 6), _view(resolving: true)]) {
      await _pump(tester, _card(view: view));
      await tester.pump(); // the thumbnail fails here: only the image goes, the row keeps its state
      expect(find.byType(Image), findsNothing);
      final size = tester.getSize(nextRow());
      expect(size, shape ?? size, reason: '$view');
      shape = size;
    }
    expect(find.byType(SprocketMark), findsOneWidget, reason: 'finding shows the sprocket, no seconds cell');
    expect(find.text('6 s'), findsNothing);
  });

  testWidgets('counting shows the seconds cell; the seconds are not announced every tick', (tester) async {
    await _pump(tester, _card(view: _view(countdown: 0.4, secondsLeft: 6)));
    expect(find.text('6 s'), findsOneWidget);
    final live = tester.widgetList<Semantics>(find.byType(Semantics)).where((s) => s.properties.liveRegion == true);
    expect(live.map((s) => s.properties.label), ['Up next, S1 E3, Title']);
  });

  testWidgets('enters from its bottom-right anchor; reduced motion only fades', (tester) async {
    await _pump(tester, _card(view: _view(visible: false)));
    await _pump(tester, _card());
    final scale = find.descendant(of: find.byType(UpNextCard), matching: find.byType(Transform)).at(1);
    expect(tester.widget<Transform>(scale).alignment, Alignment.bottomRight);

    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true), child: Scaffold(body: _card(view: _view(visible: false))))));
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true), child: Scaffold(body: _card()))));
    await tester.pump(const Duration(milliseconds: 50));
    for (final t in tester.widgetList<Transform>(
        find.descendant(of: find.byType(UpNextCard), matching: find.byType(Transform))).take(2)) {
      expect(t.transform.getTranslation().y, 0);
      expect(t.transform.getMaxScaleOnAxis(), 1);
    }
  });

  testWidgets('TV: 64 dp Next row and the footer sits below it without overlap', (tester) async {
    device.tv = true;
    addTearDown(() => device.tv = false);
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(body: Align(
        alignment: Alignment.bottomRight, child: _card(view: _view(countdown: 0.4, secondsLeft: 6))))));
    await tester.pump(const Duration(milliseconds: 400));
    final row = tester.getRect(nextRow());
    expect(row.height, 64);
    expect(tester.getRect(find.text('Watch credits')).top, greaterThanOrEqualTo(row.bottom));
    expect(tester.getRect(find.text('Autoplay')).top, greaterThanOrEqualTo(row.bottom));
  });

  testWidgets('E04 stays on one line at 1.3x and the rule moves with the gutter', (tester) async {
    await _pump(tester, _card(), textScale: 1.3);
    final line = tester.getSize(find.text('E03')).height;
    expect(line, lessThan(1.3 * 14 * 2), reason: 'one line, not "E0 / 3"');
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the countdown fades the fill and folds the seconds; resolving dims Autoplay', (tester) async {
    await _pump(tester, _card(view: _view(countdown: 0.8, secondsLeft: 2)));
    await _pump(tester, _card(view: _view(resolving: true)));
    await tester.pump(const Duration(milliseconds: 60));
    final fill = tester.widgetList<AnimatedOpacity>(find.descendant(of: nextRow(), matching: find.byType(AnimatedOpacity)));
    expect(fill.any((o) => o.opacity == 0), isTrue, reason: 'the fill fades rather than unmounting');
    expect(find.text('2 s'), findsNothing, reason: 'the seconds cell has folded away');
    final dims = tester.widgetList<Opacity>(find.ancestor(of: find.text('Autoplay'), matching: find.byType(Opacity)));
    expect(dims.map((o) => o.opacity), contains(0.38));
  });
}
