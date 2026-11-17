import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flick/companion.dart';

Future<void> until(bool Function() ready) async {
  for (var i = 0; i < 300 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ready(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late Companion receiver, phone;
  late String? receiverDisk, phoneDisk;
  setUp(() async {
    receiverDisk = phoneDisk = null;
    receiver = Companion(read: () async => receiverDisk, write: (v) async { receiverDisk = v; }, discovery: false);
    phone = Companion(read: () async => phoneDisk, write: (v) async { phoneDisk = v; }, discovery: false);
    await receiver.init(receiver: true);
    await phone.init(receiver: false);
  });
  tearDown(() async { await phone.close(); await receiver.close(); });

  Future<void> pair() async {
    await receiver.enable(true);
    receiver.openPairing();
    await phone.connect(CompanionDevice(id: receiver.id, name: receiver.name, host: '127.0.0.1', port: receiver.port));
    await until(() => receiver.pairing != null && phone.pairing != null);
    expect(receiver.pairing!.code, phone.pairing!.code);
    await receiver.confirmPairing(true);
    expect(phone.connected, isFalse);
    await phone.confirmPairing(true);
    await until(() => phone.connected);
  }

  test('receiver is closed by default and pairing requires an open window', () async {
    expect(receiver.enabled, isFalse);
    expect(receiver.port, 0);
    await receiver.enable(true);
    await expectLater(phone.connect(CompanionDevice(id: receiver.id, name: receiver.name,
      host: '127.0.0.1', port: receiver.port)), throwsA(isA<CompanionException>()));
    expect(receiver.phones, isEmpty);
  });

  test('both approve, reconnect authenticates, disconnect leaves player alone', () async {
    var commands = 0;
    receiver.onCommand = (_) async { commands++; return {'ok': true}; };
    await pair();
    receiver.publish({'session': 'video-1', 'title': 'The Kid', 'playing': true});
    await until(() => phone.current['session'] == 'video-1');
    await phone.send('pause', session: 'video-1');
    expect(commands, 1);
    final remembered = phone.devices.single;
    await phone.disconnect();
    expect(commands, 1);
    await phone.connect(remembered);
    await until(() => phone.connected);
    expect(phone.current['title'], 'The Kid');
    expect(receiverDisk, isNotNull);
    expect(phoneDisk, isNotNull);
    await receiver.forgetPhone(receiver.phones.single.id);
    await until(() => !phone.connected);
    await expectLater(phone.connect(remembered), throwsA(isA<CompanionException>()));
  });

  test('rejects stale sessions before dispatch and keeps credentials out of state', () async {
    var commands = 0;
    receiver.onCommand = (_) async { commands++; return {}; };
    await pair();
    receiver.publish({'session': 'new', 'title': 'The Kid', 'token': 'never-send-this', 'url': 'file:///private-file'});
    await until(() => phone.current['session'] == 'new');
    await expectLater(phone.send('seek', session: 'old', args: {'position': 5000}),
      throwsA(isA<CompanionException>()));
    expect(commands, 0);
    expect(phone.current.containsKey('token'), isFalse);
    expect(phone.current.containsKey('url'), isFalse);
    await receiver.enable(false);
    await until(() => !phone.connected);
    expect(receiver.port, 0);
  });

  test('local address checks include mapped IPv4 and reject public/multicast addresses', () {
    for (final host in ['127.0.0.1', '192.168.1.2', '172.16.0.2', '10.0.0.1', '::ffff:192.168.1.2', 'fd00::1', '::1']) {
      expect(companionLocalAddress(InternetAddress(host)), isTrue, reason: host);
    }
    for (final host in ['8.8.8.8', '172.32.0.1', '224.0.0.1', '::ffff:8.8.8.8', '2001:4860:4860::8888']) {
      expect(companionLocalAddress(InternetAddress(host)), isFalse, reason: host);
    }
  });

  test('rejected pairing stores no credentials', () async {
    await receiver.enable(true);
    receiver.openPairing();
    await phone.connect(CompanionDevice(id: receiver.id, name: receiver.name, host: '127.0.0.1', port: receiver.port));
    await until(() => receiver.pairing != null);
    await receiver.confirmPairing(false);
    await until(() => phone.pairing == null);
    expect(receiver.phones, isEmpty);
    expect(phone.devices, isEmpty);
  });

  Future<(WebSocket, StreamIterator<dynamic>, HttpClient)> peer() async {
    final http = HttpClient(context: SecurityContext(withTrustedRoots: false));
    http.badCertificateCallback = (_, _, _) => true;
    final ws = await WebSocket.connect('wss://127.0.0.1:${receiver.port}/companion', customClient: http);
    final messages = StreamIterator(ws.map((m) => jsonDecode(m as String)));
    expect(await messages.moveNext(), isTrue);
    expect(messages.current['kind'], 'hello');
    return (ws, messages, http);
  }

  test('unauthenticated commands and incompatible protocols never dispatch', () async {
    var calls = 0;
    receiver.onCommand = (_) async { calls++; return {}; };
    await receiver.enable(true);
    for (final v in [1, 99]) {
      final (ws, messages, http) = await peer();
      ws.add(jsonEncode({'v': v, 'kind': 'command', 'request': 'x', 'action': 'stop', 'args': {}}));
      expect(await messages.moveNext(), isTrue);
      expect(messages.current['kind'], 'error');
      await messages.cancel(); await ws.close(); http.close(force: true);
    }
    expect(calls, 0);
  });

  test('duplicate request IDs dispatch once and overlapping commands stay connected', () async {
    var calls = 0;
    receiver.onCommand = (_) async { calls++; await Future<void>.delayed(const Duration(milliseconds: 20)); return {}; };
    await pair();
    await phone.disconnect();
    receiver.publish({'session': 's1'});
    final token = jsonDecode(phoneDisk!)['screens'][receiver.id]['token'];
    final (ws, messages, http) = await peer();
    ws.add(jsonEncode({'v': 1, 'kind': 'auth', 'id': phone.id, 'token': token}));
    expect(await messages.moveNext(), isTrue);
    expect(messages.current['kind'], 'connected');
    final command = jsonEncode({'v': 1, 'kind': 'command', 'request': 'same', 'session': 's1', 'action': 'pause', 'args': {}});
    ws.add(command); ws.add(command);
    for (var i = 0; i < 2; i++) {
      expect(await messages.moveNext(), isTrue);
      expect(messages.current['kind'], 'reply');
      expect(messages.current.containsKey('error'), isFalse);
    }
    expect(calls, 1);
    await messages.cancel(); await ws.close(); http.close(force: true);
  });

  test('remembered certificates and credentials survive app restart', () async {
    await pair(); await phone.close(); await receiver.close();
    receiver = Companion(read: () async => receiverDisk, write: (v) async { receiverDisk = v; }, discovery: false);
    phone = Companion(read: () async => phoneDisk, write: (v) async { phoneDisk = v; }, discovery: false);
    await receiver.init(receiver: true); await phone.init(receiver: false);
    expect(receiver.enabled, isTrue);
    await phone.connect(CompanionDevice(id: receiver.id, name: receiver.name, host: '127.0.0.1', port: receiver.port));
    expect(phone.connected, isTrue);
    expect(receiver.pairingOpen, isFalse);
  });

  test('changed receiver certificate requires pairing again', () async {
    await pair(); await phone.disconnect(); await receiver.close();
    final saved = jsonDecode(receiverDisk!) as Map;
    saved.remove('certificate'); saved.remove('key'); receiverDisk = jsonEncode(saved);
    receiver = Companion(read: () async => receiverDisk, write: (v) async { receiverDisk = v; }, discovery: false);
    await receiver.init(receiver: true);
    await expectLater(phone.connect(CompanionDevice(id: receiver.id, name: receiver.name,
      host: '127.0.0.1', port: receiver.port)), throwsA(isA<CompanionException>()));
    expect(phone.connected, isFalse);
  });

  test('another remembered phone requires receiver-approved takeover', () async {
    await pair(); await phone.disconnect();
    final other = Companion(read: () async => null, write: (_) async {}, discovery: false);
    await other.init(receiver: false);
    receiver.openPairing();
    await other.connect(CompanionDevice(id: receiver.id, name: receiver.name, host: '127.0.0.1', port: receiver.port));
    await receiver.confirmPairing(true); await other.confirmPairing(true);
    await until(() => other.connected);
    await expectLater(phone.connect(phone.devices.single), throwsA(isA<CompanionException>()));
    final attempt = phone.connect(phone.devices.single, takeover: true);
    await until(() => receiver.takeover != null);
    expect(other.connected, isTrue);
    receiver.confirmTakeover(true);
    await attempt;
    await until(() => !other.connected);
    expect(phone.connected, isTrue);
    await other.close();
  });

  test('an untrusted screen cannot declare itself connected before pairing approval', () async {
    await receiver.enable(true);
    final saved = jsonDecode(receiverDisk!);
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(saved['certificate']))
      ..usePrivateKeyBytes(utf8.encode(saved['key']));
    final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'v': 1, 'kind': 'connected', 'data': {'session': 'unapproved'}}));
    });
    await expectLater(phone.manual('127.0.0.1', server.port), throwsA(isA<CompanionException>()));
    expect(phone.connected, isFalse);
    expect(phone.devices, isEmpty);
    await server.close(force: true);
  });

  testWidgets('pairing window expires without remembering a phone', (tester) async {
    receiver.openPairing();
    expect(receiver.pairingOpen, isTrue);
    await tester.pump(const Duration(minutes: 2));
    expect(receiver.pairingOpen, isFalse);
    expect(receiver.phones, isEmpty);
  });
}
