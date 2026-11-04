import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'live/fctv.dart';

typedef LiveEvent = ({int id, int sport, String name, String league, DateTime start, int status});
typedef LiveChannel = ({int id, int sport, int eventId, int site, String name, bool available});
typedef LiveSource = ({String url, Map<String, String> headers});

const liveSports = {
  1: 'Football', 2: 'Basketball', 3: 'Tennis', 4: 'Baseball', 6: 'Cricket',
  7: 'F1/Motorsport', 8: 'Rugby', 9: 'American football', 10: 'Australian football',
  11: 'Hockey', 12: 'Badminton', 13: 'Volleyball', 14: 'Fighting', 15: 'Cycling',
  16: 'Handball', 17: 'Golf', 18: 'Darts', 19: 'Athletics', 90: 'Other',
};

String liveError(Object error) => error is PlatformException
    ? error.message ?? 'This live source is unavailable.'
    : 'Could not load the live source. Try again.';

class LiveClient {
  static const _channel = MethodChannel('flick/live');
  /// The Dart FCTV client used off Android; tests may install one with a fake HTTP client.
  @visibleForTesting
  static FctvClient? dartBackend;

  Future<Object?> _invoke(String method, [Map<String, Object>? args]) => defaultTargetPlatform == TargetPlatform.android
      ? _channel.invokeMethod<Object?>(method, args)
      : (dartBackend ??= FctvClient(proxy: _noProxy)).invoke(method, args ?? const {});

  Future<void> stop() => _invoke('stop');

  Future<List<LiveEvent>> events(int sport) async {
    final rows = await _invoke('events', {'sport': sport}) as List? ?? [];
    return [for (final r in rows) (
      id: r['id'] as int, sport: r['sport'] as int, name: r['name'] as String,
      league: r['league'] as String, start: DateTime.fromMillisecondsSinceEpoch(r['start'] as int).toLocal(),
      status: r['status'] as int,
    )];
  }

  Future<List<LiveChannel>> channels(LiveEvent event) async {
    final rows = await _invoke('channels', {'sport': event.sport, 'eventId': event.id}) as List? ?? [];
    return [for (final r in rows) (
      id: r['id'] as int, sport: r['sport'] as int, eventId: r['eventId'] as int,
      site: r['site'] as int, name: r['name'] as String, available: r['available'] as bool,
    )];
  }

  Future<LiveSource> resolve(LiveChannel channel) => _source('resolve', channel);
  Future<LiveSource> prepare(LiveChannel channel) => _source('prepare', channel);
  Future<void> commit(LiveSource source) => _invoke('commit', {'url': source.url});
  Future<void> cancelPrepared() => _invoke('cancelPrepared');

  Future<LiveSource> _source(String method, LiveChannel channel) async {
    final result = await _invoke(method, {
      'sport': channel.sport, 'eventId': channel.eventId, 'id': channel.id, 'site': channel.site,
    }) as Map?;
    if (result == null) throw const FormatException('Missing live source');
    return (url: result['url'] as String, headers: Map<String, String>.from(result['headers'] as Map));
  }
}

// Until the Dart FctvMedia proxy lands, HLS channels report unavailable off Android; direct streams work.
Future<LiveProxy> _noProxy(String root, Map<String, String> headers, String salt, bool cdnEnabled) async =>
    throw UnsupportedError('The live HLS proxy is not available on this platform yet');
