// Dart port of FctvMedia.kt: the loopback HLS proxy behind LiveProxy.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'fctv.dart';

Map<String, String> _queryValues(String url) {
  final values = <String, String>{};
  for (final item in Uri.parse(url).query.split('&').where((s) => s.isNotEmpty)) {
    final eq = item.indexOf('=');
    values[Uri.decodeQueryComponent(eq < 0 ? item : item.substring(0, eq))] =
        eq < 0 ? '' : Uri.decodeQueryComponent(item.substring(eq + 1));
  }
  return values;
}

String _rot13(String s) => String.fromCharCodes(s.codeUnits.map((c) =>
    c >= 97 && c <= 122 ? (c - 97 + 13) % 26 + 97 : c >= 65 && c <= 90 ? (c - 65 + 13) % 26 + 65 : c));

String _bruDecode(String raw) {
  if (raw.length < 9 || raw.length > 16384) throw const FormatException('Invalid CDN field');
  return utf8.decode(base64.decode(_rot13(Uri.decodeQueryComponent(raw.substring(8)))), allowMalformed: true).trim();
}

/// java.net.URI.getPath: the decoded path. A non-UTF-8 escape stays raw, where Java substitutes U+FFFD.
String _path(String url) {
  final path = Uri.parse(url).path;
  try {
    return Uri.decodeFull(path);
  } on FormatException {
    return path;
  }
}

final _domain = RegExp(r'^[A-Za-z0-9.-]+$');

/// The provider's bundled AS/ID fallback also accepts worldwide CDN entries.
List<String> fctvCdnCandidates(String url, String salt) {
  final query = _queryValues(url);
  if (query['_ctump'] == null || query['_ctuph'] == null || query['_ctutt'] == null) return const [];
  final path = _bruDecode(query['_ctuph']!);
  if (!path.startsWith('/') || path.startsWith('//') || path.contains('#')) throw const FormatException('Invalid CDN path');
  final out = <String>{};
  for (final item in _bruDecode(query['_ctump']!).split(',').take(16)) {
    final entry = item.trim(), at = entry.indexOf('@');
    if (at < 0) throw const FormatException('Invalid CDN entry');
    final region = entry.substring(0, at), colon = region.indexOf(':');
    if (!const ['AS', 'AS-ID', 'WW'].contains((colon < 0 ? region : region.substring(0, colon)).trim())) continue;
    final domain = entry.substring(at + 1).trim();
    if (!_domain.hasMatch(domain) || !domain.contains('.')) throw const FormatException('Invalid CDN domain');
    final target = fctvUrl('https://$domain$path');
    final version = _queryValues(target)['_ver'] ?? '';
    final file = _path(target), name = file.substring(file.lastIndexOf('/') + 1);
    final signature = md5.convert(utf8.encode('$name,$version,$salt')).toString();
    out.add('$target${Uri.parse(target).hasQuery ? '&' : '?'}_s2=$signature');
  }
  return out.toList();
}

final _lines = RegExp(r'\r\n|\r|\n');
final _uriAttribute = RegExp(r'URI="([^"]+)"');

String _trimPlaylistStart(String s) => s.replaceFirst(RegExp('^[﻿ \n\r]+'), '');

String fctvRewritePlaylist(String base, String text, String Function(String) local) {
  if (!_trimPlaylistStart(text).startsWith('#EXTM3U')) throw const FormatException('Invalid playlist');
  String link(String value) => local(fctvUrl(fctvResolve(base, value)));
  return text.split(_lines).map((raw) {
    final line = raw.trim();
    if (line.isEmpty) return '';
    if (!line.startsWith('#')) return link(line);
    return line.replaceAllMapped(_uriAttribute, (m) => 'URI="${link(m[1]!)}"');
  }).join('\n');
}

/// Whether [address] is loopback, private, link-local, multicast or unspecified; IPv4-mapped IPv6 is checked as IPv4.
bool fctvPrivateAddress(InternetAddress address) {
  var b = address.rawAddress;
  if (b.length == 16 && b.take(10).every((x) => x == 0) && b[10] == 255 && b[11] == 255) b = b.sublist(12);
  if (b.length == 4) {
    return b.every((x) => x == 0) || b[0] == 127 || b[0] == 10 || (b[0] == 172 && b[1] & 0xf0 == 16) ||
        (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254) || b[0] & 0xf0 == 0xe0;
  }
  if (b.length != 16) return true;
  return b.every((x) => x == 0) || (b.take(15).every((x) => x == 0) && b[15] == 1) || b[0] == 0xff ||
      (b[0] == 0xfe && b[1] & 0x80 == 0x80) || b[0] & 0xfe == 0xfc;
}

/// Resolves [url]'s host once and rejects private destinations (fctvMediaConnection's check). Connections use
/// only the returned addresses, so a second DNS answer cannot redirect them.
Future<List<InternetAddress>> fctvMediaAddresses(String url) async {
  final uri = Uri.parse(fctvUrl(url));
  if (uri.hasFragment) throw ArgumentError('Invalid media URL');
  final literal = InternetAddress.tryParse(uri.host);
  final all = literal != null ? [literal] : await InternetAddress.lookup(uri.host);
  if (all.isEmpty || all.any(fctvPrivateAddress)) throw ArgumentError('Invalid media host');
  return all;
}

const _ioTimeout = Duration(seconds: 8);

/// Production connector: a checked address, with the URL's host for TLS SNI and certificate checks.
Future<ConnectionTask<Socket>> fctvMediaConnect(Uri uri) async {
  final addresses = await fctvMediaAddresses(uri.toString());
  var cancelled = false;
  Future<Socket> open() async {
    Object failure = const SocketException('No media address');
    for (final address in addresses) {
      if (cancelled) break;
      try {
        final socket = await Socket.connect(address, uri.port, timeout: _ioTimeout);
        if (cancelled) {
          socket.destroy();
          break;
        }
        if (uri.scheme != 'https') return socket;
        // A handshake that stalls must not hold the raw socket forever, nor outlive a cancelled connection.
        final SecureSocket secure;
        try {
          secure = await SecureSocket.secure(socket, host: uri.host, context: liveTrust).timeout(_ioTimeout);
        } catch (_) {
          socket.destroy();
          rethrow;
        }
        if (cancelled) {
          secure.destroy();
          break;
        }
        return secure;
      } on SocketException catch (e) {
        failure = e;
      }
    }
    throw failure;
  }
  return ConnectionTask.fromSocket(open(), () => cancelled = true);
}

typedef FctvConnect = Future<ConnectionTask<Socket>> Function(Uri uri);

class FctvResource {
  const FctvResource(this.url, this.status, this.bytes, this.type, this.range);
  final String url;
  final int status;
  final Uint8List bytes;
  final String type;
  final String? range;
}

final _token = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");
final _range = RegExp(r'^bytes=\d*-\d*$');
final _extension = RegExp(r'^[a-zA-Z0-9]{1,8}$');
final _type = RegExp(r'^[a-zA-Z0-9.+-]+/[a-zA-Z0-9.+-]+$');
final _contentRange = RegExp(r'^bytes \d+-\d+/(\d+|\*)$');
final _origin = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*://[^/?#]*');
const _publicHeaders = {'user-agent', 'origin', 'referer', 'accept', 'accept-language', 'cache-control'};
const _reserved = {'host', 'connection', 'transfer-encoding', 'content-length'};
const _redirects = {301, 302, 303, 307, 308};

/// Only registered playlist resources are exposed on this session's loopback URL.
class FctvMedia implements LiveProxy {
  FctvMedia._(this._root, this._headers, this._salt, this._cdnEnabled, this._server, FctvConnect connect)
      : _client = HttpClient()
          ..userAgent = null
          ..autoUncompress = false
          ..connectionTimeout = _ioTimeout
          ..findProxy = ((_) => 'DIRECT')
          ..connectionFactory = ((uri, _, _) => connect(uri)) {
    // First, so a root URL that cannot be mapped throws before the timer and listener exist.
    url = _local(_root);
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      final now = _clock.elapsed;
      _clients.forEach((socket, progress) {
        if (now - progress > const Duration(seconds: 30)) socket.destroy();
      });
    });
    _server.listen(_accept, onError: (_) {});
  }

  /// A [LiveProxyFactory]. [connect] replaces the private-address-checked connector only in tests.
  static Future<FctvMedia> bind(String root, Map<String, String> headers, String salt, bool cdnEnabled,
      {FctvConnect connect = fctvMediaConnect}) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0, backlog: 8);
    try {
      return FctvMedia._(root, headers, salt, cdnEnabled, server, connect);
    } catch (_) {
      unawaited(server.close());
      rethrow;
    }
  }

  final String _root, _salt;
  final Map<String, String> _headers;
  final bool _cdnEnabled;
  final ServerSocket _server;
  final HttpClient _client;
  final _tokenPath = [for (var i = 0; i < 16; i++) Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  final _clients = <Socket, Duration>{};
  final _clock = Stopwatch()..start();
  // Access order, at most 4096 entries.
  final _resources = <String, String>{};
  late final Timer _watchdog;
  bool _closed = false;
  @override
  late final String url;

  String _local(String target) {
    fctvUrl(target);
    final id = sha256.convert(utf8.encode(target)).toString();
    final path = _path(target), dot = path.lastIndexOf('.');
    final extension = dot < 0 ? 'bin' : path.substring(dot + 1);
    final key = '$id.${_extension.hasMatch(extension) ? extension : 'bin'}';
    _resources.remove(key);
    _resources[key] = target;
    while (_resources.length > 4096) {
      _resources.remove(_resources.keys.first);
    }
    return 'http://127.0.0.1:${_server.port}/$_tokenPath/$key';
  }

  void _accept(Socket client) {
    client.done.ignore();
    // ThreadPoolExecutor(4, 4) with a SynchronousQueue: extra connections are dropped.
    if (_closed || _clients.length >= 4) {
      client.destroy();
      return;
    }
    _clients[client] = _clock.elapsed;
    unawaited(_handle(client));
  }

  Future<void> _handle(Socket client) async {
    try {
      await _serve(client);
    } catch (_) {
      try {
        client.add(latin1.encode('HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'));
        await client.flush();
      } catch (_) {}
    } finally {
      _clients.remove(client);
      try {
        await client.close();
      } catch (_) {}
      client.destroy();
    }
  }

  Future<String> _readHead(Socket client) {
    final head = <int>[], done = Completer<String>();
    late final StreamSubscription<Uint8List> subscription;
    void fail(Object e) {
      if (!done.isCompleted) done.completeError(e);
    }
    subscription = client.listen((data) {
      for (final b in data) {
        if (done.isCompleted) return;
        if (head.length >= 8192) return fail(const FormatException('Request head too large'));
        head.add(b);
        final n = head.length;
        if (n >= 4 && head[n - 4] == 13 && head[n - 3] == 10 && head[n - 2] == 13 && head[n - 1] == 10) {
          done.complete(latin1.decode(head));
        }
      }
    }, onError: fail, onDone: () => fail(const SocketException('Client closed')));
    // Kotlin's 10 s socket read timeout, applied to the whole head.
    return done.future.timeout(const Duration(seconds: 10)).whenComplete(() {
      if (!done.isCompleted) unawaited(subscription.cancel());
    });
  }

  Future<void> _serve(Socket client) async {
    final lines = (await _readHead(client)).split('\r\n');
    final request = lines.first.split(' ');
    if (request.length != 3 || !const ['GET', 'HEAD'].contains(request[0])) throw const FormatException('Bad request');
    final prefix = '/$_tokenPath/';
    String? target;
    if (request[1].startsWith(prefix)) {
      final key = request[1].substring(prefix.length);
      target = _resources.remove(key);
      if (target != null) _resources[key] = target;
    }
    if (target == null) {
      client.add(latin1.encode('HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'));
      await client.flush();
      return;
    }
    final header = lines.skip(1).where((l) => l.toLowerCase().startsWith('range:')).firstOrNull;
    final range = header?.substring(header.indexOf(':') + 1).trim();
    final resource = await _load(target, range);
    final playlist = _trimPlaylistStart(utf8.decode(resource.bytes.take(16).toList(), allowMalformed: true)).startsWith('#EXTM3U');
    final bytes = playlist
        ? utf8.encode(fctvRewritePlaylist(resource.url, utf8.decode(resource.bytes, allowMalformed: true), _local))
        : resource.bytes;
    final type = playlist ? 'application/vnd.apple.mpegurl' : resource.type;
    if (!_type.hasMatch(type)) throw const FormatException('Invalid content type');
    final contentRange = !playlist && resource.range != null && _contentRange.hasMatch(resource.range!) ? resource.range : null;
    final status = contentRange != null ? '206 Partial Content' : '200 OK';
    final extra = contentRange == null ? '' : 'Content-Range: $contentRange\r\n';
    client.add(latin1.encode('HTTP/1.1 $status\r\nContent-Type: $type\r\nContent-Length: ${bytes.length}\r\n'
        'Cache-Control: no-store\r\n${extra}Connection: close\r\n\r\n'));
    if (request[0] == 'GET') {
      for (var offset = 0; offset < bytes.length; offset += 8192) {
        _clients[client] = _clock.elapsed;
        client.add(Uint8List.sublistView(bytes, offset, min(offset + 8192, bytes.length)));
        await client.flush();
      }
    }
    await client.flush();
  }

  Future<FctvResource> _load(String url, [String? range]) async {
    final cdn = _cdnEnabled ? fctvCdnCandidates(url, _salt) : const <String>[];
    final candidates = [if (cdn.isNotEmpty) for (var i = 0; i < 3; i++) cdn[i % cdn.length], url];
    final deadline = _clock.elapsed + const Duration(seconds: 25);
    Object failure = const FctvPlaybackException('media');
    for (final candidate in candidates) {
      if (_closed || _clock.elapsed >= deadline) break;
      try {
        return await _fetch(candidate, range, deadline);
      } on IOException catch (e) {
        failure = e;
      } on TimeoutException catch (e) {
        failure = e;
      } on FctvPlaybackException catch (e) {
        failure = e;
      }
    }
    throw failure;
  }

  Future<FctvResource> _fetch(String url, String? range, Duration deadline) async {
    var target = url;
    for (var attempt = 0; attempt < 5; attempt++) {
      if (_closed) throw StateError('Live proxy closed');
      if (_clock.elapsed >= deadline) throw TimeoutException('Live request timed out');
      final request = await _client.openUrl('GET', Uri.parse(fctvUrl(target)));
      request.done.ignore();
      try {
        if (_closed) throw StateError('Live proxy closed');
        request
          ..followRedirects = false
          ..persistentConnection = false;
        final sameOrigin = _origin.firstMatch(target)?[0] == _origin.firstMatch(_root)?[0];
        _headers.forEach((k, v) {
          if (!sameOrigin && !_publicHeaders.contains(k.toLowerCase())) return;
          if (!_token.hasMatch(k) || v.contains('\r') || v.contains('\n')) throw ArgumentError('Invalid header');
          if (_reserved.contains(k.toLowerCase())) throw ArgumentError('Reserved header');
          request.headers.set(k, v, preserveHeaderCase: true);
        });
        request.headers.set('Accept-Encoding', 'identity', preserveHeaderCase: true);
        final playlist = _path(target).toLowerCase().endsWith('.m3u8');
        if (range != null && !playlist) {
          if (!_range.hasMatch(range) || range == 'bytes=-') throw ArgumentError('Invalid range');
          request.headers.set('Range', range, preserveHeaderCase: true);
        }
        final response = await request.close().timeout(_ioTimeout);
        final status = response.statusCode;
        if (_redirects.contains(status)) {
          final location = response.headers['location']?.last ?? (throw FctvPlaybackException('redirect', status));
          final next = fctvUrl(fctvResolve(target, location));
          if (target.startsWith('https:') && !next.startsWith('https:')) throw ArgumentError('Insecure redirect');
          target = next;
          continue;
        }
        if (status != 200 && status != 206) throw FctvPlaybackException(playlist ? 'playlist' : 'media', status);
        // shortcut: buffer at most 32 MiB per resource, stream bodies if larger segments are needed.
        final limit = playlist ? 4 * 1024 * 1024 : 32 * 1024 * 1024;
        if (response.contentLength > limit) throw ArgumentError('Live resource too large');
        final out = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(_ioTimeout)) {
          if (_closed) throw StateError('Live proxy closed');
          if (_clock.elapsed >= deadline) throw TimeoutException('Live request timed out');
          if (out.length + chunk.length > limit) throw ArgumentError('Live resource too large');
          out.add(chunk);
        }
        if (out.isEmpty) throw const FctvPlaybackException('empty media');
        final type = response.headers['content-type']?.last;
        return FctvResource(target, status, out.takeBytes(), type == null ? 'application/octet-stream' : type.split(';').first,
            response.headers['content-range']?.last);
      } finally {
        request.abort();
      }
    }
    throw const FctvPlaybackException('redirect limit');
  }

  @override
  Future<void> checkPlaylist() async {
    var target = _root;
    for (var depth = 0; depth < 4; depth++) {
      final resource = await _load(target);
      final text = utf8.decode(resource.bytes, allowMalformed: true);
      if (!_trimPlaylistStart(text).startsWith('#EXTM3U')) {
        if (depth == 0 || text.trimLeft().startsWith('<')) throw const FctvPlaybackException('playlist');
        return;
      }
      final lines = text.split(_lines);
      for (final line in lines.where((l) => l.startsWith('#EXT-X-KEY:') || l.startsWith('#EXT-X-MAP:'))) {
        final child = _uriAttribute.firstMatch(line)?[1];
        if (child == null) continue;
        final dependency = await _load(fctvUrl(fctvResolve(resource.url, child)));
        if (line.contains('METHOD=AES-128') && dependency.bytes.length != 16) throw const FormatException('Invalid key');
      }
      final links = lines.map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('#')).toList();
      if (links.isEmpty) throw const FctvPlaybackException('empty playlist');
      final child = text.contains('#EXT-X-STREAM-INF:') ? links.first : links.last;
      target = fctvUrl(fctvResolve(resource.url, child));
    }
    throw const FctvPlaybackException('playlist depth');
  }

  @override
  void close() {
    _closed = true;
    unawaited(_server.close());
    for (final socket in _clients.keys.toList()) {
      socket.destroy();
    }
    _client.close(force: true);
    _watchdog.cancel();
    _resources.clear();
  }
}
