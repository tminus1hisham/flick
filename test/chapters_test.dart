import 'dart:async';
import 'dart:convert';

import 'package:flick/chapters.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/player_tools.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/skip.dart';
import 'package:flick/stall.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Chapter ch(int seconds, [String? title]) => (start: Duration(seconds: seconds), title: title);

/// A chapter called [title] at 60 s lasting [seconds], followed by another.
Segments titled(String title, {int seconds = 90}) => chapterSegments([ch(0), ch(60, title), ch(60 + seconds), ch(3000)]);

Segment seg(int from, int to) => (start: Duration(seconds: from), end: Duration(seconds: to), confidence: 1.0);

void main() {
  group('parseChapters', () {
    test('reads titles and times as mpv prints them', () {
      final chapters = parseChapters('[{"title":"Intro","time":0.0},{"title":" Part 1 ","time":90.5},{"time":1800}]');
      expect(chapters.map((c) => c.start), [Duration.zero, const Duration(milliseconds: 90500), const Duration(minutes: 30)]);
      expect(chapters.map((c) => c.title), ['Intro', 'Part 1', null]);
    });

    test('malformed means no chapters', () {
      for (final bad in [
        '',
        'not json',
        '{"title":"Intro","time":0}',
        '[1,2]',
        '[{"title":"No time"}]',
        '[{"title":"Text time","time":"12"}]',
        '[{"time":null}]',
        '[{"time":0},{"time":-1}]',
        '[{"time":1e999}]',
      ]) {
        expect(parseChapters(bad), isEmpty, reason: bad);
      }
    });

    test('no chapters', () => expect(parseChapters('[]'), isEmpty));

    test('a blank or non-text title is untitled', () {
      expect(parseChapters(jsonEncode([{'time': 0, 'title': '   '}, {'time': 1, 'title': 7}])).map((c) => c.title), [null, null]);
    });
  });

  test('an untitled chapter is named by its position', () {
    final chapters = [ch(0, 'Cold open'), ch(10), ch(20)];
    expect(chapterLabel(chapters, 0), 'Cold open');
    expect(chapterLabel(chapters, 2), 'Chapter 3');
  });

  test('the list needs at least two chapters', () {
    expect(hasChapterList([]), isFalse);
    expect(hasChapterList([ch(0)]), isFalse);
    expect(hasChapterList([ch(0), ch(10)]), isTrue);
  });

  test('currentChapter', () {
    final chapters = [ch(10), ch(20), ch(30)];
    expect(currentChapter(const [], Duration.zero), isNull);
    expect(currentChapter(chapters, const Duration(seconds: 9)), isNull);
    expect(currentChapter(chapters, const Duration(seconds: 10)), 0);
    expect(currentChapter(chapters, const Duration(seconds: 29)), 1);
    expect(currentChapter(chapters, const Duration(hours: 2)), 2);
  });

  group('chapterSegments', () {
    test('intro titles', () {
      for (final title in ['Intro', 'INTRO', 'intro', 'Opening', 'Opening Credits', 'OP', 'op', 'Op.', 'OP - Theme', 'Intro 1']) {
        final s = titled(title);
        expect(s.intro, seg(60, 150), reason: title);
        expect(s.recap, isNull, reason: title);
      }
    });

    test('recap titles', () {
      for (final title in ['Recap', 'RECAP', 'Previously', 'Previously on Lost', 'previously...']) {
        final s = titled(title);
        expect(s.recap, seg(60, 150), reason: title);
        expect(s.intro, isNull, reason: title);
      }
    });

    test('titles that only look like it', () {
      for (final title in [
        'Operation', 'Introduction to', 'Introduction', 'Intros', 'Openings', 'Opera', 'Opéra', 'op1', 'op_1', 'intro2',
        'Recaps', 'Previous', 'The Intro', 'My Opening', 'Part 1 Recap', 'Chapter 1',
      ]) {
        final s = titled(title);
        expect(s.intro, isNull, reason: title);
        expect(s.recap, isNull, reason: title);
      }
    });

    test('three minutes is the longest', () {
      expect(titled('Intro', seconds: 180).intro, seg(60, 240));
      expect(titled('Intro', seconds: 181).intro, isNull);
    });

    test('too short to be worth a button, as with IntroDB', () {
      expect(titled('Intro', seconds: 5).intro, seg(60, 65));
      expect(titled('Intro', seconds: 4).intro, isNull);
    });

    test('the last chapter never counts, and an untitled one reads as nothing', () {
      expect(chapterSegments([ch(0), ch(60, 'Intro')]).intro, isNull);
      expect(chapterSegments([ch(0), ch(60), ch(90)]).intro, isNull);
      expect(chapterSegments(const []).intro, isNull);
    });

    test('the first match of each kind wins, both kinds together', () {
      final s = chapterSegments([ch(0, 'Recap'), ch(60, 'Intro'), ch(120, 'Part 1'), ch(1000, 'Opening'), ch(1060), ch(3000)]);
      expect(s.recap, seg(0, 60));
      expect(s.intro, seg(60, 120));
    });

    test('carries no outro, so Up Next keeps its own timing', () {
      final s = titled('Intro');
      expect(s.outro, isNull);
      expect(s.postCredits, isFalse);
      expect(outroStart(s, const Duration(hours: 1)), isNull);
    });

    test('the tracker offers and auto-skips a chapter segment like any other', () {
      final tracker = SkipTracker(mergeSegments(null, titled('Intro'))!, auto: true);
      expect(tracker.offer(const Duration(seconds: 70), const Duration(hours: 1)), SkipKind.intro);
      expect(tracker.position(const Duration(seconds: 70)), SkipKind.intro);
      expect(tracker.end(SkipKind.intro), const Duration(seconds: 150));
    });
  });

  group('mergeSegments', () {
    final chapters = chapterSegments([ch(0, 'Recap'), ch(60, 'Intro'), ch(120), ch(3000)]);
    final Segment dbIntro = seg(5, 50), dbRecap = seg(200, 260), outro = seg(2900, 3000);

    test('IntroDB wins for each segment and keeps its outro', () {
      final s = mergeSegments((intro: dbIntro, recap: dbRecap, outro: outro, postCredits: true), chapters)!;
      expect(s.intro, dbIntro);
      expect(s.recap, dbRecap);
      expect(s.outro, outro);
      expect(s.postCredits, isTrue);
    });

    test('chapters fill only what IntroDB lacks', () {
      final s = mergeSegments((intro: dbIntro, recap: null, outro: outro, postCredits: false), chapters)!;
      expect(s.intro, dbIntro);
      expect(s.recap, seg(0, 60));
      expect(s.outro, outro);
    });

    test('an empty or failed lookup still gets the chapters', () {
      const empty = (intro: null, recap: null, outro: null, postCredits: false);
      for (final lookup in <Segments?>[null, empty]) {
        final s = mergeSegments(lookup, chapters)!;
        expect(s.intro, seg(60, 120));
        expect(s.recap, seg(0, 60));
      }
    });

    test('nothing from either side is nothing', () {
      expect(mergeSegments(null, chapterSegments(const [])), isNull);
    });

    test('an unchanged merge compares equal, so the tracker is not rebuilt', () {
      expect(mergeSegments(null, chapters), mergeSegments(null, chapters));
    });
  });

  group('sheet', () {
    tearDown(() => device.tv = false);

    Future<void> show(WidgetTester tester, Widget child, {Size size = const Size(360, 640), double scale = 1, bool tv = false}) async {
      device.tv = tv;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: flickTheme(tv: tv),
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: child),
        ),
      ));
      await tester.pump();
    }

    final three = [ch(0, 'Cold open'), ch(90), ch(3600, 'Finale')];
    Finder slashIn(String title) => find.descendant(of: find.widgetWithText(ChapterTile, title), matching: find.byType(SlashMarker));

    testWidgets('lists every chapter with its start, naming the untitled', (tester) async {
      await show(tester, ChapterPanel(chapters: three, positions: const Stream.empty(), position: Duration.zero, onSelect: (_) {}));
      expect(find.text('Chapters'), findsOneWidget);
      expect(find.text('Player tools'), findsNothing);
      for (final (title, time) in [('Cold open', '0:00'), ('Chapter 2', '1:30'), ('Finale', '1:00:00')]) {
        expect(find.widgetWithText(ChapterTile, title), findsOneWidget);
        expect(find.descendant(of: find.widgetWithText(ChapterTile, title), matching: find.text(time)), findsOneWidget);
      }
    });

    testWidgets('marks the chapter playing and follows it while open', (tester) async {
      final positions = StreamController<Duration>.broadcast();
      addTearDown(positions.close);
      await show(tester, ChapterPanel(chapters: three, positions: positions.stream, position: const Duration(seconds: 100), onSelect: (_) {}));
      expect(slashIn('Chapter 2'), findsOneWidget);
      expect(find.byType(SlashMarker), findsOneWidget);
      positions.add(const Duration(hours: 2));
      await tester.pump(); // delivers the event
      await tester.pump(); // draws it
      expect(slashIn('Finale'), findsOneWidget);
      expect(find.byType(SlashMarker), findsOneWidget);
    });

    testWidgets('choosing a chapter hands back its start', (tester) async {
      Duration? chosen;
      await show(tester, ChapterPanel(chapters: three, positions: const Stream.empty(), position: Duration.zero, onSelect: (s) => chosen = s));
      await tester.tap(find.widgetWithText(ChapterTile, 'Chapter 2'));
      expect(chosen, const Duration(seconds: 90));
    });

    final many = [for (var i = 0; i < 40; i++) ch(i * 60)];
    for (final (name, size, tv) in [('phone', const Size(360, 640), false), ('landscape phone', const Size(640, 360), false), ('TV', const Size(960, 540), true)]) {
      testWidgets('opens on $name with a late chapter in view, unclipped at 1.3x', (tester) async {
        await show(tester, ChapterPanel(chapters: many, positions: const Stream.empty(), position: const Duration(minutes: 35), onSelect: (_) {}), size: size, scale: 1.3, tv: tv);
        await tester.pump();
        expect(tester.takeException(), isNull);
        final tile = tester.getRect(find.widgetWithText(ChapterTile, 'Chapter 36'));
        expect(tile.top, greaterThanOrEqualTo(0));
        expect(tile.bottom, lessThanOrEqualTo(size.height));
        expect(tile.height, greaterThanOrEqualTo(48));
      });
    }

    testWidgets('a remote lands on the current chapter and selects', (tester) async {
      Duration? chosen;
      await show(tester, ChapterPanel(chapters: three, positions: const Stream.empty(), position: const Duration(seconds: 100), onSelect: (s) => chosen = s), size: const Size(960, 540), tv: true);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(chosen, const Duration(seconds: 90));
    });

    testWidgets('the row reads its place, follows it and opens the list', (tester) async {
      final handle = tester.ensureSemantics();
      final positions = StreamController<Duration>.broadcast();
      addTearDown(positions.close);
      var taps = 0;
      await show(tester, ChapterRow(chapters: [ch(60), ch(120), ch(180)], positions: positions.stream, position: Duration.zero, onTap: () => taps++), scale: 1.3);
      expect(find.text('3'), findsOneWidget, reason: 'before the first chapter there is only the count');
      positions.add(const Duration(seconds: 130));
      await tester.pump(); // delivers the event
      await tester.pump(); // draws it
      expect(find.text('2 of 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Chapters, 2 of 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(ChapterRow));
      expect(taps, 1);
      handle.dispose();
    });
  });

  group('TV notches', () {
    tearDown(() => device.tv = false);

    Future<List<Rect>> notches(WidgetTester tester, List<Chapter> chapters, {Duration duration = const Duration(seconds: 100)}) async {
      device.tv = true;
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(body: TvPlayerControls(
        title: 'Film', position: const Duration(seconds: 50), duration: duration, buffer: Duration.zero,
        chapters: chapters, playing: true, panel: false, tracks: const SizedBox(), muted: false, onVolume: (_) async {},
        buffering: (phase: BufferPhase.hidden, progress: null),
        onToggle: () {}, onSeek: (_) {}, onExit: () {}, onTracks: () {}, onCloseTracks: () {}, onRetry: () {}))));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      final found = find.byWidgetPredicate((w) => w is Positioned && w.width == 2);
      final rects = [for (final e in found.evaluate()) tester.getRect(find.byWidget(e.widget))];
      await tester.pumpWidget(const SizedBox.shrink());
      return rects;
    }

    testWidgets('are 2 dp wide, centred on each start, across the bar', (tester) async {
      final rects = await notches(tester, [ch(0), ch(25), ch(75)]);
      expect(rects, hasLength(2), reason: 'a chapter at the very start marks nothing');
      expect(rects.first.width, 2);
      expect(rects.first.height, 4);
      // 25% and 75% along: half the bar apart, a quarter of it in from the start.
      final bar = (rects[1].center.dx - rects[0].center.dx) * 2;
      final left = rects[0].center.dx - bar / 4;
      expect(bar, greaterThan(400));
      expect(left, moreOrLessEquals(tester.view.physicalSize.width - left - bar));
    });

    testWidgets('none under two chapters, with no duration, or past the end', (tester) async {
      expect(await notches(tester, []), isEmpty);
      expect(await notches(tester, [ch(25)]), isEmpty);
      expect(await notches(tester, [ch(0), ch(25)], duration: Duration.zero), isEmpty);
      expect(await notches(tester, [ch(0), ch(100), ch(200)]), isEmpty);
    });
  });
}
