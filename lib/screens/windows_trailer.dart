import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_windows/webview_windows.dart';

import '../theme.dart';
import '../trailers.dart' show Trailer;
import '../widgets.dart';
import '../windows_browser.dart';

/// A fixed page; addon strings are JSON data, never executable HTML.
String windowsTrailerHtml(Trailer trailer, String background) {
  final source = jsonEncode(trailer.source).replaceAll('<', r'\u003c');
  final script = trailer.youtube ? '''
var player;
function onYouTubeIframeAPIReady(){
  player=new YT.Player('player',{width:'100%',height:'100%',videoId:$source,
    playerVars:{playsinline:1,controls:1,autoplay:0,origin:'https://dev.local.flick'},
    events:{onReady:function(e){e.target.mute();e.target.playVideo();},
      onStateChange:function(e){if(e.data===1)send('playing');if(e.data===2)send('paused');if(e.data===0)send('ended');},
      onError:function(){send('error');},onAutoplayBlocked:function(){send('blocked');}}});
}
var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';document.head.appendChild(tag);
''' : '''
var player=document.createElement('video');player.controls=true;player.muted=true;player.autoplay=true;player.playsInline=true;
player.style='width:100%;height:100%;object-fit:contain';player.src=$source;document.getElementById('player').appendChild(player);
['playing','pause','ended','error'].forEach(function(e){player.addEventListener(e,function(){send(e==='pause'?'paused':e);});});
player.play().catch(function(){send('blocked');});
''';
  return '''<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#player{margin:0;width:100%;height:100%;overflow:hidden;background:$background}</style>
</head><body><div id="player"></div><script>
function send(e){window.chrome.webview.postMessage(e);} $script
</script></body></html>''';
}

class WindowsTrailer extends StatefulWidget {
  const WindowsTrailer(this.trailer, {required this.onEvent, super.key});
  final Trailer trailer;
  final ValueChanged<String> onEvent;
  @override
  State<WindowsTrailer> createState() => _WindowsTrailerState();
}

class _WindowsTrailerState extends State<WindowsTrailer> with WidgetsBindingObserver {
  final _browser = WebviewController();
  StreamSubscription<dynamic>? _messages;
  Timer? _timeout;
  Directory? _files, _root;
  Future<void>? _initializing;
  late final Future<void> _setup;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setup = _open();
  }

  void _event(String event) {
    if (!mounted) return;
    if (event != 'paused') _timeout?.cancel();
    widget.onEvent(event);
  }

  Future<void> _open() async {
    try {
      await ensureWindowsBrowser();
      if (!mounted) return;
      await (_initializing = _browser.initialize());
      if (!mounted) return;
      await _browser.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      await _browser.setBackgroundColor(FlickTokens.background);
      if (!mounted) return;
      // A real HTTPS origin supplies YouTube's required referrer without a hosted page.
      final root = _root = Directory('${(await getTemporaryDirectory()).path}/flick-previews');
      await root.create(recursive: true);
      final files = _files = await root.createTemp('preview-');
      final background = '#${FlickTokens.background.toARGB32().toRadixString(16).substring(2)}';
      await File('${files.path}/index.html').writeAsString(windowsTrailerHtml(widget.trailer, background));
      if (!mounted) { await _deleteFiles(); return; }
      await _browser.addVirtualHostNameMapping('dev.local.flick', files.path, WebviewHostResourceAccessKind.denyCors);
      _messages = _browser.webMessage.listen((event) {
        if (event is String && const {'playing', 'paused', 'ended', 'error', 'blocked'}.contains(event)) _event(event);
      });
      _timeout = Timer(const Duration(seconds: 12), () => _event('blocked'));
      setState(() => _ready = true);
      await _browser.loadUrl('https://dev.local.flick/index.html');
    } catch (_) {
      _event('error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _ready) {
      unawaited(_browser.executeScript('document.querySelectorAll("video").forEach(v=>{v.muted=true;v.pause();});'
        'if(typeof player!=="undefined"&&player.pauseVideo){player.mute();player.pauseVideo();}').catchError((Object _) {}));
    }
  }

  Future<void> _deleteFiles() async {
    final files = _files, root = _root;
    if (files != null && root != null && files.parent.absolute.path == root.absolute.path && await files.exists()) {
      await files.delete(recursive: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timeout?.cancel();
    unawaited(_setup.then((_) async {
      await _messages?.cancel();
      final initializing = _initializing;
      if (initializing != null) await initializing.then((_) => _browser.dispose()).catchError((Object _) {});
      await _deleteFiles();
    }).catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ready
      ? Webview(_browser, permissionRequested: (_, _, _) => WebviewPermissionDecision.deny)
      : const Skeleton();
}
