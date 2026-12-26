import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flick/team_badges.dart';

void main() {
  test('teams splits only head-to-head names', () {
    expect(TeamBadges.teams('Arsenal vs Chelsea'), ['Arsenal', 'Chelsea']);
    expect(TeamBadges.teams('Lakers @ Celtics'), ['Lakers', 'Celtics']);
    expect(TeamBadges.teams('Paris Saint-Germain v Lyon'), ['Paris Saint-Germain', 'Lyon']);
    expect(TeamBadges.teams('Monaco Grand Prix'), isEmpty);
    expect(TeamBadges.teams('A vs B vs C'), isEmpty);
  });

  test('badge accepts only an exact team match and remembers the answer', () async {
    SharedPreferences.setMockInitialValues({});
    var calls = 0;
    TeamBadges.enabled = true;
    TeamBadges.gap = Duration.zero;
    TeamBadges.client = MockClient((r) async {
      calls++;
      final t = r.url.queryParameters['t'];
      return http.Response(t == 'Arsenal'
        ? '{"teams":[{"strTeam":"Arsenal","strTeamAlternate":"Arsenal FC, AFC","strTeamShort":"ARS","strBadge":"https://x/a.png"}]}'
        : '{"teams":[{"strTeam":"Manly United","strTeamAlternate":"","strTeamShort":"","strBadge":"https://x/m.png"}]}', 200);
    });
    addTearDown(() => TeamBadges.enabled = false);
    expect(await TeamBadges.badge('Arsenal'), 'https://x/a.png/small');
    expect(await TeamBadges.badge('Arsenal FC'), 'https://x/a.png/small');
    expect(await TeamBadges.badge('Nobody'), isNull);
    expect(await TeamBadges.badge('Nobody'), isNull);
    expect(calls, 2);
  });
}
