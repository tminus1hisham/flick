import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const moviepireId = 'dev.local.flick.moviepire';
const moviepireKey = '90b2cae8d7161e8ba0f3836240d7d352';
typedef MoviepireSource = ({String url, Map<String, String> headers});

class MoviepireException implements Exception {
  const MoviepireException(this.message, {this.cancelled = false});
  final String message;
  /// The viewer backed out, which isn't a failure to report.
  final bool cancelled;
  @override
  String toString() => message;
}

const _cancelled = MoviepireException('Moviepire lookup was cancelled.', cancelled: true);

/// The canonical identity stays in Flick; only provider lookup uses TMDB IDs.
({String imdb, int? season, int? episode})? moviepireIdentity(String type, String id) {
  final match = RegExp(r'^(tt[0-9]+)(?::([0-9]+):([1-9][0-9]*))?$').firstMatch(id);
  if (match == null || (type != 'movie' && type != 'series')) return null;
  if ((type == 'movie') != (match[2] == null)) return null;
  final season = match[2] == null ? null : int.tryParse(match[2]!);
  final episode = match[3] == null ? null : int.tryParse(match[3]!);
  if (type == 'series' && (season == null || episode == null)) return null;
  return (imdb: match[1]!, season: season, episode: episode);
}

bool moviepireMediaUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
      uri.userInfo.isEmpty && !uri.hasFragment && (!uri.hasPort || uri.port == 443) &&
      uri.path.startsWith('/pl/') && uri.path.endsWith('/master.m3u8');
}

/// Requests are owned by their route, so Back cannot open a late verification page.
class Moviepire {
  Moviepire({required http.Client client}) : _http = client;
  final http.Client _http;
  static const channel = MethodChannel('flick/moviepire');
  static Future<Map<String, Object?>?> Function(Map<String, Object?>)? desktopResolve;
  static Future<void> Function(String)? desktopCancel;
  final _requests = <Object, String>{};

  Future<MoviepireSource?> resolve(String type, String videoId, {required Object owner}) async {
    final identity = moviepireIdentity(type, videoId);
    if (identity == null) return null;
    if (_requests.containsKey(owner)) throw const MoviepireException('A Moviepire lookup is already open.');
    final request = '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    _requests[owner] = request;
    void check() {
      if (_requests[owner] != request) throw _cancelled;
    }
    try {
      final uri = Uri.https('api.themoviedb.org', '/3/find/${identity.imdb}',
        {'api_key': moviepireKey, 'external_source': 'imdb_id'});
      final response = await _http.get(uri).timeout(const Duration(seconds: 15));
      check();
      if (response.statusCode != 200) throw const MoviepireException('Moviepire title lookup failed. Try again.');
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final results = body is Map ? body[type == 'movie' ? 'movie_results' : 'tv_results'] : null;
      if (results is! List) throw const FormatException('Missing title results');
      if (results.isEmpty) return null;
      // Do not silently choose between ambiguous external-ID matches.
      if (results.length != 1 || results.single is! Map) throw const FormatException('Ambiguous title');
      final id = (results.single as Map)['id'];
      if (id is! int || id <= 0) throw const FormatException('Invalid TMDB ID');
      final args = <String, Object?>{
        'requestId': request, 'type': type, 'tmdb': id,
        if (identity.season != null) 'season': identity.season,
        if (identity.episode != null) 'episode': identity.episode,
      };
      final media = await (defaultTargetPlatform == TargetPlatform.windows && desktopResolve != null
          ? desktopResolve!(args) : channel.invokeMapMethod<String, dynamic>('resolve', args)).timeout(const Duration(minutes: 2));
      check();
      if (media == null || media['url'] is! String || !moviepireMediaUrl(media['url'] as String) || media['headers'] is! Map) {
        throw const FormatException('Invalid media response');
      }
      final headers = <String, String>{};
      for (final entry in (media['headers'] as Map).entries) {
        if (entry.key is! String || entry.value is! String ||
            !const ['Referer', 'User-Agent', 'Cookie'].contains(entry.key) ||
            (entry.value as String).contains(RegExp(r'[\r\n]'))) {
          throw const FormatException('Invalid media headers');
        }
        headers[entry.key as String] = entry.value as String;
      }
      return (url: media['url'] as String, headers: headers);
    } on TimeoutException {
      throw const MoviepireException('Moviepire took too long. Try again.');
    } on FormatException {
      throw const MoviepireException('Moviepire returned an unsupported response. Try another source.');
    } on http.ClientException {
      throw const MoviepireException('Could not reach Moviepire. Check your connection and retry.');
    } on MissingPluginException {
      throw const MoviepireException('Moviepire requires a supported system browser.');
    } on PlatformException catch (e) {
      if (e.code == 'cancelled') throw _cancelled;
      throw MoviepireException(switch (e.code) {
        'busy' => 'Another Moviepire lookup is open. Finish or cancel it first.',
        'timeout' => 'Moviepire took too long. Try again.',
        'unsupported' => defaultTargetPlatform == TargetPlatform.windows
            ? 'Install or update Microsoft Edge WebView2 Runtime to use Moviepire.'
            : 'Update Android System WebView to use Moviepire.',
        _ => 'Moviepire could not resolve a playable source. Retry or choose another source.',
      });
    } finally {
      if (_requests[owner] == request) {
        _requests.remove(owner);
        await _cancel(request);
      }
    }
  }

  Future<void> cancel(Object owner) async {
    final request = _requests.remove(owner);
    if (request != null) await _cancel(request);
  }

  Future<void> _cancel(String request) async {
    try {
      if (defaultTargetPlatform == TargetPlatform.windows && desktopCancel != null) {
        await desktopCancel!(request);
        return;
      }
      await channel.invokeMethod<void>('cancel', {'requestId': request});
    } on PlatformException { /* The Activity may already be destroyed. */
    } on MissingPluginException { /* No native session exists. */ }
  }
}
