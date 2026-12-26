import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Team crests for the Live lists, looked up by name on TheSportsDB (the source of the league badges in screens/live.dart).
/// Only an exact team-name match is accepted, so a game without a known crest shows none rather than a wrong one.
abstract final class TeamBadges {
  /// Off under `flutter test`, which must never reach the network or leave a throttle timer pending.
  static bool enabled = !Platform.environment.containsKey('FLUTTER_TEST');
  static http.Client client = http.Client();
  /// The free key allows 30 requests a minute, so lookups go one at a time with this gap.
  static Duration gap = const Duration(milliseconds: 2200);

  static const _prefsKey = 'teamBadges';
  static const _hit = Duration(days: 30), _miss = Duration(days: 3);
  static final _memo = <String, Future<String?>>{};
  static Map<String, List<Object?>>? _kept;
  static Future<void> _tail = Future.value();

  static final _versus = RegExp(r'\s+(?:vs\.?|v|@|-|–|—)\s+', caseSensitive: false);

  /// The two sides of "A vs B", or empty when the name is not a head-to-head (a race, a tournament, a lone player).
  static List<String> teams(String eventName) {
    final parts = eventName.split(_versus).map((s) => s.trim()).toList();
    return parts.length == 2 && parts.every((s) => s.isNotEmpty) ? parts : const [];
  }

  static String _key(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .split(' ').where((t) => t != 'fc' && t != 'afc').join(' ');

  /// The crest's image address, or null when the team is not found (the answer is remembered on disk).
  /// Each call counts as one row wanting it until [drop]; a lookup nobody wants any more gives up its turn.
  static Future<String?> badge(String team) {
    if (!enabled) return Future.value();
    final key = _key(team);
    _wanted[key] = (_wanted[key] ?? 0) + 1;
    return _memo[key] ??= _resolve(team, key).catchError((Object _) {
      _memo.remove(key); // A network failure is not an answer: ask again next time.
      return null;
    });
  }

  static final _wanted = <String, int>{};

  /// The row asking for [team]'s crest is gone (scrolled past).
  static void drop(String team) {
    final key = _key(team), left = (_wanted[key] ?? 0) - 1;
    left > 0 ? _wanted[key] = left : _wanted.remove(key);
  }

  static Future<String?> _resolve(String team, String key) async {
    final kept = await _load();
    final hit = kept[key];
    if (hit != null) {
      final age = DateTime.now().millisecondsSinceEpoch - (hit[1] as int);
      final url = hit[0] as String;
      if (age < (url.isEmpty ? _miss : _hit).inMilliseconds) return url.isEmpty ? null : url;
    }
    final turn = _tail, done = Completer<void>();
    _tail = done.future;
    await turn;
    if (!_wanted.containsKey(key)) {
      done.complete(); // No request made, so no gap owed.
      throw StateError('No longer wanted');
    }
    try {
      final query = team.replaceFirst(RegExp(r'^Man '), 'Manchester ');
      final r = await client.get(Uri.https('www.thesportsdb.com', '/api/v1/json/123/searchteams.php', {'t': query}))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw http.ClientException('HTTP ${r.statusCode}');
      String? url;
      for (final t in (jsonDecode(r.body) as Map)['teams'] as List? ?? const []) {
        final names = [t['strTeam'], t['strTeamShort'], ...'${t['strTeamAlternate'] ?? ''}'.split(',')];
        final badge = t['strBadge'];
        if (badge is String && badge.isNotEmpty && names.any((n) => n is String && n.trim().isNotEmpty && _key(n) == _key(query))) {
          url = '$badge/small';
          break;
        }
      }
      kept[key] = [url ?? '', DateTime.now().millisecondsSinceEpoch];
      unawaited(_save(kept));
      return url;
    } finally {
      Timer(gap, done.complete);
    }
  }

  static Future<Map<String, List<Object?>>> _load() async {
    if (_kept != null) return _kept!;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      return _kept = raw == null ? {} : {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: List<Object?>.from(e.value as List)};
    } catch (_) {
      return _kept = {};
    }
  }

  static Future<void> _save(Map<String, List<Object?>> kept) async {
    try { await (await SharedPreferences.getInstance()).setString(_prefsKey, jsonEncode(kept)); } catch (_) { /* A convenience. */ }
  }
}
