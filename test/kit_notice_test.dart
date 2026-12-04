// The Reel Ledger notice kit (design/stock-spec.md §2).
import 'package:flick/kit/notice.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => device.tv = false);

  // A busy button's sprocket never settles, so [settle] is off for those.
  Future<void> pump(WidgetTester tester, Widget child, {double width = 360, double textScale = 1, bool settle = true}) async {
    tester.view.physicalSize = Size(width, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: flickTheme(),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 640), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: child)),
      ),
    ));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  double columnX(WidgetTester tester, String sentence) => tester.getTopLeft(find.text(sentence)).dx;

  test('exactly one of glyph or resultCount, and counts stay 0..99', () {
    expect(() => FlickNotice(sentence: 'x'), throwsAssertionError);
    expect(() => FlickNotice(sentence: 'x', glyph: LedgerGlyph.search, resultCount: 0), throwsAssertionError);
    expect(() => FlickNotice(sentence: 'x', resultCount: 100), throwsAssertionError);
  });

  testWidgets('a zero-result notice shows 00 results in the gutter and its column lines up with a glyph notice',
      (tester) async {
    for (final scale in [1.0, 1.3]) {
      await pump(tester, FlickNotice(sentence: 'Nothing found for “dune”', resultCount: 0,
          actions: [FlickButton('Clear search', kind: FlickButtonKind.primary, notice: true, onPressed: () {})]),
          textScale: scale);
      expect(find.text('00'), findsOneWidget);
      expect(find.text('results'), findsOneWidget);
      final countX = columnX(tester, 'Nothing found for “dune”');

      await pump(tester, FlickNotice(sentence: 'Nothing found for “dune”', glyph: LedgerGlyph.source,
          actions: [FlickButton('Retry', kind: FlickButtonKind.primary, notice: true, onPressed: () {})]),
          textScale: scale);
      expect(columnX(tester, 'Nothing found for “dune”'), countX, reason: 'count ↔ glyph keeps the column at $scale×');
    }
  });

  testWidgets('one live-region label, read once, saying Retry is available', (tester) async {
    await pump(tester, FlickNotice(sentence: 'Couldn’t load these titles', cause: 'Timed out.', glyph: LedgerGlyph.source,
        actions: [FlickButton('Retry', kind: FlickButtonKind.primary, notice: true, onPressed: () {})]));
    final label = find.bySemanticsLabel('Couldn’t load these titles. Timed out. Retry available.');
    expect(label, findsOneWidget);
    expect(tester.getSemantics(label), matchesSemantics(
        label: 'Couldn’t load these titles. Timed out. Retry available.', isLiveRegion: true));
    expect(find.bySemanticsLabel('Couldn’t load these titles'), findsNothing);
  });

  // A lone action trails the sentence while it takes at most 40% of the room beside the gutter; otherwise it stacks
  // under the sentence (design/stock-spec.md, rollout). Either way: ≥ 88×48, hugs its label, never overflows.
  Widget retryRow() => FlickNotice(sentence: 'Torrentio didn’t answer', cause: 'Timed out', glyph: LedgerGlyph.source,
      layout: NoticeLayout.inline, actions: [FlickButton('Retry', notice: true, onPressed: () {})]);

  testWidgets('inline: a single Retry trails the sentence when there is room', (tester) async {
    await pump(tester, retryRow(), width: 900);
    final retry = tester.getRect(find.byType(FlickButton));
    expect(retry.left, greaterThan(tester.getTopRight(find.text('Torrentio didn’t answer')).dx - 1));
    expect(retry.top, lessThan(tester.getBottomLeft(find.text('Torrentio didn’t answer')).dy));
    expect(retry.width, greaterThanOrEqualTo(88));
    expect(retry.height, greaterThanOrEqualTo(48));
    expect(retry.width, lessThan(200), reason: 'hugs its label');
  });

  testWidgets('inline: at 360 dp and 1.3x a Retry that would crowd the sentence stacks under it, still >= 88x48',
      (tester) async {
    await pump(tester, retryRow(), textScale: 1.3);
    final retry = tester.getRect(find.byType(FlickButton));
    expect(retry.width, greaterThanOrEqualTo(88));
    expect(retry.height, greaterThanOrEqualTo(48));
    expect(retry.width, lessThan(200), reason: 'hugs its label');
    final text = tester.getRect(find.text('Torrentio didn’t answer'));
    final beside = retry.left >= text.right - 1;
    final below = retry.top >= text.bottom - 1;
    expect(beside || below, isTrue, reason: 'never overlaps the sentence');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a block notice reports intrinsic sizes (it can sit in SliverFillRemaining)', (tester) async {
    await pump(tester, CustomScrollView(slivers: [
      SliverFillRemaining(hasScrollBody: false, child: FlickNotice(sentence: 'Nothing downloaded yet.',
          glyph: LedgerGlyph.empty)),
    ]));
    expect(tester.takeException(), isNull);
    expect(find.text('Nothing downloaded yet.'), findsOneWidget);
  });

  testWidgets('inline with two actions wraps them under the cause, left-aligned in the column', (tester) async {
    await pump(tester, FlickNotice(sentence: 'No streams for this episode', glyph: LedgerGlyph.noStreams,
        layout: NoticeLayout.inline, actions: [
          FlickButton('Refresh', notice: true, onPressed: () {}),
          FlickButton('Add a source', kind: FlickButtonKind.quiet, notice: true, onPressed: () {}),
        ]), textScale: 1.3);
    final sentenceX = columnX(tester, 'No streams for this episode');
    expect(tester.getTopLeft(find.widgetWithText(FlickButton, 'Refresh').first).dx, sentenceX);
    expect(tester.getTopLeft(find.widgetWithText(FlickButton, 'Refresh').first).dy,
        greaterThan(tester.getBottomLeft(find.text('No streams for this episode')).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('block and inline fit 360×640 at 1.3× without overflow, on TV too', (tester) async {
    for (final tv in [false, true]) {
      device.tv = tv;
      await pump(tester, ListView(children: [
        FlickNotice(sentence: 'You’re offline', cause: 'Saved downloads still play.', glyph: LedgerGlyph.offline,
            actions: [
              FlickButton('Retry', kind: FlickButtonKind.primary, notice: true, onPressed: () {}),
              FlickButton('Downloads', kind: FlickButtonKind.quiet, notice: true, onPressed: () {}),
            ]),
        FlickNotice(sentence: 'No 4K streams from this source', glyph: LedgerGlyph.noStreams, layout: NoticeLayout.inline),
      ]), textScale: 1.3);
      expect(tester.takeException(), isNull, reason: 'tv=$tv');
    }
  });

  testWidgets('a Retry going busy moves nothing around it', (tester) async {
    Widget rows(bool busy) => Column(children: [
          FlickNotice(sentence: 'Torrentio didn’t answer', glyph: LedgerGlyph.source, layout: NoticeLayout.inline,
              actions: [FlickButton('Retry', busy: busy, busyLabel: 'Retrying', notice: true, onPressed: () {})]),
          const Text('MediaFusion'),
        ]);
    await pump(tester, rows(false));
    final before = (tester.getTopLeft(find.text('MediaFusion')), tester.getRect(find.byType(FlickButton)));
    await pump(tester, rows(true), settle: false);
    expect((tester.getTopLeft(find.text('MediaFusion')), tester.getRect(find.byType(FlickButton))), before);
  });

  testWidgets('NoticeSwitcher grows at the start, shrinks after exit, and never paints outside its slot',
      (tester) async {
    Widget host(Object key, double height) => Column(children: [
          NoticeSwitcher(stateKey: key, child: SizedBox(height: height, width: 100)),
          const Text('below'),
        ]);
    await pump(tester, host('notice', 100));
    final y0 = tester.getTopLeft(find.text('below')).dy;

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: host('content', 200))));
    await tester.pump(const Duration(milliseconds: 60));
    final mid = tester.getTopLeft(find.text('below')).dy;
    expect(mid, y0 + 100, reason: 'grows to the taller incoming child at the start');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('below')).dy, mid);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: host('skeleton', 50))));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(find.text('below')).dy, mid, reason: 'holds the outgoing height during the fade');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('below')).dy, y0 - 50, reason: 'shrinks only after the exit');
    final stack = tester.widget<Stack>(find.descendant(of: find.byType(NoticeSwitcher), matching: find.byType(Stack)));
    expect(stack.clipBehavior, Clip.hardEdge);
  });

  testWidgets('a block caps at 600 even when its host forces full width; inline rows share one rule', (tester) async {
    await pump(tester, ListView(children: [
      FlickNotice(sentence: 'Couldn’t load these titles', glyph: LedgerGlyph.source),
    ]), width: 1400);
    final block = find.descendant(of: find.byType(FlickNotice), matching: find.byType(Container)).first;
    expect(tester.getSize(block).width, lessThanOrEqualTo(600));
    await pump(tester, FlickNotice(sentence: 'x', glyph: LedgerGlyph.source, layout: NoticeLayout.inline));
    final box = tester.widget<Container>(find.descendant(of: find.byType(FlickNotice), matching: find.byType(Container)).first);
    final border = (box.decoration! as BoxDecoration).border! as Border;
    expect(border.top, BorderSide.none);
    expect(border.bottom.width, 1);
  });

  testWidgets('quiet inline notice is lighter: shorter, secondary body sentence', (tester) async {
    Future<(Size, TextStyle)> measure(bool quiet) async {
      await pump(tester, FlickNotice(sentence: 'None yet', glyph: LedgerGlyph.empty,
          layout: NoticeLayout.inline, quiet: quiet));
      return (tester.getSize(find.byType(FlickNotice)), tester.widget<Text>(find.text('None yet')).style!);
    }
    final (normal, normalStyle) = await measure(false);
    final (quiet, quietStyle) = await measure(true);
    expect(normal.height, 80);
    expect(quiet.height, 56);
    expect(quietStyle.color, FlickTokens.textSecondary);
    expect(quietStyle.fontWeight, isNot(normalStyle.fontWeight));
  });
}
