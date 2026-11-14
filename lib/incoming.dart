import 'package:flutter/services.dart';

import 'torrent.dart';

/// Links other apps hand Flick ("Open with Flick"). Pure: classifying never connects to anything.
enum IncomingKind { addon, torrent, video, unsupported }

class IncomingLink {
  const IncomingLink(this.kind, this.value, {this.message});
  const IncomingLink.unsupported(String message) : this(IncomingKind.unsupported, '', message: message);

  final IncomingKind kind;

  /// What the viewer is asked about, in full: an https manifest URL, a magnet, a video URL or content: URI.
  final String value;

  /// Why [kind] is [IncomingKind.unsupported].
  final String? message;

  /// The video's name for the player: the URL's file name, else its host.
  String get title {
    if (value.startsWith('content:')) return 'Shared video';
    final u = Uri.tryParse(value);
    final name = u == null || u.pathSegments.isEmpty ? '' : u.pathSegments.last;
    return name.isNotEmpty ? name : (u?.host ?? 'Video');
  }
}

const _cantOpen = "Flick can't open this kind of link.";
final _link = RegExp(r'(magnet:\?|https?://|stremio://)\S+', caseSensitive: false);
const _trailing = '.,;:!?)]}>\'"';

/// `stremio://host/path?query` is the addon's `https://host/path?query`; null for anything else. Never http.
String? stremioToHttps(String s) {
  final t = s.trim();
  if (!t.toLowerCase().startsWith('stremio://')) return null;
  final rest = t.substring('stremio://'.length);
  if (rest.contains('://')) return null;
  final u = Uri.tryParse('https://$rest');
  return u == null || u.host.isEmpty ? null : u.toString();
}

/// Decides what [raw] is: one link as given, or the first link in shared text with words around it.
IncomingLink classifyIncoming(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return const IncomingLink.unsupported('There was nothing to open.');
  if (RegExp(r'\s').hasMatch(s)) {
    final m = _link.firstMatch(s);
    if (m == null) return const IncomingLink.unsupported(_cantOpen);
    s = m.group(0)!;
    while (s.isNotEmpty && _trailing.contains(s[s.length - 1])) {
      s = s.substring(0, s.length - 1);
    }
  }
  final lower = s.toLowerCase();
  if (lower.startsWith('magnet:')) {
    return isMagnet(s) ? IncomingLink(IncomingKind.torrent, s) : const IncomingLink.unsupported("That isn't a valid magnet link.");
  }
  if (lower.startsWith('stremio://')) {
    final https = stremioToHttps(s);
    return https == null ? const IncomingLink.unsupported("That isn't a valid addon link.") : IncomingLink(IncomingKind.addon, https);
  }
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    final u = Uri.tryParse(s);
    if (u == null || u.host.isEmpty) return const IncomingLink.unsupported(_cantOpen);
    if (u.path.toLowerCase().endsWith('.torrent')) {
      return const IncomingLink.unsupported("Flick can't download torrent files from links. Open the .torrent file itself.");
    }
    return IncomingLink(IncomingKind.video, s);
  }
  return const IncomingLink.unsupported(_cantOpen);
}

const _channel = MethodChannel('flick/incoming');

/// The pending link, once: native clears it as it answers. Null when there is none.
Future<IncomingLink?> takeIncoming() async {
  final Map<Object?, Object?>? m;
  try {
    m = await _channel.invokeMapMethod<Object?, Object?>('take');
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  if (m == null) return null;
  final error = m['error'], video = m['video'], link = m['link'];
  if (error is String) return IncomingLink.unsupported(error);
  // A content: video comes only from native, which saw its mime type; shared text never gets here.
  if (video is String) return IncomingLink(IncomingKind.video, video);
  if (link is String) return classifyIncoming(link);
  return null;
}

/// Calls [onArrived] when a link reaches the running app (the activity is single-top).
void listenIncoming(void Function() onArrived) => _channel.setMethodCallHandler((call) async {
      if (call.method == 'arrived') onArrived();
    });

void stopListeningIncoming() => _channel.setMethodCallHandler(null);
