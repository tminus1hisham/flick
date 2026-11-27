import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

const dramaWaveId = 'dev.local.flick.dramawave';
const dramaWaveOrigin = 'https://api.mydramawave.com';

enum DramaWaveAccess { free, locked, unavailable }
enum DramaWaveError { unreachable, timeout, changed, unavailable, locked }

class DramaWaveException implements Exception {
  const DramaWaveException(this.kind);
  final DramaWaveError kind;
  @override
  String toString() => switch (kind) {
    DramaWaveError.unreachable => "Couldn't reach DramaWave. Check your connection or try again later.",
    DramaWaveError.timeout => 'DramaWave took too long to respond. Try again.',
    DramaWaveError.changed => 'DramaWave changed its response. Try again later.',
    DramaWaveError.unavailable => 'This episode is unavailable in Flick.',
    DramaWaveError.locked => 'This episode is locked in DramaWave. Only free episodes play here.',
  };
}

bool _id(Object? value) => value is String && RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(value);
String? _text(Object? value) => value is String && value.trim().isNotEmpty ? value : null;
String? _url(Object? value) {
  if (value is! String) return null;
  final uri = Uri.tryParse(value);
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty ? value : null;
}

/// The official website's anonymous session. No installed-app credentials or unlock requests.
class DramaWave {
  DramaWave({required http.Client client, DateTime Function() now = DateTime.now})
      : _http = client, _now = now;
  final http.Client _http;
  final DateTime Function() _now;
  final _device = List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  String? _key, _secret;
  Future<void>? _session;
  final _access = <String, DramaWaveAccess>{};
  final _cursors = <(String, int), ({String next, String module})>{};
  final _seen = <String, Set<String>>{};
  final _cache = <String, ({DateTime at, Future<Map<String, dynamic>> body})>{};

  DramaWaveAccess? access(String videoId) => _access[videoId];
  void forget() { _cache.clear(); _cursors.clear(); _seen.clear(); }

  Future<Map<String, dynamic>> _send(String path, [Map<String, Object?>? data]) async {
    try {
      // Public web-client request signing, observed in mydramawave.com's 1.2.20 client.
      final signature = md5.convert(utf8.encode('8IAcbWyCsVhYv82S2eofRqK1DF3nNDAv&${_secret ?? 'undefined'}'));
      final request = http.Request(data == null ? 'GET' : 'POST', Uri.parse('$dramaWaveOrigin$path'))
        ..headers.addAll({
          'Origin': 'https://mydramawave.com', 'Referer': 'https://mydramawave.com/',
          'app-name': 'com.dramawave.h5', 'app-version': '1.2.20',
          'device': 'h5', 'device-os': 'android', 'device-id': _device, 'device-hash': _device,
          'Skip-Encrypt': '1', 'language': 'en-US', 'Content-Type': 'application/json',
          'Authorization': 'oauth_signature=$signature,oauth_token=${_key ?? 'undefined'},ts=${_now().millisecondsSinceEpoch}',
        });
      if (data != null) request.body = jsonEncode(data);
      return await (() async {
        final response = await _http.send(request);
        if (response.statusCode != 200) throw const DramaWaveException(DramaWaveError.unreachable);
        final bytes = <int>[];
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > 4 * 1024 * 1024) throw const FormatException();
          bytes.addAll(chunk);
        }
        final body = jsonDecode(utf8.decode(bytes));
        if (body is! Map<String, dynamic>) throw const FormatException();
        return body;
      })().timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const DramaWaveException(DramaWaveError.timeout);
    } on http.ClientException {
      throw const DramaWaveException(DramaWaveError.unreachable);
    } on IOException {
      throw const DramaWaveException(DramaWaveError.unreachable);
    } on FormatException {
      throw const DramaWaveException(DramaWaveError.changed);
    }
  }

  Future<void> _login() => _session ??= (() async {
    try {
      final body = await _send('/h5-api/anonymous/login', {'device_id': _device});
      final data = body['data'];
      if (body['code'] != 200 || data is! Map || data['success'] != true ||
          _text(data['auth_key']) == null || _text(data['auth_secret']) == null) {
        throw const DramaWaveException(DramaWaveError.changed);
      }
      _key = data['auth_key'] as String;
      _secret = data['auth_secret'] as String;
    } catch (_) {
      _session = null;
      rethrow;
    }
  })();

  Future<Map<String, dynamic>> _request(String path, [Map<String, Object?>? data]) async {
    await _login();
    var body = await _send(path, data);
    if (body['code'] == 401) {
      _session = null;
      await _login();
      body = await _send(path, data);
    }
    if (body['code'] == 404) throw const DramaWaveException(DramaWaveError.unavailable);
    if (![0, 200].contains(body['code']) || body['data'] is! Map<String, dynamic>) {
      throw const DramaWaveException(DramaWaveError.changed);
    }
    return body['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _recent(String path) {
    final hit = _cache[path];
    if (hit != null && _now().difference(hit.at) < const Duration(minutes: 10)) return hit.body;
    if (_cache.length >= 100) _cache.remove(_cache.keys.first);
    final body = _request(path);
    _cache[path] = (at: _now(), body: body);
    body.then<void>((_) {}, onError: (Object _) {
      if (identical(_cache[path]?.body, body)) _cache.remove(path);
    });
    return body;
  }

  Future<Map<String, dynamic>> catalog({String? search, int skip = 0}) async {
    final query = search?.trim() ?? '';
    Map<String, dynamic> data;
    var module = '';
    if (skip > 0) {
      final cursor = _cursors[(query, skip)];
      if (cursor == null) return {'metas': <Object>[]};
      module = cursor.module;
      data = await _request(query.isEmpty ? '/h5-api/homepage/v2/tab/feed' : '/h5-api/search/drama',
        query.isEmpty ? {'module_key': module, 'next': cursor.next} : {
          'scence': 'series_tag', 'keyword': query, 'next': cursor.next, 'timestamp': '${_now().millisecondsSinceEpoch}',
        });
    } else if (query.isNotEmpty) {
      data = await _request('/h5-api/search/drama', {
        'scence': 'series_tag', 'keyword': query, 'next': '', 'timestamp': '${_now().millisecondsSinceEpoch}',
      });
    } else {
      final tabs = (await _recent('/h5-api/homepage/v2/tab/list'))['list'];
      if (tabs is! List || tabs.isEmpty || tabs.first is! Map) throw const DramaWaveException(DramaWaveError.changed);
      final tab = tabs.first as Map;
      if (!_id(tab['tab_key']) || tab['position_index'] is! num) throw const DramaWaveException(DramaWaveError.changed);
      final params = Uri(queryParameters: {
        'tab_key': tab['tab_key'] as String, 'position_index': '${tab['position_index']}', 'first': '',
      }).query;
      data = await _recent('/h5-api/homepage/v2/tab/index?$params');
    }
    // The official search omits items for an empty result.
    if (query.isNotEmpty && data['items'] == null && data['page_info'] is Map &&
        (data['page_info'] as Map)['has_more'] == false) { data['items'] = <Object>[]; }
    if (data['items'] is! List) throw const DramaWaveException(DramaWaveError.changed);
    if (skip == 0) {
      if (_seen.length >= 50) { _seen.clear(); _cursors.clear(); }
      _seen[query] = {};
      _cursors.removeWhere((key, _) => key.$1 == query);
      if (query.isEmpty) {
        final recommend = (data['items'] as List).whereType<Map>().where((m) => m['type'] == 'recommend').firstOrNull;
        module = _text(recommend?['module_key']) ?? '';
      }
    }
    final seen = _seen.putIfAbsent(query, () => {});
    final metas = <String, Map<String, Object?>>{};
    void collect(Object? value, [int depth = 0]) {
      if (value is! Map || depth > 8) return;
      final key = value['key'] ?? value['id'];
      if (_id(key) && _text(value['title'] ?? value['name']) != null && !seen.contains('dramawave:$key')) {
        metas.putIfAbsent('dramawave:$key', () => {
          'id': 'dramawave:$key', 'type': 'series', 'name': value['title'] ?? value['name'],
          'poster': _url(value['cover']), 'releaseInfo': 'DramaWave · ${value['episode_count'] ?? ''} episodes',
        });
      }
      final nested = value['module_card'];
      if (nested is Map && nested['items'] is List) { for (final item in nested['items'] as List) { collect(item, depth + 1); } }
      if (value['items'] is List) { for (final item in value['items'] as List) { collect(item, depth + 1); } }
    }
    for (final item in data['items'] as List) { collect(item); }
    final page = data['page_info'];
    if (page is Map && page['has_more'] == true && _text(page['next']) != null && metas.isNotEmpty) {
      _cursors[(query, skip + metas.length)] = (next: page['next'] as String, module: module);
    }
    seen.addAll(metas.keys);
    return {'metas': metas.values.toList()};
  }

  Future<Map<String, dynamic>> _info(String id, {bool fresh = false}) async {
    final parts = id.split(':');
    if (parts.length < 2 || parts.first != 'dramawave' || !_id(parts[1])) throw const DramaWaveException(DramaWaveError.unavailable);
    final path = '/h5-api/drama/info?series_id=${parts[1]}';
    final data = await (fresh ? _request(path) : _recent(path));
    final info = data['info'];
    if (info is! Map<String, dynamic> || info['id'] != parts[1] || info['episode_list'] is! List || _text(info['name']) == null) {
      throw const DramaWaveException(DramaWaveError.changed);
    }
    return info;
  }

  DramaWaveAccess _status(Map episode) => episode['unlock'] != true ? DramaWaveAccess.locked
      : episode['h5_available'] == false ? DramaWaveAccess.unavailable : DramaWaveAccess.free;

  Future<Map<String, dynamic>> meta(String id) async {
    final info = await _info(id);
    final videos = <Map<String, Object?>>[];
    for (final e in info['episode_list'] as List) {
      if (e is! Map || !_id(e['id']) || e['index'] is! int || (e['index'] as int) < 1) continue;
      final videoId = '$id:${e['id']}';
      final status = _access[videoId] = _status(e);
      videos.add({
        'id': videoId, 'season': 1, 'episode': e['index'], 'thumbnail': _url(e['cover']),
        'title': 'Episode ${e['index']}${status == DramaWaveAccess.locked ? ' · Locked' : status == DramaWaveAccess.unavailable ? ' · Unavailable' : ''}',
      });
    }
    if ((info['episode_list'] as List).isNotEmpty && videos.isEmpty) throw const DramaWaveException(DramaWaveError.changed);
    return {'meta': {
      'id': id, 'type': 'series', 'name': info['name'], 'poster': _url(info['cover']),
      'description': info['desc'], 'releaseInfo': 'DramaWave · ${videos.length} episodes',
      'genres': info['series_tag'] is List ? (info['series_tag'] as List).whereType<String>().where((s) => s.isNotEmpty).toList() : <String>[],
      'videos': videos,
    }};
  }

  Future<Map<String, dynamic>> streams(String videoId) async {
    final parts = videoId.split(':');
    if (parts.length != 3 || !_id(parts[2])) throw const DramaWaveException(DramaWaveError.unavailable);
    final info = await _info(videoId, fresh: true);
    final episode = (info['episode_list'] as List).whereType<Map>().where((e) => e['id'] == parts[2]).firstOrNull;
    if (episode == null) throw const DramaWaveException(DramaWaveError.unavailable);
    final status = _access[videoId] = _status(episode);
    if (status == DramaWaveAccess.locked) throw const DramaWaveException(DramaWaveError.locked);
    if (status == DramaWaveAccess.unavailable) throw const DramaWaveException(DramaWaveError.unavailable);
    final url = _url(episode['external_audio_h264_m3u8']) ?? _url(episode['video_url']) ?? _url(episode['m3u8_url']);
    if (url == null) throw const DramaWaveException(DramaWaveError.unavailable);
    return {'streams': [{
      'name': 'DramaWave', 'title': 'Free episode · Adaptive HLS', 'url': url,
      'subtitles': [for (final s in episode['subtitle_list'] is List ? episode['subtitle_list'] as List : const [])
        if (s is Map && _text(s['language']) != null && (_url(s['vtt']) ?? _url(s['subtitle'])) != null)
          {'id': 'dramawave:${s['language']}', 'lang': s['language'], 'url': _url(s['vtt']) ?? _url(s['subtitle'])}],
      'behaviorHints': {'bingeGroup': 'dramawave:${parts[1]}'},
    }]};
  }
}
