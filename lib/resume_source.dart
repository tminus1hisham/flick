import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'addons.dart';
import 'anime.dart';
import 'history.dart';

ResumeSource? addonResumeSource(AddonStream stream, Addon? addon, {int? file}) {
  if (addon == null) return null;
  if (stream.infoHash case final hash?) {
    return ResumeSource('torrent', hash.toLowerCase(), provider: addon.scopeId, file: file ?? stream.fileIdx);
  }
  // Match fresh links by release metadata; a bare link cannot identify a server safely.
  final identity = stream.videoHash != null || stream.filename != null || stream.title != null || stream.bingeGroup != null
    ? jsonEncode([stream.name, stream.title, stream.filename, stream.bingeGroup, stream.videoHash]) : null;
  if (identity == null || identity.contains('://')) return null;
  return ResumeSource('addon', sha256.convert(utf8.encode(identity)).toString(), provider: addon.scopeId);
}

ResumeSource miruroResumeSource(AnimeVariant variant, AnimeLink link) => ResumeSource('miruro',
  jsonEncode([variant.language, link.server, link.quality, link.kind.name]), provider: variant.provider);

/// A match must name one result from the original provider; release groups alone are not enough.
AddonStream? resumeAddon(Iterable<AddonStream> streams, Addon addon, ResumeSource source) {
  final matches = streams.where((s) {
    final candidate = addonResumeSource(s, addon, file: source.file);
    return candidate == source && (source.kind != 'torrent' || s.fileIdx == null || s.fileIdx == source.file);
  });
  return matches.length == 1 ? matches.single : null;
}
