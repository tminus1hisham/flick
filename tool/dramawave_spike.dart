import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import '../lib/dramawave.dart';

/// Live source check; no credentials, media URLs or response bodies are written to disk.
Future<void> main() async {
  final httpClient = http.Client();
  final client = DramaWave(client: httpClient);
  var stage = 'catalog';
  try {
    final cards = (await client.catalog())['metas'] as List;
    if (cards.isEmpty) throw StateError('Empty catalog');
    final nextPage = (await client.catalog(skip: cards.length))['metas'] as List;
    stage = 'search';
    final found = (await client.catalog(search: 'Romance'))['metas'] as List;
    if (found.isEmpty) throw StateError('Search returned no titles');
    stage = 'metadata';
    final meta = (await client.meta(cards.first['id'] as String))['meta'] as Map;
    final episodes = meta['videos'] as List;
    var free = 0, locked = 0;
    for (final episode in episodes) {
      switch (client.access(episode['id'] as String)) {
        case DramaWaveAccess.free: free++;
        case DramaWaveAccess.locked: locked++;
        default: break;
      }
    }
    final playable = episodes.firstWhere((e) => client.access(e['id'] as String) == DramaWaveAccess.free);
    stage = 'stream';
    final stream = ((await client.streams(playable['id'] as String))['streams'] as List).single as Map;
    final master = await httpClient.get(Uri.parse(stream['url'] as String)).timeout(const Duration(seconds: 15));
    if (master.statusCode != 200 || !master.body.startsWith('#EXTM3U')) throw StateError('No HLS manifest');
    final subtitles = stream['subtitles'] as List;
    if (subtitles.isNotEmpty) {
      final subtitle = await httpClient.get(Uri.parse(subtitles.first['url'] as String)).timeout(const Duration(seconds: 15));
      if (subtitle.statusCode != 200 || !utf8.decode(subtitle.bodyBytes).contains('-->')) throw StateError('No subtitle cues');
    }
    stdout.writeln(jsonEncode({'catalogTitles': cards.length, 'nextPageTitles': nextPage.length, 'searchTitles': found.length,
      'sampleTitle': meta['name'], 'freeEpisodes': free, 'lockedEpisodes': locked,
      'hls': true, 'subtitleTracks': subtitles.length}));
  } catch (e) {
    stderr.writeln('$stage: ${e is DramaWaveException ? e.toString() : 'DramaWave live check failed (${e.runtimeType}).'}');
    exitCode = 1;
  } finally { httpClient.close(); }
}
