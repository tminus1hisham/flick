import 'dart:convert';

import 'package:flick/chapters.dart';
import 'package:flick/skip.dart';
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
}
