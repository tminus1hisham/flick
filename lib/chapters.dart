import 'dart:convert';

import 'skip.dart';

typedef Chapter = ({Duration start, String? title});

/// Shorter than [maxSkip]: a chapter's title is weaker evidence than an IntroDB timestamp.
const maxChapterSkip = Duration(minutes: 3);

// Whole word at the start: "Operation", "Introduction to" and "Opéra" don't count.
final _intro = RegExp(r'^(intro|opening|op)(?![\p{L}\p{N}_])', caseSensitive: false, unicode: true);
final _recap = RegExp(r'^(recap|previously)(?![\p{L}\p{N}_])', caseSensitive: false, unicode: true);

/// mpv's `chapter-list` as JSON, already sorted by mpv. Anything malformed means no chapters; a missing title is normal.
List<Chapter> parseChapters(String json) {
  try {
    final chapters = <Chapter>[];
    for (final c in jsonDecode(json) as List) {
      final time = (c as Map)['time'] as num, title = c['title'];
      if (time < 0) return const [];
      final text = title is String ? title.trim() : '';
      chapters.add((start: Duration(milliseconds: (time * 1000).round()), title: text.isEmpty ? null : text));
    }
    return chapters;
  } catch (_) {
    return const [];
  }
}

/// A single chapter is the whole video, so there is nothing to jump between.
bool hasChapterList(List<Chapter> chapters) => chapters.length >= 2;

String chapterLabel(List<Chapter> chapters, int index) => chapters[index].title ?? 'Chapter ${index + 1}';

/// The chapter playing at [position]; null before the first one starts.
int? currentChapter(List<Chapter> chapters, Duration position) {
  for (var i = chapters.length - 1; i >= 0; i--) {
    if (chapters[i].start <= position) return i;
  }
  return null;
}

/// Skip segments named by chapter titles. The last chapter ends where the video does, which [SkipTracker] never offers.
Segments chapterSegments(List<Chapter> chapters) {
  Segment? intro, recap;
  for (var i = 0; i + 1 < chapters.length; i++) {
    final title = chapters[i].title;
    if (title == null) continue;
    final start = chapters[i].start, end = chapters[i + 1].start, length = end - start;
    if (length < minSegment || length > maxChapterSkip) continue;
    final segment = (start: start, end: end, confidence: 1.0);
    if (_intro.hasMatch(title)) intro ??= segment;
    if (_recap.hasMatch(title)) recap ??= segment;
  }
  return (intro: intro, recap: recap, outro: null, postCredits: false);
}

/// IntroDB wins for each segment; chapters only fill what it lacks. Null when there is nothing at all.
Segments? mergeSegments(Segments? lookup, Segments chapters) {
  if (lookup == null && chapters.intro == null && chapters.recap == null) return null;
  return (
    intro: lookup?.intro ?? chapters.intro,
    recap: lookup?.recap ?? chapters.recap,
    outro: lookup?.outro,
    postCredits: lookup?.postCredits ?? false,
  );
}
