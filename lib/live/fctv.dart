// Dart port of Fctv.kt and LiveMediaSession.kt: the FCTV API client behind the flick/live operations.
// The loopback HLS proxy (FctvMedia.kt) plugs in through LiveProxy.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'aes_ctr.dart';
import 'roots.dart';

/// Only the protobuf wire types used by FCTV; unknown fields are retained or skipped.
class FctvMessage {
  FctvMessage(List<int> bytes) {
    var p = 0;
    List<int> take(int n) {
      if (n < 0 || n > bytes.length - p) throw const FormatException('Truncated message');
      final out = bytes.sublist(p, p + n);
      p += n;
      return out;
    }
    int varint() {
      var value = 0;
      for (var shift = 0; shift <= 63; shift += 7) {
        if (p >= bytes.length) throw const FormatException('Truncated varint');
        final b = bytes[p++] & 255;
        if (shift == 63 && b > 1) throw const FormatException('Varint overflow');
        value |= (b & 127) << shift;
        if (b < 128) return value;
      }
      throw const FormatException('Varint overflow');
    }
    while (p < bytes.length) {
      final tag = varint(), field = tag >>> 3;
      if (field < 1 || field > 536870911) throw const FormatException('Invalid field');
      switch (tag & 7) {
        case 0:
          (_fields[field] ??= []).add(varint());
        case 1:
          take(8);
        case 2:
          final length = varint();
          if (length < 0 || length > bytes.length - p) throw const FormatException('Invalid length');
          (_fields[field] ??= []).add(take(length));
        case 5:
          take(4);
        default:
          throw const FormatException('Unsupported wire type');
      }
    }
  }

  final _fields = <int, List<Object>>{};

  int number(int field) {
    final values = _fields[field];
    if (values == null || values.isEmpty) return 0;
    final value = values.first;
    return value is int ? value : throw const FormatException('Invalid number field');
  }

  List<List<int>> blobs(int field) =>
      [for (final v in _fields[field] ?? const []) v is List<int> ? v : throw const FormatException('Invalid bytes field')];
  List<int> blob(int field) => blobs(field).firstOrNull ?? const [];
  String text(int field) => utf8.decode(blob(field));
  List<FctvMessage> messages(int field) => blobs(field).map(FctvMessage.new).toList();
}

String fctvRot47(String s) =>
    String.fromCharCodes(s.codeUnits.map((c) => c >= 33 && c <= 126 ? (c - 33 + 47) % 94 + 33 : c));

// Raw RFC 3986 components: Dart's Uri normalizes, while the Kotlin works on java.net.URI's raw parts.
final _uriPattern = RegExp(r'^(?:([A-Za-z][A-Za-z0-9+.-]*):)?(?://([^/?#]*))?([^?#]*)(?:\?([^#]*))?(?:#(.*))?$', dotAll: true);
// ponytail: approximates java.net.URI's server-authority host rules (Java also rejects a digit-led top label).
final _hostPort = RegExp(r'^(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)*\.?)(?::\d*)?$');
final _illegal = RegExp(r'[\x00-\x20"<>\\^`{|}\x7f]|%(?![0-9A-Fa-f]{2})');

class _Uri {
  _Uri(this.scheme, this.authority, this.path, this.query, this.fragment);
  factory _Uri.parse(String s) {
    final m = _uriPattern.firstMatch(s)!;
    return _Uri(m[1], m[2], m[3]!, m[4], m[5]);
  }
  final String? scheme, authority, query, fragment;
  final String path;

  bool get userInfo => authority?.contains('@') ?? false;
  /// Empty when the authority is not a valid server authority (java.net.URI then has no host).
  String get host {
    final a = authority ?? '';
    return _hostPort.firstMatch(a.substring(a.lastIndexOf('@') + 1))?[1] ?? '';
  }

  @override
  String toString() => '${scheme == null ? '' : '$scheme:'}${authority == null ? '' : '//$authority'}$path'
      '${query == null ? '' : '?$query'}${fragment == null ? '' : '#$fragment'}';
}

String _removeDots(String path) {
  if (!path.startsWith('/')) return path;
  final segments = path.substring(1).split('/'), out = <String>[];
  for (final s in segments) {
    if (s == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else if (s != '.') {
      out.add(s);
    }
  }
  if (segments.last == '.' || segments.last == '..') out.add('');
  return '/${out.join('/')}';
}

/// RFC 3986 reference resolution on raw components (java.net.URI.resolve without Dart's normalization).
String fctvResolve(String base, String ref) {
  final b = _Uri.parse(base), r = _Uri.parse(ref);
  if (r.scheme != null) return _Uri(r.scheme, r.authority, _removeDots(r.path), r.query, r.fragment).toString();
  if (r.authority != null) return _Uri(b.scheme, r.authority, _removeDots(r.path), r.query, r.fragment).toString();
  if (r.path.isEmpty) return _Uri(b.scheme, b.authority, b.path, r.query ?? b.query, r.fragment).toString();
  final merged = r.path.startsWith('/') ? r.path
      : b.authority != null && b.path.isEmpty ? '/${r.path}'
      : '${b.path.substring(0, b.path.lastIndexOf('/') + 1)}${r.path}';
  return _Uri(b.scheme, b.authority, _removeDots(merged), r.query, r.fragment).toString();
}

String fctvUrl(String raw) {
  final String decoded;
  if (raw.startsWith('http://') || raw.startsWith('https://')) {
    decoded = raw;
  } else {
    if (raw.length <= 8) throw const FormatException('Unavailable stream');
    decoded = fctvRot47(raw).substring(8);
  }
  final uri = _Uri.parse(decoded);
  if (_illegal.hasMatch(decoded) || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty || uri.userInfo) {
    throw const FormatException('Unsupported stream');
  }
  return decoded;
}

/// java.net.URLEncoder: form encoding that keeps `*` and escapes `~`.
String _formEncode(String s) => Uri.encodeQueryComponent(s).replaceAll('~', '%7E').replaceAll('%2A', '*');

String fctvSessionUrl(String url, String session) {
  final uri = _Uri.parse(fctvUrl(url));
  // The app signs HTTPS relay URLs; ordinary HTTP origin streams remain direct.
  if (uri.scheme != 'https' || session.isEmpty) return url;
  final cipher = aesCtr(utf8.encode('a7981cc9eb2f4d19dcfea57b101ecd89'), utf8.encode('8017d3a8f1400d2f'), utf8.encode(session));
  final token = _formEncode(base64.encode(cipher));
  return '${uri.scheme}://${uri.authority}/token-${token}a${uri.path.isEmpty ? '/' : uri.path}${uri.query == null ? '' : '?${uri.query}'}';
}

String fctvPlaylistChild(String url, String text) {
  if (!text.replaceFirst(RegExp('^[﻿ \n\r]+'), '').startsWith('#EXTM3U')) throw const FormatException('Invalid playlist');
  final child = LineSplitter.split(text).map((l) => l.trim()).firstWhere((l) => l.isNotEmpty && !l.startsWith('#'),
      orElse: () => throw StateError('Empty playlist'));
  return fctvUrl(fctvResolve(url, child));
}

final _apiHost = RegExp(r'^apis-data[a-z0-9-]*\.[a-z0-9-]+\.(ru|cfd)$');

String fctvApiOrigin(String raw) {
  final uri = _Uri.parse(fctvUrl(raw));
  if (uri.scheme != 'https' || (uri.path != '' && uri.path != '/') || uri.query != null || uri.fragment != null) {
    throw const FormatException('Invalid API origin');
  }
  // Bootstrap may migrate between these provider domains, never to local/private services. Matching the raw
  // authority also rejects an explicit port.
  if (!_apiHost.hasMatch(uri.authority!)) throw const FormatException('Invalid API host');
  return raw.replaceFirst(RegExp(r'/+$'), '');
}

class FctvPlaybackException implements Exception {
  const FctvPlaybackException(this.stage, [this.status]);
  final String stage;
  final int? status;

  String get userMessage => status == 401 || status == 403
      ? "This channel's video server rejected playback (HTTP $status). Try another channel."
      : status != null
          ? 'The live $stage request failed (HTTP $status). Try again or choose another channel.'
          : 'This channel returned an unsupported live playlist. Try another channel.';

  @override
  String toString() => 'FctvPlaybackException($stage, $status)';
}

/// The loopback HLS proxy for one broadcast (FctvMedia.kt). [url] is the local playlist handed to the player.
abstract interface class LiveProxy {
  String get url;
  /// Preflights the playlist chain; throws [FctvPlaybackException] or an I/O error.
  Future<void> checkPlaylist();
  /// Idempotent; releases the server and any upstream requests.
  void close();
}

/// Creates (binds) a proxy for [root]; the Kotlin constructor `FctvMedia(root, headers, salt, cdnEnabled)`.
typedef LiveProxyFactory = Future<LiveProxy> Function(String root, Map<String, String> headers, String salt, bool cdnEnabled);

/// A checked replacement remains separate until the player confirms it still wants the switch.
class LiveMediaSession {
  LiveProxy? _active, _pending;
  String? _pendingKey;

  void stage(String key, LiveProxy? candidate) {
    cancel();
    _pendingKey = key;
    _pending = candidate;
  }

  void commit(String key) {
    if (_pendingKey != key) throw StateError('Live selection expired');
    _active?.close();
    _active = _pending;
    _pending = null;
    _pendingKey = null;
  }

  void cancel() {
    _pending?.close();
    _pending = null;
    _pendingKey = null;
  }

  void close() {
    cancel();
    _active?.close();
    _active = null;
  }
}

// Fctv.kt builds this from the Android SDK level, release and first ABI; off Android use Android-shaped values.
const fctvUserAgent = 'rbapp/--dg-foth-app-323/3.0.323/android_34_14/Flick_Android_x86_64/UTC/en';
const _bootstrap = 'https://firestore.googleapis.com/v1/projects/rbapp-672ea/databases/(default)/documents/foth_APP_KVS/params_production';
const _timeout = Duration(seconds: 15);
const _limit = 4 * 1024 * 1024;
const _sports = {1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 90};
final _token = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");

SplayTreeMap<String, String> _headerMap() => SplayTreeMap((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

void _checkHeaders(Map<String, String> headers) {
  if (!headers.entries.every((e) => _token.hasMatch(e.key) && !e.value.contains('\r') && !e.value.contains('\n'))) {
    throw const FormatException('Invalid header');
  }
}

// org.json coercions: getString/optString stringify non-strings; a nested config may be an object or its JSON text.
String _str(Object? v) => v is String ? v : jsonEncode(v);
Map<String, Object?>? _object(Object? v) => v is String ? jsonDecode(v) as Map<String, Object?> : v is Map<String, Object?> ? v : null;

/// TLS trust for Live's own connections: the OS roots plus Mozilla's ([mozillaRoots]) where the OS store can be
/// incomplete (Windows, Linux). Null keeps Dart's default context elsewhere.
final SecurityContext? liveTrust = Platform.isWindows || Platform.isLinux
    ? (SecurityContext(withTrustedRoots: true)..setTrustedCertificatesBytes(utf8.encode(mozillaRoots)))
    : null;

/// A direct-stream adapter, independent of FCTV's ads, WebViews and P2P engine. [invoke] mirrors the
/// `flick/live` method channel: same operations, arguments, results and PlatformException codes.
class FctvClient {
  FctvClient({required this.proxy, http.Client? client})
      : _http = client ?? IOClient(HttpClient(context: liveTrust)..connectionTimeout = _timeout);

  final LiveProxyFactory proxy;
  final http.Client _http;
  // Per `session` argument, as in Fctv.kt: each multiview tile stages, commits and stops its own proxy.
  // '' is the single player's. Generations outlive a stopped session so its late results stay rejected.
  final _media = <String, LiveMediaSession>{};
  final _generations = <String, int>{};
  final _clock = Stopwatch()..start();
  Future<void> _queue = Future.value();
  bool _disposed = false;
  Map<String, String>? _mediaHeaders;
  String _cdnSalt = '00';
  bool _cdnEnabled = false;
  String _base = 'https://apis-data10.tcpwe138stya.ru';
  Duration? _configCheckedAt;

  int _bump(String slot) => _generations[slot] = (_generations[slot] ?? 0) + 1;

  /// Operations run one at a time in arrival order; a new selection or stop invalidates that session's pending ones at once.
  Future<Object?> invoke(String method, [Map<Object?, Object?> args = const {}]) {
    final slot = args['session'] as String? ?? '';
    if (method == 'cancelPrepared') {
      _bump(slot);
      _media[slot]?.cancel();
      return Future.value();
    }
    if (method == 'resolve' || method == 'prepare' || method == 'stop') _bump(slot);
    final generation = _generations[slot] ?? 0;
    final result = _queue.then((_) => _run(method, args, slot, generation));
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<Object?> _run(String method, Map<Object?, Object?> args, String slot, int generation) async {
    try {
      if (method != 'stop' && method != 'commit') await _configure();
      final sport = (args['sport'] as num?)?.toInt() ?? 1;
      switch (method) {
        case 'stop':
          _media.remove(slot)?.close();
          return null;
        case 'commit':
          (_media[slot] ?? (throw StateError('Live selection expired'))).commit(args['url'] as String);
          return null;
        case 'events':
          return await _events(sport);
        case 'channels':
          return await _channels(sport, (args['eventId'] as num).toInt());
        case 'resolve' || 'prepare':
          return await _resolve(sport, (args['eventId'] as num).toInt(), (args['id'] as num).toInt(),
              (args['site'] as num).toInt(), slot, generation, method == 'prepare');
      }
      throw ArgumentError('Unknown live operation');
    } catch (e) {
      // The type only, like MainActivity's Log.w: messages can carry signed URLs.
      debugPrint('flick-live: operation=$method failure=${e.runtimeType}');
      if (e is FctvPlaybackException) debugPrint('flick-live: stage=${e.stage} status=${e.status}');
      if (e is FctvPlaybackException) _mediaHeaders = null;
      final code = e is FctvPlaybackException ? 'unsupported'
          : e is IOException || e is TimeoutException || e is http.ClientException ? 'unreachable' : 'unavailable';
      throw PlatformException(code: code, message: switch (e) {
        FctvPlaybackException() => e.userMessage,
        _ when code == 'unreachable' => 'Could not reach the live source. Check your connection and try again.',
        _ => 'This live source is unavailable or has changed.',
      }, details: e is FctvPlaybackException ? {'stage': e.stage, 'status': e.status} : null);
    }
  }

  String _query(Map<String, Object> params) =>
      params.entries.map((e) => '${_formEncode(e.key)}=${_formEncode('${e.value}')}').join('&');

  Future<(Uint8List, String)> _request(String path, [Map<String, Object> params = const {}]) =>
      _fetch(_base + path + (params.isEmpty ? '' : '?${_query(params)}'), _mediaHeaders ?? const {});

  Future<void> _configure() async {
    final now = _clock.elapsed, checked = _configCheckedAt;
    if (_mediaHeaders != null && checked != null && now - checked < const Duration(minutes: 15)) return;
    _configCheckedAt = now;
    try {
      final body = jsonDecode(utf8.decode((await _fetch(_bootstrap)).$1, allowMalformed: true)) as Map;
      _base = fctvApiOrigin(((body['fields'] as Map)['DATA_API'] as Map)['stringValue'] as String);
    } catch (_) {
      // Bootstrap unavailable; retain the last API origin.
      if (_disposed) return;
    }
    _mediaHeaders = null;
    await _headers();
  }

  Future<(Uint8List, String)> _fetch(String url, [Map<String, String> headers = const {}]) async {
    if (_disposed) throw StateError('Live client closed');
    final all = _headerMap()
      ..['User-Agent'] = fctvUserAgent
      ..['Origin'] = 'https://www.rbtv77.com'
      ..addAll(headers);
    final request = http.Request('GET', Uri.parse(url))
      ..followRedirects = false
      ..headers.addAll(all);
    final response = await _http.send(request).timeout(_timeout);
    final rejected = response.statusCode < 200 || response.statusCode > 299;
    if (rejected || (response.contentLength ?? 0) > _limit) {
      unawaited(response.stream.listen(null).cancel());
      throw FormatException(rejected ? 'Live source rejected request' : 'Response too large');
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(_timeout)) {
      if (_disposed) throw StateError('Live client closed');
      if (out.length + chunk.length > _limit) throw const FormatException('Response too large');
      out.add(chunk);
    }
    return (out.takeBytes(), response.headers['rb-session'] ?? '');
  }

  FctvMessage _payload(List<int> bytes) {
    final envelope = FctvMessage(bytes);
    if (envelope.number(2) != 0 || envelope.blob(10).isEmpty) throw const FormatException('Unavailable response');
    return FctvMessage(envelope.blob(10));
  }

  Future<FctvMessage> _versioned(int code, int sport, [int? event]) async {
    final bs = {'code': code, 'sportType': sport, 'stream': true, 'matchId': ?event};
    final versions = _payload((await _request('/api/common/bs', bs)).$1).messages(1);
    final version = versions.where((v) => v.number(1) == code).firstOrNull?.text(2) ?? (throw StateError('Missing version'));
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(version)) throw const FormatException('Invalid version');
    final params = SplayTreeMap<String, Object>.of({'language': 0, 'sportType': sport, 'stream': true, 'matchId': ?event});
    final hash = md5.convert(utf8.encode(_query(params))).toString().substring(0, 6);
    return _payload((await _request('/sfver$hash$version/api/match/${event == null ? 'live' : 'detail'}', params)).$1);
  }

  Future<List<Map<String, Object>>> _events(int sport) async {
    if (!_sports.contains(sport)) throw ArgumentError('Unknown sport');
    final data = await _versioned(100, sport);
    final rows = <Map<String, Object>>[];
    for (final event in data.messages(1)) {
      final id = event.number(1);
      if (id <= 0) continue;
      var name = event.text(19);
      if (name.isEmpty) name = event.messages(30).where((m) => m.number(1) == 0).firstOrNull?.text(2) ?? '';
      if (name.isEmpty) name = 'Event $id';
      final names = event.messages(10).firstOrNull?.messages(3);
      final league = names == null ? '' : (names.where((m) => m.number(1) == 0).firstOrNull ?? names.firstOrNull)?.text(2) ?? '';
      rows.add({'id': id, 'sport': sport, 'name': name, 'league': league, 'start': event.number(3), 'status': event.number(4)});
    }
    int rank(Map<String, Object> e) {
      final status = e['status'] as int;
      return status >= 10 && status <= 9999 ? 0 : status == 0 ? 1 : 2;
    }
    // Stable, like Kotlin's sortedWith: arrival order breaks ties.
    final indexed = rows.indexed.toList()..sort((a, b) {
      final byRank = rank(a.$2).compareTo(rank(b.$2));
      if (byRank != 0) return byRank;
      final byStart = (a.$2['start'] as int).compareTo(b.$2['start'] as int);
      return byStart != 0 ? byStart : a.$1.compareTo(b.$1);
    });
    return [for (final (_, row) in indexed) row];
  }

  Future<List<Map<String, Object>>> _channels(int sport, int event) async {
    if (event <= 0) throw ArgumentError('Invalid event');
    return [
      for (final stream in (await _versioned(102, sport, event)).messages(2))
        if (stream.number(1) > 0) {
          'id': stream.number(1), 'sport': sport, 'eventId': event, 'site': stream.number(9),
          'name': stream.text(3).isEmpty ? 'Channel ${stream.number(1)}' : stream.text(3),
          'available': stream.number(5) == 1 && stream.number(6) == 0,
        },
    ];
  }

  Future<Map<String, String>> _headers() async {
    final cached = _mediaHeaders;
    if (cached != null) return cached;
    final config = jsonDecode(fctvRot47(utf8.decode((await _request('/api/common/params')).$1, allowMalformed: true)))
        as Map<String, Object?>;
    final cdn = _object(config.containsKey('common:cdnSmartLink:app') ? config['common:cdnSmartLink:app'] : config['common:cdnSmartLink']);
    final auth = cdn?['auth'];
    _cdnSalt = auth is Map && auth.containsKey('salt') ? _str(auth['salt']) : '00';
    final enable = cdn?['enable'];
    _cdnEnabled = enable == true || (enable is String && enable.toLowerCase() == 'true');
    final p2p = _object(config['common:p2p:v3']) ?? (throw const FormatException('Missing p2p config'));
    final headers = (p2p['basicConfig'] as Map)['rbHeaders'] as Map;
    final all = _headerMap();
    headers.forEach((key, value) => all[key as String] = _str(value));
    final trd = _object(config['common:web:client'])?['trd'];
    final domains = trd is Map ? trd['iframePlayerDomains'] : null;
    final domain = domains is List && domains.isNotEmpty ? _str(domains.first).trim() : '';
    if (domain.isNotEmpty) {
      final origin = fctvUrl(domain.startsWith('http') ? domain : 'https://$domain').replaceFirst(RegExp(r'/+$'), '');
      all['Referer'] = '$origin/';
      all['Origin'] = origin;
    }
    all['User-Agent'] = fctvUserAgent;
    _checkHeaders(all);
    return _mediaHeaders = all;
  }

  Future<Map<String, Object>> _resolve(int sport, int event, int id, int site, String slot, int generation, bool prepare) async {
    if (event <= 0 || id <= 0 || site < 0) throw ArgumentError('Invalid channel');
    final (body, session) = await _request('/api/stream/detail', {'matchId': event, 'sportType': sport,
      // Empty region fields produce placeholder streams; use the APK's bundled fallback without a location lookup.
      'streamId': id, 'siteType': site, 'continent': 'AS', 'country': 'ID', 'digit': 'foth', 'withOriginal': true});
    final stream = _payload(body).messages(2).firstOrNull ?? (throw StateError('Missing stream'));
    if (stream.number(5) != 1 || stream.number(6) != 0) throw StateError('Unavailable stream');
    final url = fctvSessionUrl(fctvUrl(stream.text(4)), session);
    final all = _headerMap()..addAll(await _headers());
    for (final header in stream.messages(20)) {
      all[header.text(1)] = header.text(2);
    }
    _checkHeaders(all);
    void publish(String key, LiveProxy? candidate) {
      if (_disposed || generation != _generations[slot]) throw StateError('Live selection cancelled');
      final media = _media[slot] ??= LiveMediaSession();
      media.stage(key, candidate);
      if (!prepare) media.commit(key);
    }
    if (!_Uri.parse(url).path.toLowerCase().endsWith('.m3u8')) {
      publish(url, null);
      return {'url': url, 'headers': all};
    }
    final candidate = await proxy(url, all, _cdnSalt, _cdnEnabled);
    try {
      // Preflight and user cancellation leave the active broadcast untouched.
      await candidate.checkPlaylist();
      publish(candidate.url, candidate);
      return {'url': candidate.url, 'headers': const <String, String>{}};
    } catch (_) {
      candidate.close();
      rethrow;
    }
  }

  void dispose() {
    _disposed = true;
    for (final media in _media.values) { media.close(); }
    _media.clear();
    _http.close();
  }
}
