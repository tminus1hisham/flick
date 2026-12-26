import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'history.dart';
import 'skip.dart' show ImdbRef;
import 'trailers.dart';
import 'moviepire.dart';
import 'dramawave.dart';
export 'dramawave.dart' show DramaWaveException, DramaWaveError, DramaWaveAccess, dramaWaveId;
export 'trailers.dart' show Trailer, parseTrailers;
export 'moviepire.dart' show MoviepireException;

typedef MetaPreview = ({String id, String type, String name, String? poster, String? releaseInfo, ContentScope? scope});
Object previewKey(MetaPreview p) => videoScope(p.id, p.scope) == null ? p.id : (p.type, p.id, p.scope);

typedef Video = ({String id, String title, int? season, int? episode, DateTime? released, String? thumbnail, ImdbRef? imdb});
/// Who made a title, as its source names them (Cinemeta sends about three actors and no photos).
typedef Credits = ({List<String> directors, List<String> cast});
typedef Meta = ({
  ContentScope? scope,
  String id,
  String type,
  String name,
  String? poster,
  String? background,
  String? logo,
  String? description,
  String? releaseInfo,
  String? runtime,
  String? imdbRating,
  Credits? credits,
  List<String> genres,
  List<Trailer> trailers,
  List<Video> videos,
});
typedef Catalog = ({Addon addon, String type, String id, String name, bool searchable, List<String> genres});
typedef AddonStream = ({
  String? name,
  String? title,
  String? infoHash,
  int? fileIdx,
  String? url,
  String? externalUrl,
  List<String> trackers,
  String? filename,
  Map<String, String> headers, // behaviorHints.proxyHeaders.request, sent with a url stream
  List<Subtitle> subtitles,
  int? videoSize,
  String? videoHash,
  String? bingeGroup, // behaviorHints.bingeGroup: same group = same release, for the next episode
});
typedef StreamInfo = ({String quality, int? seeders, String? size, String? origin, List<String> lines});
typedef Subtitle = ({String id, String url, String lang});

enum AddonError { invalid, unreachable, duplicate, server, timeout }

class AddonException implements Exception {
  AddonException(this.kind);
  final AddonError kind;
  @override
  String toString() => 'AddonException(${kind.name})';
}

/// One addon manifest served from [base] (the manifest URL minus `/manifest.json`).
class Addon {
  Addon(this._m, this.base, {this.bundled = false, this.locked = false, String? scopeId})
      : scopeId = scopeId ?? (bundled ? 'bundled:${_m['id']}' :
          List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join());
  // A local identity keeps configured URLs and credentials out of content checkpoints.
  final String scopeId;
  final Map<String, dynamic> _m;
  final String base;
  final bool bundled;
  final bool locked;

  String get id => _m['id'] as String;
  String get name => _m['name'] as String;

  List<String>? _list(Object? v) => v is List ? [for (final e in v) '$e'] : null;

  bool serves(String resource, String type, String id) {
    for (final r in _m['resources'] as List) {
      final own = r is Map ? r : null;
      if ((own?['name'] ?? r) != resource) continue;
      final types = _list(own?['types']) ?? _list(_m['types']);
      final prefixes = _list(own?['idPrefixes']) ?? _list(_m['idPrefixes']);
      if (types != null && !types.contains(type)) return false;
      // ponytail: an empty idPrefixes list matches any id (stremio-core matches none); lenient for odd addons.
      return prefixes == null || prefixes.isEmpty || prefixes.any(id.startsWith);
    }
    return false;
  }

  List<Catalog> get catalogs => [
        for (final c in (_m['catalogs'] as List?) ?? const [])
          if (c is Map &&
              c['id'] is String &&
              (c['type'] == 'movie' || c['type'] == 'series' || c['type'] == 'anime') &&
              !((c['extra'] as List?) ?? const []).any((e) => e is Map && e['isRequired'] == true) &&
              (_list(c['extraRequired']) ?? const []).isEmpty)
            (
              addon: this,
              type: c['type'] as String,
              id: c['id'] as String,
              name: c['name'] as String? ?? name,
              genres: [
                for (final e in (c['extra'] as List?) ?? const [])
                  if (e is Map && e['name'] == 'genre' && e['options'] is List)
                    for (final g in e['options'] as List)
                      if (g is String && g.isNotEmpty) g,
              ],
              searchable: ((c['extra'] as List?) ?? const []).any((e) => e is Map && e['name'] == 'search') ||
                  (_list(c['extraSupported']) ?? const []).contains('search'),
            ),
      ];

  String get capability {
    final names = [for (final r in _m['resources'] as List) r is Map ? r['name'] : r];
    final types = _list(_m['types']) ?? const [];
    final labels = [
      if (names.contains('catalog')) 'Catalogs',
      if (names.contains('meta')) 'Title details',
      if (names.contains('stream')) 'Streams',
      if (names.contains('subtitles')) 'Subtitles',
      if (!names.contains('catalog'))
        types.contains('movie') && types.contains('series')
            ? 'Movies & series'
            : types.length == 1 && types.first == 'movie'
                ? 'Movies'
                : types.length == 1 && types.first == 'series'
                    ? 'Series'
                    : types.join(', '),
    ];
    return labels.where((l) => l.isNotEmpty).join(' · ');
  }
}

extension MoviepireAddon on Addon {
  bool get isMoviepire => bundled && id == moviepireId;
  bool get isDramaWave => bundled && id == dramaWaveId;
}

bool _validManifest(Object? m) =>
    m is Map && m['id'] is String && m['name'] is String && m['resources'] is List;

/// The records of a source list that came from a backup file, which is untrusted: http(s) only, a valid manifest, one
/// per manifest ID. [Addons.load] drops every source on one bad cast, so a bad record has to cost only itself.
List<Map<String, Object?>> sanitizeAddonRecords(String json) {
  final Object? rows;
  try {
    rows = jsonDecode(json);
  } catch (_) {
    return [];
  }
  if (rows is! List) return [];
  final seen = <Object?>{};
  return [
    for (final row in rows)
      if (row is Map && row['url'] is String && const {'http', 'https'}.contains(Uri.tryParse(row['url'] as String)?.scheme) &&
          (row['scopeId'] == null || row['scopeId'] is String) && _validManifest(row['manifest']) &&
          seen.add((row['manifest'] as Map)['id']))
        row.cast<String, Object?>(),
  ];
}

String? _str(Object? v) => v is String ? v : v is num ? '$v' : null;
int? _int(Object? v) => v is num ? v.toInt() : null;

// Anime catalogs contain movies and series; leftover 'anime' titles use the series flow.
String _titleType(String type) => type == 'anime' ? 'series' : type;

// Stremio keeps ':' raw in path segments (series ids are `tt123:1:2`).
String _seg(String s) => Uri.encodeComponent(s).replaceAll('%3A', ':');

const _timeout = Duration(seconds: 15);

// How long an answer is reused: titles and catalogs, stream lists (their links expire), and Home's rows on disk.
const _life = Duration(minutes: 10);
const _streamLife = Duration(minutes: 2);
const _keptLife = Duration(hours: 6);

String _fnv(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

class Addons extends ChangeNotifier {
  /// [now] is a seam for tests.
  Addons({http.Client? client, DateTime Function() now = DateTime.now, this.cacheDir})
      : _http = client ?? http.Client(), _now = now {
    moviepire = Moviepire(client: _http);
    dramaWave = DramaWave(client: _http, now: _now);
  }
  final http.Client _http;
  final DateTime Function() _now;

  /// Where Home's rows are kept. Null keeps nothing on disk; main() sets it, so tests never touch the real folder.
  Future<Directory> Function()? cacheDir;
  late final Moviepire moviepire;
  late final DramaWave dramaWave;
  late SharedPreferences _prefs;

  final List<Addon> _bundled = [
    for (final b in _bundledManifests) Addon(b.manifest, b.base, bundled: true, locked: b.locked),
  ];
  List<Addon> _user = [];
  Set<String> _disabled = {};
  final _removedAt = <Addon, int>{};

  /// Reads persisted addons; no network, so [all] and [active] are right on the first frame.
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    var migrate = false;
    try {
      final raw = _prefs.getString('addons');
      final records = raw == null ? const [] : jsonDecode(raw) as List;
      migrate = records.any((e) => e is Map && e['scopeId'] == null && _validManifest(e['manifest']));
      _user = [
        for (final e in records)
          if (e is Map && e['url'] is String && _validManifest(e['manifest']))
            Addon((e['manifest'] as Map).cast<String, dynamic>(), _baseOf(e['url'] as String), scopeId: e['scopeId'] as String?),
      ]
        // Added by link before it was built in (Torrentio): the built-in copy replaces it.
        ..removeWhere((u) => _bundled.any((b) => b.id == u.id));
    } catch (_) {
      _user = [];
      migrate = false;
    }
    try {
      _disabled = {...?_prefs.getStringList('addonsDisabled')};
    } catch (_) {
      _disabled = {};
    }
    // Persist local identities before any custom content can create a checkpoint.
    if (migrate) { await _save(); }
    // A restore reloads this while screens are listening.
    notifyListeners();
  }

  Future<void> _save() async {
    if (!await _prefs.setString('addons', jsonEncode([
      for (final a in _user) {'url': '${a.base}/manifest.json', 'manifest': a._m, 'scopeId': a.scopeId},
    ]))) { throw StateError('Could not save addon identities'); }
    await _prefs.setStringList('addonsDisabled', _disabled.toList());
    notifyListeners();
  }

  /// Moviepire resolves through Android WebView or Windows WebView2.
  List<Addon> get all => [
        ..._bundled.where((a) => !a.isMoviepire || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.windows),
        ..._user,
      ];
  List<Addon> get active => all.where(isEnabled).toList();

  bool isEnabled(Addon a) => a.locked || !_disabled.contains(a.id);

  Future<void> setEnabled(Addon a, bool on) async {
    if (a.locked) return;
    on ? _disabled.remove(a.id) : _disabled.add(a.id);
    await _save();
  }

  static String _baseOf(String url) {
    final s = url.replaceAll(RegExp(r'/+$'), '');
    return s.endsWith('/manifest.json') ? s.substring(0, s.length - '/manifest.json'.length) : s;
  }

  Future<Map<String, dynamic>> _get(String url) async {
    final http.Response r;
    try {
      r = await _http.get(Uri.parse(url)).timeout(_timeout);
    } on TimeoutException {
      throw AddonException(AddonError.timeout);
    } on http.ClientException {
      throw AddonException(AddonError.unreachable);
    } on IOException {
      throw AddonException(AddonError.unreachable);
    }
    if (r.statusCode != 200) throw AddonException(AddonError.server);
    try {
      return (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {
      throw AddonException(AddonError.invalid);
    }
  }

  // Recent answers by URL: the hero, Watch Now and the title page share one request. A failure is never kept.
  final _recent = <String, ({DateTime at, Future<Map<String, dynamic>> body})>{};
  DateTime? _forgotten;

  /// Drops every remembered answer, for pull-to-refresh.
  void forget() {
    _recent.clear();
    dramaWave.forget();
    _forgotten = _now();
  }

  Future<Map<String, dynamic>> _recentGet(String url, Duration life, {bool kept = false}) {
    final hit = _recent[url];
    if (hit != null && _now().difference(hit.at) < life) return hit.body;
    if (_recent.length > 200) _recent.removeWhere((_, r) => _now().difference(r.at) > _life);
    final body = kept ? _keptGet(url) : _get(url);
    _recent[url] = (at: _now(), body: body);
    body.then<void>((_) {}, onError: (Object _) {
      if (identical(_recent[url]?.body, body)) _recent.remove(url);
    });
    return body;
  }

  /// Home's rows: a copy on disk answers a cold start for [_keptLife], and an offline start for as long as it exists.
  Future<Map<String, dynamic>> _keptGet(String url) async {
    File? file;
    ({DateTime at, Map<String, dynamic> body})? kept;
    try {
      file = File('${(await cacheDir!()).path}/catalogs/${_fnv(url)}.json');
      final j = jsonDecode(await file.readAsString()) as Map;
      if (j['url'] == url) {
        kept = (at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int), body: (j['body'] as Map).cast<String, dynamic>());
      }
    } catch (_) { /* No copy, or no cache directory: the network answers. */ }
    final forgotten = _forgotten;
    if (kept != null && _now().difference(kept.at) < _keptLife && (forgotten == null || kept.at.isAfter(forgotten))) {
      return kept.body;
    }
    final Map<String, dynamic> body;
    try {
      body = await _get(url);
    } on AddonException {
      if (kept != null) return kept.body;
      rethrow;
    }
    try {
      // An empty answer isn't worth six hours of an empty row.
      if (file != null && ((body['metas'] as List?)?.isNotEmpty ?? false)) {
        await file.create(recursive: true);
        await file.writeAsString(jsonEncode({'url': url, 'at': _now().millisecondsSinceEpoch, 'body': body}));
      }
    } catch (_) { /* The copy is a convenience. */ }
    return body;
  }

  /// Accepts `stremio://host/...`, a base URL or a manifest URL.
  Future<Addon> add(String input) async {
    var s = input.trim();
    if (s.toLowerCase().startsWith('stremio://')) s = 'https://${s.substring('stremio://'.length)}';
    final u = Uri.tryParse(s);
    if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty) {
      throw AddonException(AddonError.invalid);
    }
    final base = _baseOf(s);
    if (all.any((a) => a.base == base)) throw AddonException(AddonError.duplicate);
    final m = await _get('$base/manifest.json');
    if (!_validManifest(m)) throw AddonException(AddonError.invalid);
    if (all.any((a) => a.id == m['id'])) throw AddonException(AddonError.duplicate);
    final a = Addon(m, base);
    _user.add(a);
    await _save();
    return a;
  }

  Future<void> remove(Addon a) async {
    final i = _user.indexOf(a);
    if (i < 0) return;
    _removedAt[a] = i;
    _user.removeAt(i);
    await _save();
  }

  /// Undo for [remove]: back at its old position.
  Future<void> restore(Addon a) async {
    final i = _removedAt.remove(a);
    if (i == null || all.any((b) => b.id == a.id)) return;
    _user.insert(i.clamp(0, _user.length), a);
    await _save();
  }

  List<Catalog> get catalogs => [for (final a in active) ...a.catalogs];
  List<Catalog> get animeCatalogs => catalogs.where((c) => c.type == 'anime').toList();

  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async {
    final extra = [
      if (search != null) 'search=${Uri.encodeComponent(search)}',
      if (genre != null) 'genre=${Uri.encodeComponent(genre)}',
      if (skip > 0) 'skip=$skip',
    ].join('&');
    final url = '${c.addon.base}/catalog/${_seg(c.type)}/${_seg(c.id)}${extra.isEmpty ? '' : '/$extra'}.json';
    final body = await (c.addon.isDramaWave ? dramaWave.catalog(search: search, skip: skip)
        : search != null ? _get(url) : _recentGet(url, _life, kept: extra.isEmpty));
    return [
      for (final m in (body['metas'] as List?) ?? const [])
        if (m is Map && m['id'] is String)
          (
            id: m['id'] as String,
            type: _titleType(_str(m['type']) ?? c.type),
            name: _str(m['name']) ?? '',
            poster: _str(m['poster']),
            scope: videoScope(m['id'] as String, (provider: c.addon.scopeId, titleId: m['id'] as String)),
            releaseInfo: _str(m['releaseInfo']),
          ),
    ];
  }

  /// From the first active addon serving meta for ([type], [id]); [AddonError.invalid] when none does.
  Future<Meta> meta(String type, String id) async {
    type = _titleType(type);
    final a = active.where((a) => a.serves('meta', type, id)).firstOrNull;
    if (a == null) throw AddonException(AddonError.invalid);
    return _metaFrom(a, type, id);
  }

  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async {
    if (scope == null) return meta(type, id);
    final a = active.where((a) => a.scopeId == scope.provider && a.serves('meta', _titleType(type), id)).firstOrNull;
    if (a == null) throw AddonException(AddonError.invalid);
    return _metaFrom(a, _titleType(type), id);
  }

  static Credits? _credits(Map m) {
    // A list, or one comma-separated string from older addons.
    List<String> names(Object? raw) => [
      for (final n in raw is List ? raw : raw is String ? raw.split(',') : const [])
        if (n is String && n.trim().isNotEmpty) n.trim(),
    ];
    final directors = names(m['director']), cast = names(m['cast']);
    return directors.isEmpty && cast.isEmpty ? null : (directors: directors, cast: cast);
  }

  Future<Meta> _metaFrom(Addon a, String type, String id) async {
    final m = (await (a.isDramaWave ? dramaWave.meta(id)
        : _recentGet('${a.base}/meta/${_seg(type)}/${_seg(id)}.json', _life)))['meta'];
    if (m is! Map) throw AddonException(AddonError.invalid);
    return (
      id: _str(m['id']) ?? id,
      type: _titleType(_str(m['type']) ?? type),
      name: _str(m['name']) ?? '',
      poster: _str(m['poster']),
      background: _str(m['background']),
      logo: _str(m['logo']),
      description: _str(m['description']),
      scope: (provider: a.scopeId, titleId: id),
      releaseInfo: _str(m['releaseInfo']),
      runtime: _str(m['runtime']),
      imdbRating: _str(m['imdbRating']),
      credits: _credits(m),
      genres: [for (final g in (m['genres'] ?? m['genre'] ?? const []) as List) '$g'],
      trailers: {...parseTrailers(m['trailers']), ...parseTrailers(m['trailerStreams'])}.toList(),
      videos: [
        for (final v in (m['videos'] as List?) ?? const [])
          if (v is Map && v['id'] is String)
            (
              id: v['id'] as String,
              title: _str(v['title']) ?? _str(v['name']) ?? '',
              season: _int(v['season']),
              episode: _int(v['episode']),
              released: DateTime.tryParse(_str(v['released']) ?? ''),
              thumbnail: _str(v['thumbnail']),
              // Kitsu titles carry their IMDb episode, which skip timestamps are keyed by.
              imdb: v['imdb_id'] is String
                  ? (id: v['imdb_id'] as String, season: _int(v['imdbSeason']), episode: _int(v['imdbEpisode'])) : null,
            ),
      ],
    );
  }

  List<Addon> streamSources(String type, String videoId) =>
      active.where((a) => a.serves('stream', type, videoId)).toList();

  /// Sources Flick may ask with nobody watching: a Moviepire lookup can open a verification page, so it stays explicit.
  List<Addon> autoSources(String type, String videoId) =>
      streamSources(type, videoId).where((a) => !a.isMoviepire).toList();

  /// Asks every automatic source now, so a lookup made within the stream answers' life finds them ready.
  void warmStreams(String type, String videoId) {
    for (final a in autoSources(type, videoId)) {
      unawaited(streams(a, type, videoId).then<void>((_) {}, onError: (Object _) {}));
    }
  }

  /// Streams Flick can open; `ytId`-only (and other unplayable) entries are dropped.
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async {
    if (a.isMoviepire) return moviepireStreams(type, videoId, owner: Object());
    final body = await (a.isDramaWave ? dramaWave.streams(videoId)
        : _recentGet('${a.base}/stream/${_seg(type)}/${_seg(videoId)}.json', _streamLife));
    return [
      for (final s in (body['streams'] as List?) ?? const [])
        if (s is Map && (s['infoHash'] is String || s['url'] is String || s['externalUrl'] is String))
          (
            name: _str(s['name']),
            title: _str(s['title']) ?? _str(s['description']),
            infoHash: _str(s['infoHash']),
            fileIdx: _int(s['fileIdx']),
            url: _str(s['url']),
            externalUrl: _str(s['externalUrl']),
            trackers: [
              for (final t in (s['sources'] as List?) ?? const [])
                if (t is String && t.startsWith('tracker:')) t.substring('tracker:'.length),
            ],
            filename: _hints(s)['filename'] is String ? _hints(s)['filename'] as String : null,
            headers: switch (_hints(s)['proxyHeaders']) {
              {'request': final Map r} => {
                  for (final e in r.entries)
                    if (e.value is String) '${e.key}': e.value as String,
                },
              _ => const <String, String>{},
            },
            subtitles: _subs(s['subtitles']),
            videoSize: _int(_hints(s)['videoSize']),
            videoHash: _str(_hints(s)['videoHash']),
            bingeGroup: _hints(s)['bingeGroup'] is String ? _hints(s)['bingeGroup'] as String : null,
          ),
    ];
  }

  Future<List<AddonStream>> moviepireStreams(String type, String videoId, {required Object owner}) async {
    final source = await moviepire.resolve(type, videoId, owner: owner);
    return source == null ? [] : [(
      name: 'Moviepire', title: 'Screenfetch · HLS', url: source.url, headers: source.headers,
      infoHash: null, fileIdx: null, externalUrl: null, trackers: const <String>[], filename: null,
      subtitles: const <Subtitle>[], videoSize: null, videoHash: null, bingeGroup: null,
    )];
  }

  static Map _hints(Map s) => s['behaviorHints'] is Map ? s['behaviorHints'] as Map : const {};

  static List<Subtitle> _subs(Object? list) => [
        for (final s in list is List ? list : const [])
          if (s is Map && s['url'] is String)
            (id: _str(s['id']) ?? s['url'] as String, url: s['url'] as String, lang: _str(s['lang']) ?? ''),
      ];

  /// Merged over every active subtitles addon; one addon failing is ignored. The file's hash, size and name
  /// go along as Stremio's extra (`/videoHash=…&videoSize=…&filename=….json`) so addons can match the exact file.
  Future<List<Subtitle>> subtitles(String type, String videoId, {String? hash, int? size, String? filename}) async {
    final extra = [
      if (hash != null) 'videoHash=${Uri.encodeComponent(hash)}',
      if (size != null) 'videoSize=$size',
      if (filename != null) 'filename=${Uri.encodeComponent(filename)}',
    ].join('&');
    final path = '${_seg(type)}/${_seg(videoId)}${extra.isEmpty ? '' : '/$extra'}.json';
    final lists = await Future.wait([
      for (final a in active.where((a) => a.serves('subtitles', type, videoId)))
        _get('${a.base}/subtitles/$path').then((body) => _subs(body['subtitles']), onError: (_) => <Subtitle>[]),
    ]);
    return [for (final l in lists) ...l];
  }
}

final _quality = RegExp(r'\b(2160p|4k|1080p|720p|480p|360p)\b', caseSensitive: false);
final _seeders = RegExp(r'👤\s*(\d+)');
final _sizeTagged = RegExp(r'💾\s*(\d+(?:\.\d+)?\s?[KMGT]i?B)', caseSensitive: false);
final _sizeBare = RegExp(r'\b\d+(?:\.\d+)? ?(?:GB|MB)\b');
final _origin = RegExp('⚙️?\\s*([^\\n]+)');
final _telemetry = RegExp('👤|💾|⚙');
final _hasText = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _emoji = RegExp(
    // ignore: valid_regexps, the lint parses without unicode: true; \p{...} is valid there (pinned by tests).
    r'[\p{Extended_Pictographic}\p{Regional_Indicator}\p{Emoji_Modifier}\u{FE0F}\u{200D}\u{20E3}]',
    unicode: true);

String _noEmoji(String s) => s.replaceAll(_emoji, '').replaceAll(RegExp(r'\s{2,}'), ' ').trim();

StreamInfo describe(AddonStream s) {
  final text = [s.name, s.title].whereType<String>().join('\n');
  final q = _quality.firstMatch(text)?.group(1)!.toLowerCase();
  final origin = _origin.firstMatch(text)?.group(1);
  return (
    quality: q == null ? 'Unknown' : (q == '2160p' || q == '4k' ? '4K' : q),
    seeders: int.tryParse(_seeders.firstMatch(text)?.group(1) ?? ''),
    size: _sizeTagged.firstMatch(text)?.group(1) ?? _sizeBare.firstMatch(text)?.group(0),
    origin: origin == null ? null : _noEmoji(origin),
    lines: [
      // Not the telemetry line, which the fields above carry, nor what's left of a line of flags.
      for (final l in (s.title ?? '').split('\n'))
        if (!_telemetry.hasMatch(l) && _hasText.hasMatch(_noEmoji(l))) _noEmoji(l),
    ],
  );
}

/// Used when a stream names no trackers (Torrentio sends none): with DHT alone the torrent's
/// details never arrived on an emulator in 2 minutes; with these, playback started within 45 s.
// ponytail: a fixed list; fetch a maintained one (e.g. ngosang/trackerslist) if these go stale.
const fallbackTrackers = [
  'udp://tracker.opentrackr.org:1337/announce',
  'udp://open.stealth.si:80/announce',
  'udp://tracker.torrent.eu.org:451/announce',
  'udp://exodus.desync.com:6969/announce',
  'udp://open.demonii.com:1337/announce',
];

String magnetFor(AddonStream s) {
  final firstLine = s.title?.split('\n').first.trim();
  final dn = s.filename ?? (firstLine == null || firstLine.isEmpty ? null : firstLine) ?? s.name ?? '';
  final trackers = s.trackers.isEmpty ? fallbackTrackers : s.trackers;
  return 'magnet:?xt=urn:btih:${s.infoHash!}&dn=${Uri.encodeComponent(dn)}'
      '${trackers.map((t) => '&tr=${Uri.encodeComponent(t)}').join()}';
}

/// Opens [url] outside Flick: Android ACTION_VIEW on `flick/torrent`, or the default browser on Windows.
/// Only http/https; anything else fails like the native side does.
Future<void> openExternal(String url) async {
  if (defaultTargetPlatform != TargetPlatform.windows) {
    return const MethodChannel('flick/torrent').invokeMethod('openExternal', {'url': url});
  }
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    throw PlatformException(code: 'external', message: 'only http/https URLs are allowed');
  }
  // An argument list, never a shell string: the URL cannot inject a command.
  await Process.start('rundll32', ['url.dll,FileProtocolHandler', uri.toString()]);
}

// Snapshots trimmed to the fields Flick reads; Kitsu and Torrentio verified 2026-10-30.
const _bundledManifests = <({String base, bool locked, Map<String, dynamic> manifest})>[
  (
    base: 'https://v3-cinemeta.strem.io',
    locked: true,
    manifest: {
      'id': 'com.linvo.cinemeta',
      'name': 'Cinemeta',
      'version': '3.0.14',
      'resources': ['catalog', 'meta', 'addon_catalog'],
      'types': ['movie', 'series'],
      'idPrefixes': ['tt'],
      'catalogs': [
        {'type': 'movie', 'id': 'top', 'name': 'Popular', 'extra': [{'name': 'genre', 'options': _cinemetaGenres}, {'name': 'search'}, {'name': 'skip'}]},
        {'type': 'series', 'id': 'top', 'name': 'Popular', 'extra': [{'name': 'genre', 'options': [..._cinemetaGenres, 'Reality-TV', 'Talk-Show', 'Game-Show']}, {'name': 'search'}, {'name': 'skip'}]},
        {'type': 'movie', 'id': 'year', 'name': 'New', 'extra': [{'name': 'genre', 'isRequired': true}, {'name': 'skip'}]},
        {'type': 'series', 'id': 'year', 'name': 'New', 'extra': [{'name': 'genre', 'isRequired': true}, {'name': 'skip'}]},
        {'type': 'movie', 'id': 'imdbRating', 'name': 'Featured', 'extra': [{'name': 'genre', 'options': _cinemetaGenres}, {'name': 'skip'}]},
        {'type': 'series', 'id': 'imdbRating', 'name': 'Featured', 'extra': [{'name': 'genre', 'options': [..._cinemetaGenres, 'Reality-TV', 'Talk-Show', 'Game-Show']}, {'name': 'skip'}]},
        {'type': 'series', 'id': 'last-videos', 'name': 'Last videos', 'extra': [{'name': 'lastVideosIds', 'isRequired': true}]},
        {'type': 'series', 'id': 'calendar-videos', 'name': 'Calendar videos', 'extra': [{'name': 'calendarVideosIds', 'isRequired': true}]},
      ],
    },
  ),
  (
    base: 'https://caching.stremio.net/publicdomainmovies.now.sh',
    locked: false,
    manifest: {
      'id': 'org.stremio.pubdomainmovies',
      'name': 'Public Domain Movies',
      'version': '1.0.0',
      'resources': ['catalog', 'stream'],
      'types': ['movie'],
      'idPrefixes': ['tt'],
      'catalogs': [
        {'type': 'movie', 'id': 'publicdomainmovies', 'extra': [{'name': 'skip'}, {'name': 'search'}]},
      ],
    },
  ),
  (
    base: 'https://watchhub.strem.io',
    locked: false,
    manifest: {
      'id': 'org.stremio.watchhub',
      'name': 'WatchHub',
      'version': '1.15.0',
      'resources': ['stream'],
      'types': ['movie', 'series'],
      'idPrefixes': ['tt'],
      'catalogs': [],
    },
  ),
  // Torrent streams for Cinemeta and Kitsu titles. Third-party, not a Stremio
  // official addon; it sends no trackers, so magnetFor adds fallbackTrackers.
  (
    base: 'https://torrentio.strem.fun',
    locked: false,
    manifest: {
      'id': 'com.stremio.torrentio.addon',
      'name': 'Torrentio',
      'version': '0.0.15',
      'resources': [
        {'name': 'stream', 'types': ['movie', 'series', 'anime'], 'idPrefixes': ['tt', 'kitsu']},
      ],
      'types': ['movie', 'series', 'anime'],
      'idPrefixes': ['tt', 'kitsu'],
      'catalogs': [],
    },
  ),
  (
    base: 'https://opensubtitles-v3.strem.io',
    locked: false,
    manifest: {
      'id': 'org.stremio.opensubtitlesv3',
      'name': 'OpenSubtitles v3',
      'version': '1.0.0',
      'resources': ['subtitles'],
      'types': ['movie', 'series'],
      'idPrefixes': ['tt'],
      'catalogs': [],
    },
  ),
  (
    base: 'https://anime-kitsu.strem.fun',
    locked: false,
    manifest: {
      'id': 'com.stremio.kitsu',
      'name': 'Anime Kitsu',
      'resources': ['catalog', 'meta', 'subtitles'],
      'types': ['anime', 'movie', 'series'],
      'idPrefixes': ['kitsu', 'mal', 'anilist', 'anidb'],
      'catalogs': [
        {'type': 'anime', 'id': 'kitsu-anime-trending', 'name': 'Trending', 'extra': [{'name': 'skip'}]},
        {'type': 'anime', 'id': 'kitsu-anime-airing', 'name': 'Airing', 'extra': [{'name': 'genre', 'options': _animeGenres}, {'name': 'skip'}]},
        {'type': 'anime', 'id': 'kitsu-anime-popular', 'name': 'Popular', 'extra': [{'name': 'genre', 'options': _animeGenres}, {'name': 'skip'}]},
        {'type': 'anime', 'id': 'kitsu-anime-rating', 'name': 'Top rated', 'extra': [{'name': 'genre', 'options': _animeGenres}, {'name': 'skip'}]},
        {'type': 'anime', 'id': 'kitsu-anime-list', 'name': 'Kitsu', 'extra': [{'name': 'search', 'isRequired': true}]},
        {'type': 'series', 'id': 'kitsu-anime-last-videos', 'name': 'Latest episodes', 'extra': [{'name': 'skip'}]},
      ],
    },
  ),
  (
    base: 'https://moviepire.sc', locked: false,
    manifest: {
      'id': moviepireId, 'name': 'Moviepire', 'version': '1.0.0',
      'resources': [{'name': 'stream', 'types': ['movie', 'series'], 'idPrefixes': ['tt']}],
      'types': ['movie', 'series'], 'catalogs': [],
    },
  ),
  (
    base: dramaWaveOrigin, locked: false,
    manifest: {
      'id': dramaWaveId, 'name': 'DramaWave', 'version': '1.0.0',
      'resources': ['catalog', 'meta', 'stream'], 'types': ['series'], 'idPrefixes': ['dramawave:'],
      'catalogs': [
        {'type': 'series', 'id': 'popular', 'name': 'Popular', 'extra': [{'name': 'search'}, {'name': 'skip'}]},
      ],
    },
  ),
];

const _cinemetaGenres = [
  'Action', 'Adventure', 'Animation', 'Biography', 'Comedy', 'Crime',
  'Documentary', 'Drama', 'Family', 'Fantasy', 'History', 'Horror',
  'Mystery', 'Romance', 'Sci-Fi', 'Sport', 'Thriller', 'War', 'Western',
];

const _animeGenres = [
  'Action', 'Adventure', 'Comedy', 'Drama', 'Sci-Fi', 'Space', 'Mystery',
  'Magic', 'Supernatural', 'Police', 'Fantasy', 'Sports', 'Romance', 'Cars',
  'Slice of Life', 'Racing', 'Horror', 'Psychological', 'Thriller',
  'Martial Arts', 'Super Power', 'School', 'Ecchi', 'Vampire', 'Historical',
  'Military', 'Dementia', 'Mecha', 'Demons', 'Samurai', 'Harem', 'Music',
  'Parody', 'Shoujo Ai', 'Game', 'Shounen Ai', 'Kids', 'Hentai', 'Yuri',
  'Yaoi', 'Anime Influenced', 'Gender Bender', 'Doujinshi', 'Mahou Shoujo',
  'Mahou Shounen', 'Gore', 'Law', 'Cooking', 'Mature', 'Medical', 'Political',
  'Tokusatsu', 'Youth', 'Workplace', 'Crime', 'Zombies', 'Documentary',
  'Family', 'Food', 'Friendship', 'Tragedy',
];
