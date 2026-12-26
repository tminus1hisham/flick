import 'dart:math';

import 'package:http/http.dart' as http;

import 'data_saver.dart';
import 'state.dart';
import 'torrent.dart';

/// Bytes per second measured by [measureLink] this session; null until it succeeds.
int? linkSpeed;

final _testUrl = Uri.parse('https://speed.cloudflare.com/__down?bytes=25000000');

/// Times a short download at app start, so the first pick on a new network already knows its speed.
/// Never on metered networks (they stay at 720p and the data is the viewer's) or offline. Failures are silent.
Future<void> measureLink({http.Client? client, Duration window = const Duration(seconds: 3)}) async {
  if (await networkMetered() || !await networkOnline()) return;
  final c = client ?? http.Client();
  try {
    final res = await c.send(http.Request('GET', _testUrl)).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return;
    final watch = Stopwatch();
    var bytes = 0;
    // The clock starts at the first chunk, so connection setup doesn't count against the speed.
    await for (final chunk in res.stream.timeout(window)) {
      if (!watch.isRunning) {
        watch.start();
        continue;
      }
      bytes += chunk.length;
      if (watch.elapsed >= window) break;
    }
    final ms = watch.elapsedMilliseconds;
    if (bytes > 0 && ms > 0) linkSpeed = bytes * 1000 ~/ ms;
  } catch (_) {
    // No measurement: ranking falls back to the saved playback speed.
  } finally {
    if (client == null) c.close();
  }
}

/// The highest HLS variant worth opening, in bits per second, or null for no limit. The link test measures what a direct
/// stream gets; the saved figure is what torrents reached, so it only stands in on a metered network, never tested.
int? hlsLimit({required bool metered}) {
  final speed = metered ? settings.savedSpeed(metered: true) : linkSpeed;
  final fits = speed == null ? null : speed * 8 * 4 ~/ 5; // bytes to bits, with a fifth to spare
  // About what a 720p stream needs, for "720p or lower" on mobile data.
  final cap = metered && dataCap(settings.meteredPlayback) != null ? 4000000 : null;
  return fits == null ? cap : cap == null ? fits : min(fits, cap);
}

/// The speed stream ranking uses. The saved figure is what torrents actually reached; today's link test can only
/// lower it (a slower network than last time) or stand in for it when there is none yet.
// ponytail: one link figure for direct links and torrents alike; split it if direct sources become common.
int? connectionSpeed({required bool metered}) {
  final saved = settings.savedSpeed(metered: metered);
  final link = metered ? null : linkSpeed;
  return link == null ? saved : saved == null ? link : min(link, saved);
}
