import 'dart:convert';

import 'package:http/http.dart' as http;

/// Timestamps come from IntroDB (introdb.app), a community database of skip segments.
enum SkipKind { intro, recap }

typedef Segment = ({Duration start, Duration end, double confidence});
typedef Segments = ({Segment? intro, Segment? recap, Segment? outro, bool postCredits});
typedef ImdbRef = ({String id, int? season, int? episode});

/// Tuning values; adjust after device measurements.
const minConfidence = 0.8, minSegment = Duration(seconds: 5), _lookupTimeout = Duration(seconds: 5);

/// Longer than any intro, recap or series outro seen (105 s). A junk end time would otherwise open a video past its
/// end, before its duration is known. The parser keeps long outros because film credits run long; [outroStart] drops
/// them, since only a series reaches Up Next.
const maxSkip = Duration(minutes: 5);

/// How far an outro's end may be from the video's end. Previews after the credits are fine to lose (The Office S1E1,
/// about 112 s); past this it is another cut, or an ending the viewer would miss.
const maxOutroTail = Duration(minutes: 2);

final _imdbId = RegExp(r'^tt\d+$');

/// The IMDb identity IntroDB accepts: from the video id, or [imdb] when the catalog supplied one (Kitsu).
ImdbRef? imdbRef(String type, String videoId, ImdbRef? imdb) {
  if (imdb != null) return _imdbId.hasMatch(imdb.id) ? imdb : null;
  final parts = videoId.split(':');
  if (!_imdbId.hasMatch(parts.first)) return null;
  if (type == 'movie') return parts.length == 1 ? (id: parts.first, season: null, episode: null) : null;
  if (parts.length != 3) return null;
  final season = int.tryParse(parts[1]), episode = int.tryParse(parts[2]);
  return season == null || episode == null ? null : (id: parts.first, season: season, episode: episode);
}

Segment? _skippable(Object? value) {
  final s = _segment(value);
  return s != null && s.end - s.start <= maxSkip ? s : null;
}

Segment? _segment(Object? value) {
  if (value is! Map) return null;
  final start = value['start_ms'], end = value['end_ms'], confidence = value['confidence'];
  if (start is! num || end is! num || confidence is! num) return null;
  final segment = (start: Duration(milliseconds: start.round()), end: Duration(milliseconds: end.round()),
      confidence: confidence.toDouble());
  return segment.start.isNegative || segment.end - segment.start < minSegment || segment.confidence < minConfidence
      ? null : segment;
}

/// Only trustworthy segments survive; anything malformed reads as missing.
Segments parseSegments(Map<String, dynamic> body) => (
  intro: _skippable(body['intro']),
  recap: _skippable(body['recap']),
  outro: _segment(body['outro']),
  postCredits: body['post_credits'] != null,
);

/// One lookup per video, for the session. A failure means no skipping, never an error on screen.
class SkipClient {
  SkipClient({http.Client? client, DateTime Function()? now}) : _client = client ?? http.Client(), _now = now ?? DateTime.now;
  final http.Client _client;
  final DateTime Function() _now;
  final _cache = <ImdbRef, Future<Segments?>>{};
  DateTime? _waitUntil;

  Future<Segments?> segments(ImdbRef ref) {
    final wait = _waitUntil;
    if (wait != null && _now().isBefore(wait)) return Future.value();
    return _cache[ref] ??= _fetch(ref);
  }

  Future<Segments?> _fetch(ImdbRef ref) async {
    try {
      final r = await _client.get(Uri.https('api.introdb.app', '/segments', {
        'imdb_id': ref.id,
        if (ref.season == null) 'is_movie': 'true' else ...{'season': '${ref.season}', 'episode': '${ref.episode}'},
      })).timeout(_lookupTimeout);
      if (r.statusCode == 429) {
        _waitUntil = _resetAt(r.body) ?? _now().add(const Duration(minutes: 1));
        _cache.remove(ref);
        return null;
      }
      if (r.statusCode != 200) return null;
      return parseSegments((jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>());
    } catch (_) {
      _cache.remove(ref);
      return null;
    }
  }

  static DateTime? _resetAt(String body) {
    try {
      final at = (jsonDecode(body) as Map)['reset_at'];
      return switch (at) {
        final String s => DateTime.tryParse(s),
        final num n => DateTime.fromMillisecondsSinceEpoch(n > 1e11 ? n.toInt() : n.toInt() * 1000),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }
}

/// Not final so tests and device probes can swap in a fake.
SkipClient skipClient = SkipClient();

/// With auto-skip on, an intro at the very start known before opening: open after it instead of seeking on a torrent.
Duration startPastIntro(Segments? s, Duration start, {required bool auto}) {
  final intro = s?.intro;
  return auto && intro != null && intro.start <= const Duration(seconds: 1) && start < intro.end ? intro.end : start;
}

/// Where Up Next may begin early: a series outro, unless a scene follows it or the timestamp looks wrong. The card
/// starts a countdown to the next episode, so anything doubtful falls back to T-30 s.
Duration? outroStart(Segments? s, Duration duration) {
  final outro = s?.outro;
  if (outro == null || s!.postCredits || duration <= Duration.zero) return null;
  if (outro.start < duration * 0.5 || outro.end - outro.start > maxSkip) return null;
  return (duration - outro.end).abs() > maxOutroTail ? null : outro.start;
}

/// Decides, from position reports, what the viewer can leave. The button offers a segment for as long as the viewer is
/// in it. With [auto] on, each is also left by itself once, and any jump that lands inside one means the viewer went
/// there on purpose.
class SkipTracker {
  SkipTracker(this.segments, {required this.auto, Duration? resume}) {
    if (resume != null) {
      for (final kind in SkipKind.values) {
        final segment = _of(kind);
        if (segment != null && resume >= segment.start && resume < segment.end) _done.add(kind);
      }
    }
  }
  final Segments segments;
  final bool auto;
  final _done = <SkipKind>{};
  Duration? _last;
  SkipKind? _leaving;

  static const _jump = Duration(seconds: 5);

  Segment? _of(SkipKind kind) => kind == SkipKind.intro ? segments.intro : segments.recap;

  /// What the button offers at [p]. Nothing while a skip is landing, which on a torrent can take seconds, or when the
  /// segment's end is at or past the video's, which means the timestamp isn't for this cut.
  SkipKind? offer(Duration p, Duration duration) {
    bool inside(Segment s) => p >= s.start && p < s.end;
    final leaving = _leaving == null ? null : _of(_leaving!);
    if (leaving != null && !inside(leaving)) _leaving = null;
    for (final kind in SkipKind.values) {
      final s = _of(kind);
      if (s == null || kind == _leaving || !inside(s)) continue;
      if (duration > Duration.zero && s.end >= duration) continue;
      return kind;
    }
    return null;
  }

  /// A skip is on its way: stop offering [kind] until the position has left it.
  void leaving(SkipKind kind) => _leaving = kind;

  /// The segment to leave now, or null. The first report after opening is not a jump.
  SkipKind? position(Duration p) {
    if (!auto) return null;
    final last = _last;
    _last = p;
    final jumped = last != null && (p - last).abs() > _jump;
    for (final kind in SkipKind.values) {
      final s = _of(kind);
      if (s == null || _done.contains(kind) || p < s.start || p >= s.end) continue;
      _done.add(kind);
      return jumped ? null : kind;
    }
    return null;
  }

  Duration end(SkipKind kind) => _of(kind)!.end;

  /// After our own seek, so the landing is not read as the viewer's jump.
  void moved(Duration p) => _last = p;
}
