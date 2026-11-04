import 'dart:convert';

import 'package:http/http.dart' as http;

/// Timestamps come from IntroDB (introdb.app), a community database of skip segments.
enum SkipKind { intro, recap }

typedef Segment = ({Duration start, Duration end, double confidence});
typedef Segments = ({Segment? intro, Segment? recap, Segment? outro, bool postCredits});
typedef ImdbRef = ({String id, int? season, int? episode});

/// Tuning values; adjust after device measurements.
const minConfidence = 0.8, minSegment = Duration(seconds: 5), _lookupTimeout = Duration(seconds: 5);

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
  intro: _segment(body['intro']),
  recap: _segment(body['recap']),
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

/// When an intro at the very start is known before opening, open after it instead of seeking on a torrent.
Duration startPastIntro(Segments? s, Duration start) {
  final intro = s?.intro;
  return intro != null && intro.start <= const Duration(seconds: 1) && start < intro.end ? intro.end : start;
}

/// Where Up Next may begin early: a series outro, unless a scene follows it or the timestamp looks wrong.
Duration? outroStart(Segments? s, Duration duration) {
  final outro = s?.outro;
  if (outro == null || s!.postCredits || duration <= Duration.zero) return null;
  return outro.start < duration * 0.5 ? null : outro.start;
}

/// Decides, from position reports, which segment to skip. Each is skipped once, and any jump that lands inside one
/// means the viewer went there on purpose.
class SkipTracker {
  SkipTracker(this.segments);
  final Segments segments;
  final _done = <SkipKind>{};
  Duration? _last;

  static const _jump = Duration(seconds: 5);

  Segment? _of(SkipKind kind) => kind == SkipKind.intro ? segments.intro : segments.recap;

  /// The segment to leave now, or null. The first report after opening is not a jump.
  SkipKind? position(Duration p) {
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
  Duration start(SkipKind kind) => _of(kind)!.start;

  /// After our own seek, so the landing is not read as the viewer's jump.
  void moved(Duration p) => _last = p;

  /// Undo, or a skip made by opening past the segment: it plays from here on.
  void keep(SkipKind kind) => _done.add(kind);
}
