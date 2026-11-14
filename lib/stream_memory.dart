import 'addons.dart';
import 'playback.dart' show Playback;
import 'stream_pick.dart';

/// The release a title last played from: its torrent, or its release group at one source.
typedef StreamMark = ({String? hash, String? group, String? source});

/// Tuning values; adjust after device measurements. A stream is remembered once it has been the player's stream this
/// long without being switched away from.
const rememberAfter = Duration(minutes: 2);

/// One key per film or show, so every episode shares its show's mark.
String titleKey(Playback p) {
  var id = p.meta?.id ?? p.videoId;
  if (p.meta == null && p.episode != null) {
    final tails = [if (p.season != null) ':${p.season}:${p.episode}', ':${p.episode}'];
    final tail = tails.where(id.endsWith).firstOrNull;
    if (tail != null) id = id.substring(0, id.length - tail.length);
  }
  return '${p.scope?.provider ?? ''}|${p.type}|$id';
}

/// Null when a stream has nothing to recognise it by later (a plain link).
StreamMark? markOf(AddonStream s, Addon? addon) => s.infoHash == null && s.bingeGroup == null
    ? null
    : (hash: s.infoHash?.toLowerCase(), group: s.bingeGroup, source: addon?.scopeId);

/// The stream in [found] that [mark] names: the same torrent (a season pack serves every episode), otherwise the same
/// release group from the same source.
StreamChoice? remembered(Iterable<StreamChoice> found, StreamMark mark) {
  if (mark.hash != null) {
    final same = found.where((c) => c.stream.infoHash?.toLowerCase() == mark.hash).firstOrNull;
    if (same != null) return same;
  }
  if (mark.group == null) return null;
  return found.where((c) => c.stream.bingeGroup == mark.group && c.addon?.scopeId == mark.source).firstOrNull;
}
