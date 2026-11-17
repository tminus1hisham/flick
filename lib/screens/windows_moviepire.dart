import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_windows/webview_windows.dart';

import '../kit/focus.dart';
import '../live/hls_proxy.dart' show fctvMediaConnect;
import '../moviepire_policy.dart';
import '../theme.dart';
import '../widgets.dart';
import '../windows_browser.dart';

/// The route belongs to the lookup, so cancellation never pops a different screen.
class WindowsMoviepire {
  WindowsMoviepire(this.navigator);
  final GlobalKey<NavigatorState> navigator;
  Route<Map<String, Object?>>? _route;
  String? _request;

  Future<Map<String, Object?>?> resolve(Map<String, Object?> args) async {
    if (_route != null) throw PlatformException(code: 'busy');
    final nav = navigator.currentState;
    if (nav == null) throw PlatformException(code: 'unsupported');
    final route = MaterialPageRoute<Map<String, Object?>>(builder: (_) => _Verification(args));
    _route = route;
    _request = args['requestId'] as String;
    try {
      final result = await nav.push(route);
      if (result == null) throw PlatformException(code: 'cancelled');
      if (result['error'] case final String code) throw PlatformException(code: code);
      return result;
    } finally {
      if (identical(_route, route)) { _route = null; _request = null; }
    }
  }

  Future<void> cancel(String request) async {
    final route = _route;
    if (_request == request && route?.navigator != null) route!.navigator!.removeRoute(route);
  }
}

class _Verification extends StatefulWidget {
  const _Verification(this.args);
  final Map<String, Object?> args;
  @override
  State<_Verification> createState() => _VerificationState();
}

class _VerificationState extends State<_Verification> {
  final _browser = WebviewController();
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10)
    ..connectionFactory = ((uri, _, _) => fctvMediaConnect(uri));
  StreamSubscription<Map<String, dynamic>>? _events;
  Future<void>? _initializing;
  late final Future<void> _setup;
  Timer? _timeout;
  bool _ready = false, _finished = false;
  String _frame = '', _agent = '';
  final _candidates = <String>{};
  final _sessions = <String>{};

  @override
  void initState() { super.initState(); _setup = _open(); }

  void _finish(Map<String, Object?> result) {
    if (!mounted || _finished) return;
    _finished = true;
    _http.close(force: true);
    final route = ModalRoute.of(context);
    if (route?.isActive != true) return;
    if (route!.isCurrent) {
      Navigator.pop(context, result);
    } else {
      route.navigator!.removeRoute(route, result);
    }
  }

  Future<void> _open() async {
    _timeout = Timer(const Duration(seconds: 90), () => _finish({'error': 'timeout'}));
    try {
      await ensureWindowsBrowser();
      if (!mounted || _finished) return;
      await (_initializing = _browser.initialize());
      if (!mounted || _finished) return;
      await _browser.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      await _browser.setCacheDisabled(true);
      await _browser.callProtocol('Network.enable');
      await _browser.callProtocol('Network.setBypassServiceWorker', {'bypass': true});
      final version = await _browser.callProtocol('Browser.getVersion');
      _agent = version['userAgent'] as String;
      final tree = await _browser.callProtocol('Page.getFrameTree');
      _frame = tree['frameTree']['frame']['id'] as String;
      _events = _browser.protocolEvents.listen((event) {
        if (event['method'] == 'Fetch.requestPaused') {
          unawaited(_request(Map<String, dynamic>.from(event['params']), event['sessionId'] as String));
        } else if (event['method'] == 'Target.attachedToTarget') {
          unawaited(_attach(Map<String, dynamic>.from(event['params'])));
        }
      });
      await _browser.listenProtocol('Fetch.requestPaused');
      await _browser.listenProtocol('Target.attachedToTarget');
      await _browser.callProtocol('Fetch.enable', {'patterns': [{'urlPattern': '*', 'requestStage': 'Request'}]});
      await _browser.callProtocol('Target.setAutoAttach', {'autoAttach': true, 'waitForDebuggerOnStart': true, 'flatten': true});
      if (!mounted || _finished) return;
      setState(() => _ready = true);
      final a = widget.args;
      final uri = Uri.https('screenfetch4.cyou', a['type'] == 'movie' ? '/embed/movie' : '/embed/tv', {
        'tmdb': '${a['tmdb']}',
        if (a['type'] == 'movie') 'o': 'https://moviepire.sc',
        if (a['type'] == 'series') ...{'season': '${a['season']}', 'episode': '${a['episode']}'},
      });
      await _browser.loadUrl(uri.toString());
    } catch (_) {
      _finish({'error': 'unsupported'});
    }
  }

  /// Provider iframes and workers can live in other renderer processes. Pause them before any script runs.
  Future<void> _attach(Map<String, dynamic> event) async {
    final session = event['sessionId'] as String;
    if (!mounted || _finished || !_sessions.add(session)) return;
    try {
      await _browser.callProtocol('Fetch.enable', {'patterns': [{'urlPattern': '*', 'requestStage': 'Request'}]}, session);
      await _browser.callProtocol('Target.setAutoAttach', {'autoAttach': true, 'waitForDebuggerOnStart': true, 'flatten': true}, session);
      if (!mounted || _finished) return;
      await _browser.callProtocol('Runtime.runIfWaitingForDebugger', {}, session);
    } catch (_) {
      _finish({'error': 'unsupported'});
    }
  }

  Future<void> _request(Map<String, dynamic> event, String session) async {
    final id = event['requestId'] as String;
    try {
      if (!mounted || _finished) return;
      final request = event['request'] as Map;
      final url = request['url'] as String;
      final kind = moviepireRequest(url, document: event['resourceType'] == 'Document', mainFrame: session.isEmpty && event['frameId'] == _frame);
      if (kind == MoviepireRequest.page || kind == MoviepireRequest.resource) {
        await _browser.callProtocol('Fetch.continueRequest', {'requestId': id}, session);
      } else if (kind == MoviepireRequest.token && request['method'] == 'GET') {
        // The dynamic CDN is fetched through the checked, DNS-pinned connector, never the browser's resolver.
        final headers = Map<String, dynamic>.from(request['headers'] as Map);
        final referer = headers.entries.where((e) => e.key.toLowerCase() == 'referer').firstOrNull?.value as String?;
        if (referer != null && moviepireRequest(referer, document: true, mainFrame: true) != MoviepireRequest.page) {
          await _block(id, session); return;
        }
        final cookie = headers.entries.where((e) => e.key.toLowerCase() == 'cookie').firstOrNull?.value as String?;
        final response = await _get(url, {'User-Agent': _agent, 'Referer': ?referer, 'Cookie': ?cookie});
        if (!mounted || _finished) return;
        await _browser.callProtocol('Fetch.fulfillRequest', {'requestId': id, 'responseCode': response.status,
          'responseHeaders': response.headers, 'body': base64Encode(response.bytes)}, session);
      } else {
        await _block(id, session);
        if (kind == MoviepireRequest.media && _candidates.length < 3 && _candidates.add(url)) await _media(url);
      }
    } catch (_) {
      if (mounted && !_finished) await _block(id, session).catchError((Object _) {});
    }
  }

  Future<void> _block(String id, String session) async {
    await _browser.callProtocol('Fetch.failRequest', {'requestId': id, 'errorReason': 'BlockedByClient'}, session);
  }

  Future<({int status, List<Map<String, String>> headers, List<int> bytes})> _get(String url, Map<String, String> headers) async {
    final request = await _http.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
    request.followRedirects = false;
    headers.forEach(request.headers.set);
    final response = await request.close().timeout(const Duration(seconds: 10));
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      if (bytes.length + chunk.length > 262144) throw const FormatException('Response too large');
      bytes.addAll(chunk);
    }
    final responseHeaders = <String, List<String>>{};
    response.headers.forEach((name, values) => responseHeaders[name] = values);
    return (status: response.statusCode, bytes: bytes, headers: moviepireResponseHeaders(responseHeaders,
      decompressed: response.compressionState == HttpClientResponseCompressionState.decompressed));
  }

  Future<void> _media(String url) async {
    final result = await _browser.callProtocol('Network.getCookies', {'urls': [url]});
    final cookies = [for (final c in result['cookies'] as List) '${c['name']}=${c['value']}'].join('; ');
    final headers = {'Referer': 'https://stellarconductornexus.com/', 'User-Agent': _agent,
      if (cookies.isNotEmpty && !cookies.contains(RegExp(r'[\r\n]'))) 'Cookie': cookies};
    final response = await _get(url, headers);
    if (response.status == 200 && utf8.decode(response.bytes, allowMalformed: true)
        .replaceFirst(RegExp(r'^[\uFEFF\s]+'), '').startsWith('#EXTM3U')) {
      _finish({'url': url, 'headers': headers});
    }
  }

  @override
  void dispose() {
    _finished = true;
    _timeout?.cancel();
    _http.close(force: true);
    unawaited(_setup.then((_) async {
      await _events?.cancel();
      final initializing = _initializing;
      if (initializing != null) await initializing.then((_) => _browser.dispose());
    }).catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Moviepire verification')),
    body: Padding(padding: const EdgeInsets.all(FlickTokens.pageGutter), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Finding Moviepire sources. Complete provider verification if requested.', style: FlickTv.body),
        const SizedBox(height: FlickTokens.railGap),
        Expanded(child: _ready ? Webview(_browser, permissionRequested: (_, _, _) => WebviewPermissionDecision.deny) : const Skeleton()),
        FocusFrame.button(semanticLabel: 'Cancel Moviepire lookup', onActivate: () => Navigator.pop(context),
          child: Padding(padding: const EdgeInsets.all(12), child: Text('Cancel', style: FlickTv.body))),
      ],
    )),
  );
}
