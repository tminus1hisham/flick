import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'live/fctv.dart';
import 'live/hls_proxy.dart';

typedef LiveEvent = ({int id, int sport, String name, String league, DateTime start, int status});
typedef LiveChannel = ({int id, int sport, int eventId, int site, String name, bool available});
typedef LiveSource = ({String url, Map<String, String> headers});

const liveSports = {
  1: 'Football', 2: 'Basketball', 3: 'Tennis', 4: 'Baseball', 6: 'Cricket',
  7: 'F1/Motorsport', 8: 'Rugby', 9: 'American football', 10: 'Australian football',
  11: 'Hockey', 12: 'Badminton', 13: 'Volleyball', 14: 'Fighting', 15: 'Cycling',
  16: 'Handball', 17: 'Golf', 18: 'Darts', 19: 'Athletics', 90: 'Other',
};

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

bool isLive(LiveEvent event) => event.status >= 10 && event.status < 10000;

/// Ended, cancelled, interrupted, suspended and postponed games.
bool _off(LiveEvent event) => const {10000, 10001, 10002, 10102, 10103}.contains(event.status);

/// Calendar days from [now] to [day]; counted in UTC, so a clock change can't shorten one.
int _daysAway(DateTime day, DateTime now) =>
    DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

/// "Today", "Tomorrow", "Yesterday", or "Sunday 28 December" ([short]: "Sun 28 Dec").
String liveDay(DateTime day, DateTime now, {bool short = false}) => switch (_daysAway(day, now)) {
  0 => 'Today', 1 => 'Tomorrow', -1 => 'Yesterday',
  _ => short ? '${_weekdays[day.weekday - 1].substring(0, 3)} ${day.day} ${_months[day.month - 1].substring(0, 3)}'
    : '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}',
};

/// The Live list in reading order: games on now, then each day's games, then those not being played.
/// Games keep the order they arrive in within a section.
List<({String heading, List<LiveEvent> events})> liveSections(List<LiveEvent> events, DateTime now) {
  final live = <LiveEvent>[], off = <LiveEvent>[], days = <int, List<LiveEvent>>{};
  for (final event in events) {
    (isLive(event) ? live : _off(event) ? off : days[_daysAway(event.start, now)] ??= []).add(event);
  }
  return [
    if (live.isNotEmpty) (heading: 'Live now', events: live),
    for (final day in days.keys.toList()..sort()) (heading: liveDay(days[day]!.first.start, now), events: days[day]!),
    if (off.isNotEmpty) (heading: 'Finished or postponed', events: off),
  ];
}

String liveError(Object error) => error is PlatformException
    ? error.message ?? 'This live source is unavailable.'
    : 'Could not load the live source. Try again.';

class LiveClient {
  LiveClient({this.session});
  final String? session;
  static const _channel = MethodChannel('flick/live');
  /// The Dart FCTV client used off Android; tests may install one with a fake HTTP client.
  @visibleForTesting
  static FctvClient? dartBackend;

  Map<String, Object> _args([Map<String, Object> values = const {}]) => {
    ...values, 'session': ?session,
  };

  Future<Object?> _invoke(String method, [Map<String, Object>? args]) => defaultTargetPlatform == TargetPlatform.android
      ? _channel.invokeMethod<Object?>(method, args)
      : (dartBackend ??= FctvClient(proxy: FctvMedia.bind)).invoke(method, args ?? const {});

  Future<void> stop() => _invoke('stop', _args());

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
  Future<void> commit(LiveSource source) => _invoke('commit', _args({'url': source.url}));
  Future<void> cancelPrepared() => _invoke('cancelPrepared', _args());

  Future<LiveSource> _source(String method, LiveChannel channel) async {
    final result = await _invoke(method, _args({
      'sport': channel.sport, 'eventId': channel.eventId, 'id': channel.id, 'site': channel.site,
    })) as Map?;
    if (result == null) throw const FormatException('Missing live source');
    return (url: result['url'] as String, headers: Map<String, String>.from(result['headers'] as Map));
  }
}
