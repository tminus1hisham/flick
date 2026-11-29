import 'dart:math';

import 'addons.dart';

/// A stream and the addon that returned it.
typedef StreamChoice = ({AddonStream stream, Addon? addon});

/// Tuning values; adjust after device measurements.
const speedHeadroom = 1.25, minSeeders = 15;

const _qualityRank = {'4K': 50, '2160p': 50, '1080p': 40, '720p': 30, 'Unknown': 25, '480p': 20, '360p': 10};

/// [describe]'s quality label as a comparable rank.
int qualityRank(String quality) => _qualityRank[quality] ?? _qualityRank['Unknown']!;

final _size = RegExp(r'^(\d+(?:\.\d+)?)\s?([KMGT])i?B$', caseSensitive: false);

/// "1.48 GB" as bytes; null when it can't be read.
int? parseSize(String? text) {
  final m = _size.firstMatch(text?.trim() ?? '');
  if (m == null) return null;
  final power = 'KMGT'.indexOf(m[2]!.toUpperCase()) + 1;
  return (double.parse(m[1]!) * (1 << (10 * power))).round();
}

final _hoursMinutes = RegExp(r'^(?:(\d+)\s*h)?\s*(?:(\d+)\s*m(?:in)?)?$', caseSensitive: false);

/// Addon runtimes: "68 min", "1h 30min" or a bare number of minutes.
Duration? parseRuntime(String? text) {
  final s = text?.trim() ?? '';
  final minutes = int.tryParse(s);
  if (minutes != null) return minutes > 0 ? Duration(minutes: minutes) : null;
  final m = _hoursMinutes.firstMatch(s);
  if (s.isEmpty || m == null) return null;
  final d = Duration(hours: int.tryParse(m[1] ?? '') ?? 0, minutes: int.tryParse(m[2] ?? '') ?? 0);
  return d > Duration.zero ? d : null;
}

final _flag = RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true);
final _multi = RegExp(r'\b(multi|dual)\b', caseSensitive: false);
final _neutralFlags = {
  String.fromCharCodes([0x1F1EC, 0x1F1E7]), // GB
  String.fromCharCodes([0x1F1FA, 0x1F1F8]), // US
  String.fromCharCodes([0x1F1EF, 0x1F1F5]), // JP, anime's original audio
};

/// Whether a stream's text only names audio languages an English viewer wouldn't want.
// ponytail: flag heuristic from Torrentio's format; addons don't report audio language reliably.
bool foreignOnly(AddonStream s) {
  final text = [s.name, s.title].whereType<String>().join('\n');
  final flags = _flag.allMatches(text).map((m) => m[0]!).toSet();
  return flags.isNotEmpty && flags.intersection(_neutralFlags).isEmpty && !_multi.hasMatch(text);
}

/// The highest quality rank playback may pick by itself. Metered networks stay at 720p whatever the measured speed,
/// so a fast connection can't spend a data allowance on large files. Android TV reaches 4K only on a measured speed.
int qualityLimit({required bool metered, required bool tv, required int? speed}) =>
    metered ? qualityRank('720p') : tv && speed != null ? qualityRank('4K') : qualityRank('1080p');

/// The viewer's Maximum quality choices, highest first; none saved means automatic.
const maxQualityChoices = ['1080p', '720p', '480p'];

/// Average bytes per second of a stream; null without a known size and runtime.
int? streamBitrate(StreamInfo info, Duration? runtime) {
  final size = parseSize(info.size);
  return size == null || runtime == null || runtime.inSeconds <= 0 ? null : size ~/ runtime.inSeconds;
}

/// Best first: direct links, then torrents; within each, streams that suit this connection, by quality, then (torrents)
/// seeders per GB, so a small, well-seeded file beats a big one, then seeders. External links and torrents with no
/// seeders are dropped. See design/autostream.md.
/// [maxQuality] is the viewer's own cap (one of [maxQualityChoices]); the lower of it and [qualityLimit] wins.
List<StreamChoice> rankStreams(Iterable<StreamChoice> found,
    {Duration? runtime, int? speed, bool metered = false, bool tv = false, bool foreignLast = true, String? maxQuality}) {
  final auto = qualityLimit(metered: metered, tv: tv, speed: speed);
  final limit = maxQuality == null ? auto : min(auto, qualityRank(maxQuality));
  final seen = <Object>{};
  final scored = <({StreamChoice choice, int kind, int group, int quality, int sized, double perGb, int seeders})>[];
  for (final choice in found) {
    final s = choice.stream;
    if (s.externalUrl != null || (s.url == null && s.infoHash == null)) continue;
    if (!seen.add(s.infoHash == null ? s.url! : (s.infoHash!.toLowerCase(), s.fileIdx))) continue;
    final info = describe(s);
    if (s.url == null && info.seeders == 0) continue;
    final quality = qualityRank(info.quality);
    final bitrate = streamBitrate(info, runtime);
    final tooMuch = quality > limit ||
        (speed != null && bitrate != null && bitrate * speedHeadroom > speed) ||
        // Reaching 4K takes a speed known to sustain this file.
        (quality > qualityRank('1080p') && bitrate == null);
    final seeders = info.seeders ?? minSeeders;
    final size = s.url == null ? parseSize(info.size) : null;
    // With a measured speed, a stream that can't be shown to fit ranks behind one that can.
    final unproven = speed != null && bitrate == null;
    final group = tooMuch ? 3 : foreignLast && foreignOnly(s) ? 2 : unproven || (s.url == null && seeders < minSeeders) ? 1 : 0;
    scored.add((choice: choice, kind: s.url == null ? 1 : 0, group: group,
        quality: tooMuch ? -quality : quality, sized: size == null || size == 0 ? 1 : 0,
        perGb: size == null || size == 0 ? 0 : seeders * (1 << 30) / size, seeders: seeders));
  }
  scored.sort((a, b) {
    for (final (x, y) in <(num, num)>[(a.kind, b.kind), (a.group, b.group), (b.quality, a.quality), (a.sized, b.sized),
        (b.perGb, a.perGb), (b.seeders, a.seeders)]) {
      if (x != y) return x.compareTo(y);
    }
    return 0;
  });
  return [for (final s in scored) s.choice];
}

/// A new speed sample blended into the saved estimate: up at once, down slowly. A session's rate is limited by that
/// torrent's swarm as well as the connection, so one poor swarm mustn't hold quality down for the next film.
int blendSpeed(int? saved, int sample) =>
    saved == null || sample >= saved ? sample : (saved * 3 + sample) ~/ 4;
