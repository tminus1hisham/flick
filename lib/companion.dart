import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:basic_utils/basic_utils.dart';
import 'package:bonsoir/bonsoir.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

Companion companion = Companion();
const companionStorageKey = 'flickCompanionV1';

class CompanionException implements Exception {
  const CompanionException(this.message);
  final String message;
  @override
  String toString() => message;
}

class CompanionDevice {
  const CompanionDevice({required this.id, required this.name, required this.host, required this.port, this.remembered = false});
  final String id, name, host;
  final int port;
  final bool remembered;
}

typedef CompanionPairing = ({String code, String name, bool approved});
typedef CompanionPhone = ({String id, String name});

String _random() => base64UrlEncode(List.generate(32, (_) => Random.secure().nextInt(256)));
String _hash(String value) => sha256.convert(utf8.encode(value)).toString();
String _fingerprint(X509Certificate cert) => sha256.convert(cert.der).toString();
String _code(String fingerprint, String serverNonce, String phoneNonce) {
  final hex = _hash('$fingerprint:$serverNonce:$phoneNonce').substring(0, 12).toUpperCase();
  return '${hex.substring(0, 4)} ${hex.substring(4, 8)} ${hex.substring(8)}';
}

bool companionLocalAddress(InternetAddress address) {
  if (address.isLoopback) return true;
  final b = address.rawAddress;
  if (b.length == 16 && b.take(10).every((v) => v == 0) && b[10] == 255 && b[11] == 255) {
    return companionLocalAddress(InternetAddress.fromRawAddress(b.sublist(12)));
  }
  if (b.length == 4) {
    return b[0] == 10 || b[0] == 192 && b[1] == 168 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31 || b[0] == 169 && b[1] == 254;
  }
  return b[0] & 0xfe == 0xfc || b[0] == 0xfe && b[1] & 0xc0 == 0x80;
}

Map<String, dynamic> _message(dynamic raw) {
  if (raw is! String || raw.length > 32768) throw const CompanionException('Invalid companion message.');
  final value = jsonDecode(raw);
  if (value is! Map<String, dynamic> || value['v'] != 1) throw const CompanionException('Update Flick on both devices.');
  return value;
}

/// A paired peer is still a network boundary: expose only display data and opaque track IDs.
Map<String, dynamic> _state(Map<String, dynamic> value) {
  final clean = <String, dynamic>{};
  for (final key in const ['session', 'title', 'subtitle', 'type', 'videoId', 'startRequest', 'error']) {
    final text = value[key];
    if (text is String) { clean[key] = text.substring(0, min(text.length, 240)); }
    else if (text != null) { throw const CompanionException('Invalid playback state.'); }
  }
  final poster = value['poster'];
  if (poster is String && poster.length <= 2048) {
    final uri = Uri.tryParse(poster);
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty && !uri.hasQuery) clean['poster'] = poster;
  }
  for (final key in const ['position', 'duration', 'volume']) {
    final number = value[key];
    if (number is num && number.isFinite && number >= 0 && number <= (key == 'volume' ? 100 : 604800000)) { clean[key] = number; }
    else if (number != null) { throw const CompanionException('Invalid playback state.'); }
  }
  for (final key in const ['playing', 'buffering', 'advancing', 'canControl', 'canSeek', 'canNext']) {
    if (value[key] is bool) { clean[key] = value[key]; }
    else if (value[key] != null) { throw const CompanionException('Invalid playback state.'); }
  }
  for (final key in const ['captions', 'audio']) {
    final tracks = value[key];
    if (tracks == null) continue;
    if (tracks is! List) throw const CompanionException('Invalid playback state.');
    clean[key] = [for (final c in tracks.take(100))
      if (c is Map && c['id'] is String && (c['id'] as String).length <= 80 && c['label'] is String)
        {'id': c['id'], 'label': (c['label'] as String).substring(0, min((c['label'] as String).length, 120)), 'selected': c['selected'] == true},
    ];
  }
  return clean;
}

void _send(WebSocket socket, Map<String, dynamic> data) {
  if (socket.readyState == WebSocket.open) socket.add(jsonEncode({'v': 1, ...data}));
}

/// Device-only secrets have their own secure-store record; app backups never read this store.
class Companion extends ChangeNotifier {
  Companion({Future<String?> Function()? read, Future<void> Function(String)? write, bool discovery = true})
      : _read = read ?? (() => const FlutterSecureStorage().read(key: companionStorageKey)),
        _write = write ?? ((value) => const FlutterSecureStorage().write(key: companionStorageKey, value: value)),
        _useDiscovery = discovery;
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  final bool _useDiscovery;
  Map<String, dynamic> _saved = {};
  final _found = <String, CompanionDevice>{};
  final _sockets = <WebSocket>{};
  final _replies = <String, Map<String, dynamic>>{};
  final _requests = <String, Completer<Map<String, dynamic>>>{};
  final _attempts = <DateTime>[];
  Future<void> _writes = Future.value();
  HttpServer? _server;
  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription? _discoveryEvents;
  WebSocket? _client, _controller;
  String? _controllerId;
  _Pair? _pending;
  String? _phoneNonce, _pin;
  CompanionDevice? _target;
  Timer? _pairWindow;
  bool _receiver = false, _ready = false, _closed = false;
  bool connecting = false, discovering = false, connected = false;
  String? error;
  CompanionPairing? pairing;
  String? takeover;
  Completer<bool>? _takeover;
  Map<String, dynamic> current = {};
  Map<String, dynamic> _local = {};
  Future<Map<String, dynamic>> Function(Map<String, dynamic> command)? onCommand;

  String get id => _saved['id'] as String? ?? '';
  String get name => _saved['name'] as String? ?? 'Flick';
  String get deviceName => _target?.name ?? 'Screen';
  bool get ready => _ready;
  bool get enabled => _saved['enabled'] == true;
  bool get pairingOpen => _pairWindow?.isActive == true;
  int get port => _server?.port ?? 0;
  String address = '';
  Map<String, dynamic> get _phones => Map<String, dynamic>.from(_saved['phones'] as Map? ?? {});
  Map<String, dynamic> get _screens => Map<String, dynamic>.from(_saved['screens'] as Map? ?? {});
  List<CompanionPhone> get phones => [for (final e in _phones.entries) (id: e.key, name: e.value['name'] as String)];
  List<CompanionDevice> get devices {
    final all = <String, CompanionDevice>{};
    for (final e in _screens.entries) {
      final d = e.value;
      all[e.key] = CompanionDevice(id: e.key, name: d['name'], host: d['host'], port: d['port'], remembered: true);
    }
    for (final d in _found.values) {
      all[d.id] = CompanionDevice(id: d.id, name: d.name, host: d.host, port: d.port, remembered: _screens.containsKey(d.id));
    }
    return all.values.toList();
  }

  void _changed() { if (!_closed) notifyListeners(); }
  void reportError() => _changed();
  Future<void> _save(Map<String, dynamic> Function() changes) async {
    final work = _writes.then((_) async {
      final next = {..._saved, ...changes()};
      await _write(jsonEncode(next));
      _saved = next;
    });
    _writes = work.catchError((Object _) {});
    await work;
    _changed();
  }

  Future<void> init({required bool receiver, String? defaultName}) async {
    if (_ready) return;
    _receiver = receiver;
    try {
      final raw = await _read();
      if (raw != null) _saved = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (id.isEmpty) await _save(() => {'id': _random(), 'name': defaultName ?? (receiver ? 'Flick screen' : 'Flick phone')});
      _ready = true;
      if (receiver && enabled) await _start();
    } catch (_) { error = 'Phone control could not open its secure storage. Try again in Settings.'; }
    _changed();
  }

  Future<void> enable(bool value) async {
    if (!_receiver || !_ready) throw const CompanionException('Phone control is unavailable.');
    error = null;
    if (value) {
      await _start();
      try { await _save(() => {'enabled': true}); }
      catch (_) { await _stop(); rethrow; }
    } else {
      await _save(() => {'enabled': false});
      await _stop();
    }
    _changed();
  }

  Future<void> rename(String value) async {
    value = value.trim();
    if (value.isEmpty || value.length > 40) throw const CompanionException('Use a name from 1 to 40 characters.');
    await _save(() => {'name': value});
    if (_server != null) await _advertise();
  }

  Future<void> _start() async {
    if (_server != null) return;
    await _networkAccess();
    if (_saved['certificate'] == null) {
      final cert = await compute(_certificate, id);
      await _save(() => cert);
    }
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(_saved['certificate']))
      ..usePrivateKeyBytes(utf8.encode(_saved['key']));
    try { _server = await HttpServer.bindSecure(InternetAddress.anyIPv6, 0, context, v6Only: false); }
    on SocketException { _server = await HttpServer.bindSecure(InternetAddress.anyIPv4, 0, context); }
    _server!.idleTimeout = const Duration(seconds: 15);
    _server!.listen((r) { _accept(r).catchError((Object _) { r.response.close(); }); }, onError: (Object _) {
      error = 'Phone control lost its network connection.'; _changed();
    });
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final hosts = interfaces.expand((i) => i.addresses).where(companionLocalAddress);
    address = hosts.map((a) => '${a.address}:$port').join('\n');
    await _advertise();
  }

  Future<void> _advertise() async {
    if (!_useDiscovery || _server == null) return;
    try {
      await _broadcast?.stop();
      final service = BonsoirService(name: name, type: '_flickctl._tcp', port: port, attributes: {'id': id, 'v': '1'});
      final broadcast = BonsoirBroadcast(service: service, printLogs: false);
      _broadcast = broadcast;
      await broadcast.initialize();
      await broadcast.start();
    } catch (_) { error = 'Discovery is unavailable. Connect using the local address below.'; _changed(); }
  }

  Future<void> discover() async {
    if (!_ready || !_useDiscovery || _discovery != null) return;
    discovering = true; error = null; _changed();
    try {
      await _networkAccess();
      final discovery = BonsoirDiscovery(type: '_flickctl._tcp', printLogs: false);
      _discovery = discovery;
      await discovery.initialize();
      _discoveryEvents = discovery.eventStream!.listen((event) {
        final s = event.service;
        if (s == null) return;
        if (event is BonsoirDiscoveryServiceFoundEvent) s.resolve(discovery.serviceResolver);
        if (event is BonsoirDiscoveryServiceLostEvent) _found.remove(s.attributes['id']);
        if (event is BonsoirDiscoveryServiceResolvedEvent || event is BonsoirDiscoveryServiceUpdatedEvent) {
          final identity = s.attributes['id'], host = s.hostAddress;
          if (identity != null && identity.length <= 100 && identity != id && s.attributes['v'] == '1' && host != null &&
              s.name.length <= 80 && s.port > 0 && s.port <= 65535) {
            _found[identity] = CompanionDevice(id: identity, name: s.name, host: host, port: s.port);
            while (_found.length > 128) { _found.remove(_found.keys.first); }
          }
        }
        _changed();
      }, onError: (Object _) { error = 'Discovery failed. Try a local address instead.'; _changed(); });
      await discovery.start();
    } catch (_) {
      _discovery = null;
      error = 'No discovery access. Allow nearby devices/local network access, or enter a local address.';
    } finally { discovering = false; _changed(); }
  }

  Future<void> stopDiscovery() async {
    await _discoveryEvents?.cancel(); _discoveryEvents = null;
    try { await _discovery?.stop(); } catch (_) { /* Already stopped by the platform. */ }
    _discovery = null;
  }

  void openPairing() {
    closePairing();
    _pairWindow = Timer(const Duration(minutes: 2), closePairing);
    _changed();
  }

  void closePairing() {
    _pairWindow?.cancel(); _pairWindow = null;
    if (_pending != null) { _pending!.socket.close(); _pending = null; pairing = null; }
    _changed();
  }

  Future<void> _accept(HttpRequest request) async {
    final remote = request.connectionInfo?.remoteAddress;
    if (remote == null || !companionLocalAddress(remote) || _sockets.length >= 8 ||
        request.uri.path != '/companion' || request.headers.value('origin') != null || !WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.forbidden; await request.response.close(); return;
    }
    final socket = await WebSocketTransformer.upgrade(request, compression: CompressionOptions.compressionOff);
    socket.pingInterval = const Duration(seconds: 10);
    _sockets.add(socket);
    final nonce = _random();
    String? phoneId;
    var messages = 0;
    final meter = Timer.periodic(const Duration(seconds: 1), (_) => messages = 0);
    var timeout = Timer(const Duration(seconds: 15), () { if (phoneId == null) socket.close(); });
    _send(socket, {'kind': 'hello', 'id': id, 'name': name, 'nonce': nonce});
    socket.asyncMap((raw) async {
      if (++messages > 30) { socket.close(); return; }
      try {
        final m = _message(raw);
        switch (m['kind']) {
          case 'pair':
            _attempts.removeWhere((t) => DateTime.now().difference(t) > const Duration(minutes: 1));
            if (phoneId != null || !pairingOpen || _pending != null || _attempts.length >= 5 ||
                m['id'] is! String || (m['id'] as String).length > 100 || m['name'] is! String ||
                (m['name'] as String).length > 40 || m['nonce'] is! String || (m['nonce'] as String).length != 44) {
              throw const CompanionException('Open Pair a phone on the receiving screen, then try again.');
            }
            _attempts.add(DateTime.now());
            final der = base64Decode((_saved['certificate'] as String).replaceAll(RegExp(r'-----[^-]+-----|\s'), ''));
            final code = _code(sha256.convert(der).toString(), nonce, m['nonce']);
            _pending = _Pair(socket, m['id'], m['name']);
            timeout.cancel();
            timeout = Timer(const Duration(minutes: 2), () { if (phoneId == null && socket != _controller) socket.close(); });
            pairing = (code: code, name: m['name'], approved: false);
            _send(socket, {'kind': 'pairCode'}); _changed();
          case 'confirm':
            final p = _pending;
            if (p == null || p.socket != socket || !pairingOpen) throw const CompanionException('Pairing expired.');
            p.phoneApproved = true;
            if (p.receiverApproved) { phoneId = await _finishPair(p); timeout.cancel(); }
          case 'auth':
            final saved = _phones[m['id']];
            if (phoneId != null || saved is! Map || m['token'] is! String || _hash(m['token']) != saved['hash']) {
              throw const CompanionException('This pairing is no longer valid. Forget this screen and pair again.');
            }
            if (_controller != null && _controller != socket && _controllerId != m['id']) {
              if (m['takeover'] != true || _takeover != null) throw const CompanionException('Another phone is connected. Request takeover to continue.');
              timeout.cancel();
              timeout = Timer(const Duration(seconds: 35), () { socket.close(); });
              final answer = Completer<bool>(); _takeover = answer; takeover = saved['name']; _changed();
              final accepted = await answer.future.timeout(const Duration(seconds: 30), onTimeout: () => false);
              _takeover = null; takeover = null; _changed();
              if (!accepted) throw const CompanionException('Takeover was not approved.');
            }
            if (_phones[m['id']]?['hash'] != _hash(m['token']) || socket.readyState != WebSocket.open) {
              throw const CompanionException('This pairing is no longer valid.');
            }
            phoneId = m['id']; timeout.cancel(); _activate(socket, phoneId!);
          case 'command':
            // Receiver approval may have finished the pairing outside this listener.
            phoneId ??= socket == _controller ? _controllerId : null;
            if (phoneId == null || socket != _controller || !_phones.containsKey(phoneId)) throw const CompanionException('Connect again to control this screen.');
            final requestId = m['request'];
            if (requestId is! String || requestId.length > 100 || m['action'] is! String || m['args'] is! Map) {
              throw const CompanionException('Invalid command.');
            }
            final cacheKey = '$phoneId:$requestId';
            var reply = _replies[cacheKey];
            if (reply == null) {
              try {
                if (m['session'] != _local['session']) throw const CompanionException('Playback changed. Try again.');
                final handler = onCommand;
                if (handler == null) throw const CompanionException('Playback is unavailable.');
                reply = {'kind': 'reply', 'request': requestId, 'data': await handler({...m,
                  '_authorized': () => _controller == socket && _phones.containsKey(phoneId) && socket.readyState == WebSocket.open,
                })};
              } catch (e) {
                reply = {'kind': 'reply', 'request': requestId,
                  'error': e is CompanionException ? e.message : 'The screen could not apply that action.'};
              }
              _replies[cacheKey] = reply;
              while (_replies.length > 128) { _replies.remove(_replies.keys.first); }
            }
            _send(socket, reply);
          default: throw const CompanionException('Invalid companion message.');
        }
      } catch (e) {
        _send(socket, {'kind': 'error', 'message': e is CompanionException ? e.message : 'Invalid companion message.'});
        socket.close();
      }
    }).listen((_) {}, onDone: () {
      timeout.cancel(); meter.cancel(); _sockets.remove(socket);
      if (_controller == socket) { _controller = null; _controllerId = null; }
      if (_pending?.socket == socket) { _pending = null; pairing = null; _changed(); }
    }, onError: (Object _) { socket.close(); });
  }

  void _activate(WebSocket socket, String phoneId) {
    if (_controller != socket) _controller?.close();
    _controller = socket; _controllerId = phoneId;
    _send(socket, {'kind': 'connected', 'data': _local});
  }

  Future<String> _finishPair(_Pair p) async {
    final token = _random();
    await _save(() => {'phones': {..._phones, p.id: {'name': p.name, 'hash': _hash(token)}}});
    if (_pending != p || !pairingOpen || p.socket.readyState != WebSocket.open ||
        _controller != null && _controllerId != p.id) {
      await forgetPhone(p.id); throw const CompanionException('Pairing expired.');
    }
    _send(p.socket, {'kind': 'paired', 'token': token});
    _pending = null; pairing = null; _pairWindow?.cancel(); _pairWindow = null;
    _activate(p.socket, p.id); _changed();
    return p.id;
  }

  Future<void> confirmPairing(bool accept) async {
    if (_receiver) {
      final p = _pending;
      if (p == null) return;
      if (!accept) { closePairing(); return; }
      // An existing controller must approve takeover separately rather than a new pair silently taking control.
      if (_controller != null && _controllerId != p.id) {
        error = 'Disconnect the current phone before pairing another.'; closePairing(); return;
      }
      p.receiverApproved = true;
      pairing = (code: pairing!.code, name: p.name, approved: true); _changed();
      if (p.phoneApproved) await _finishPair(p);
    } else {
      if (!accept) { await disconnect(); return; }
      if (pairing == null || _client == null) return;
      pairing = (code: pairing!.code, name: pairing!.name, approved: true);
      _send(_client!, {'kind': 'confirm'}); _changed();
    }
  }

  void confirmTakeover(bool accept) { if (_takeover?.isCompleted == false) _takeover!.complete(accept); }

  Future<void> manual(String host, int port) => connect(CompanionDevice(id: '', name: 'Flick screen', host: host, port: port));

  Future<void> connect(CompanionDevice device, {bool takeover = false}) async {
    await disconnect();
    connecting = true; error = null; _target = device; _changed();
    final ready = Completer<void>();
    HttpClient? http;
    try {
      await _networkAccess();
      if (!_ready || device.port < 1 || device.port > 65535) throw const CompanionException('Enter a valid local address and port.');
      final addresses = await InternetAddress.lookup(device.host).timeout(const Duration(seconds: 5));
      final local = addresses.where(companionLocalAddress);
      final address = local.where((a) => a.type == InternetAddressType.IPv4).firstOrNull ?? local.firstOrNull;
      if (address == null) throw const CompanionException('Use a screen on your local network.');
      final saved = _screens[device.id];
      _pin = null; _phoneNonce = _random();
      http = HttpClient(context: SecurityContext(withTrustedRoots: false))..connectionTimeout = const Duration(seconds: 8);
      http.badCertificateCallback = (cert, _, _) {
        _pin = _fingerprint(cert);
        return saved == null || saved['pin'] == _pin;
      };
      final socket = await WebSocket.connect(Uri(scheme: 'wss', host: address.address, port: device.port,
        path: '/companion').toString(), customClient: http, compression: CompressionOptions.compressionOff).timeout(const Duration(seconds: 10));
      _client = socket;
      socket.pingInterval = const Duration(seconds: 10);
      var hello = false, authenticated = false;
      socket.asyncMap((raw) async {
        if (_client != socket) return;
        try {
          final m = _message(raw);
          switch (m['kind']) {
            case 'hello':
              if (hello || _pin == null || m['id'] is! String || (m['id'] as String).length > 100 || m['name'] is! String ||
                  (m['name'] as String).length > 80 || m['nonce'] is! String || (m['nonce'] as String).length != 44 ||
                  device.id.isNotEmpty && device.id != m['id']) {
                throw const CompanionException('The screen identity changed. Pair again.');
              }
              hello = true;
              _target = CompanionDevice(id: m['id'], name: m['name'], host: device.host, port: device.port);
              // Manual addresses must also respect an existing certificate pin for the claimed identity.
              final known = _screens[m['id']];
              if (known != null && known['pin'] != _pin) throw const CompanionException('The screen certificate changed. Forget it and pair again.');
              if (known != null) {
                authenticated = true;
                _send(socket, {'kind': 'auth', 'id': id, 'token': known['token'], 'takeover': takeover});
              } else {
                pairing = (code: _code(_pin!, m['nonce'], _phoneNonce!), name: m['name'], approved: false);
                _send(socket, {'kind': 'pair', 'id': id, 'name': name, 'nonce': _phoneNonce});
              }
            case 'pairCode':
              if (!hello || pairing == null) throw const CompanionException('Invalid pairing response.');
              if (!ready.isCompleted) ready.complete(); _changed();
            case 'paired':
              if (pairing?.approved != true || m['token'] is! String || (m['token'] as String).length != 44) throw const CompanionException('Invalid pairing response.');
              final d = _target!;
              await _save(() => {'screens': {..._screens, d.id: {
                'name': d.name, 'host': d.host, 'port': d.port, 'pin': _pin, 'token': m['token'],
              }}});
              pairing = null;
              authenticated = true;
            case 'connected':
              if (!authenticated) throw const CompanionException('Approve pairing on both devices first.');
              if (m['data'] is! Map<String, dynamic>) throw const CompanionException('Invalid playback state.');
              current = _state(m['data']);
              connected = true; connecting = false; pairing = null;
              if (!ready.isCompleted) ready.complete(); _changed();
            case 'state':
              if (connected && m['data'] is Map<String, dynamic>) { current = _state(m['data']); _changed(); }
            case 'reply':
              final request = _requests.remove(m['request']);
              if (request != null) {
                if (m['error'] is String) { request.completeError(CompanionException(m['error'])); }
                else { request.complete(Map<String, dynamic>.from(m['data'] as Map)); }
              }
            case 'error': throw CompanionException(m['message'] is String ? m['message'] : 'Connection rejected.');
            default: throw const CompanionException('Invalid companion response.');
          }
        } catch (e) {
          error = e is CompanionException ? e.message : 'The screen connection failed.';
          if (!ready.isCompleted) ready.completeError(CompanionException(error!));
          socket.close(); _changed();
        }
      }).listen((_) {}, onDone: () {
        if (_client != socket) return;
        if (connected) { error = 'The screen disconnected. Reconnect to check playback.'; }
        else if (pairing != null) { error = 'Pairing expired or was declined. Open Pair a phone and try again.'; }
        _lost();
        if (!ready.isCompleted) ready.completeError(const CompanionException('The screen disconnected.'));
      }, onError: (Object _) { socket.close(); });
      await ready.future.timeout(const Duration(seconds: 40));
    } catch (e) {
      error = e is CompanionException ? e.message : 'Could not connect. Check Wi-Fi, local-network access and Windows Firewall.';
      await _client?.close(); _lost();
      throw CompanionException(error!);
    } finally { http?.close(); connecting = false; _changed(); }
  }

  Future<Map<String, dynamic>> send(String action, {Map<String, dynamic> args = const {}, String? session}) async {
    final socket = _client;
    if (!connected || socket == null) throw const CompanionException('Connect to a screen first.');
    final request = _random(), response = Completer<Map<String, dynamic>>();
    _requests[request] = response;
    _send(socket, {'kind': 'command', 'request': request, 'session': session ?? current['session'], 'action': action, 'args': args});
    try { return await response.future.timeout(const Duration(seconds: 25)); }
    finally { _requests.remove(request); }
  }

  void publish(Map<String, dynamic> state) {
    _local = _state(state);
    final socket = _controller;
    if (socket != null) _send(socket, {'kind': 'state', 'data': _local});
  }

  void _lost() {
    connected = false; pairing = null; _client = null; current = {};
    for (final request in _requests.values) {
      if (!request.isCompleted) request.completeError(const CompanionException('The screen disconnected.'));
    }
    _requests.clear(); _changed();
  }

  Future<void> disconnect() async {
    final socket = _client; _client = null;
    await socket?.close(); _lost();
  }

  Future<void> forget(String screenId) async {
    await _save(() => {'screens': _screens..remove(screenId)});
    if (_target?.id == screenId) await disconnect();
  }

  Future<void> forgetPhone(String phoneId) async {
    await _save(() => {'phones': _phones..remove(phoneId)});
    if (_controllerId == phoneId) { await _controller?.close(); _controller = null; _controllerId = null; }
  }

  Future<void> _stop() async {
    closePairing(); confirmTakeover(false);
    for (final socket in _sockets.toList()) { await socket.close(); }
    _sockets.clear(); _controller = null; _controllerId = null;
    await _server?.close(force: true); _server = null;
    try { await _broadcast?.stop(); } catch (_) { /* Platform already stopped. */ }
    _broadcast = null;
  }

  Future<void> close() async {
    await disconnect(); await stopDiscovery(); await _stop(); _closed = true;
  }

  Future<void> _networkAccess() async {
    if (Platform.isAndroid && await const MethodChannel('flick/companion').invokeMethod<bool>('networkAccess') != true) {
      throw const CompanionException('Allow nearby devices/local network access in Android Settings to connect.');
    }
  }
}

class _Pair {
  _Pair(this.socket, this.id, this.name);
  final WebSocket socket;
  final String id, name;
  bool receiverApproved = false, phoneApproved = false;
}

Map<String, String> _certificate(String id) {
  final pair = CryptoUtils.generateRSAKeyPair(keySize: 2048);
  final privateKey = CryptoUtils.rsaPrivateKeyFromPem(CryptoUtils.encodeRSAPrivateKeyToPem(pair.privateKey as dynamic));
  final publicKey = CryptoUtils.rsaPublicKeyFromPem(CryptoUtils.encodeRSAPublicKeyToPem(pair.publicKey as dynamic));
  final csr = X509Utils.generateRsaCsrPem({'CN': 'Flick-$id'}, privateKey, publicKey);
  return {'certificate': X509Utils.generateSelfSignedCertificate(privateKey, csr, 3650),
    'key': CryptoUtils.encodeRSAPrivateKeyToPem(privateKey)};
}
