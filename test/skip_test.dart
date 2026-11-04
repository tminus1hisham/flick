import 'dart:convert';

import 'package:flick/skip.dart';
import 'package:flick/upnext.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Segment _seg(int start, int end, [double confidence = 1]) =>
    (start: Duration(seconds: start), end: Duration(seconds: end), confidence: confidence);
Segments _segments({Segment? intro, Segment? recap, Segment? outro, bool postCredits = false}) =>
    (intro: intro, recap: recap, outro: outro, postCredits: postCredits);
Map<String, Object?> _json(num start, num end, {num confidence = 1}) =>
    {'start_ms': start, 'end_ms': end, 'confidence': confidence};
Duration _s(int seconds) => Duration(seconds: seconds);

void main() {
  group('imdbRef', () {
    test('reads IMDb ids from video ids', () {
      expect(imdbRef('movie', 'tt123', null), (id: 'tt123', season: null, episode: null));
      expect(imdbRef('series', 'tt123:4:2', null), (id: 'tt123', season: 4, episode: 2));
    });
    test('a catalog-supplied IMDb episode wins, for Kitsu titles', () {
      expect(imdbRef('series', 'kitsu:11:1', (id: 'tt0409591', season: 1, episode: 1)),
        (id: 'tt0409591', season: 1, episode: 1));
    });
    test('anything else has no timestamps', () {
      for (final (type, id) in [('series', 'kitsu:11:1'), ('series', 'anilist:5:1'), ('movie', 'custom-1'),
          ('series', 'tt123'), ('movie', 'tt123:1:2'), ('series', 'tt123:a:b'), ('series', 'tt1:1')]) {
        expect(imdbRef(type, id, null), isNull, reason: id);
      }
      expect(imdbRef('series', 'x', (id: 'not-imdb', season: 1, episode: 1)), isNull);
    });
  });

  group('parseSegments', () {
    test('reads a real response', () {
      final s = parseSegments({
        'intro': {'start_sec': 0, 'end_sec': 91, 'start_ms': 0, 'end_ms': 91000, 'confidence': 1, 'submission_count': 2},
        'recap': {'start_sec': 103.707, 'end_sec': 182.733, 'start_ms': 103707, 'end_ms': 182733, 'confidence': 0.92},
        'outro': null, 'post_credits': null, 'no_intro': false, 'no_recap': false, 'no_outro': false,
      });
      expect(s.intro!.end, const Duration(milliseconds: 91000));
      expect(s.recap!.start, const Duration(milliseconds: 103707));
      expect(s.outro, isNull);
      expect(s.postCredits, isFalse);
    });
    test('low confidence, tiny, reversed or malformed segments are ignored', () {
      final s = parseSegments({
        'intro': _json(0, 90000, confidence: 0.79),
        'recap': _json(1000, 2000),
        'outro': _json(9000, 1000),
      });
      expect((s.intro, s.recap, s.outro), (null, null, null));
      expect(parseSegments({'intro': 'x', 'recap': {'start_ms': 'a'}, 'outro': _json(-5, 90000)}).intro, isNull);
    });
    test('exactly the confidence limit counts', () {
      expect(parseSegments({'intro': _json(0, 90000, confidence: minConfidence)}).intro, isNotNull);
    });
    test('a post-credits scene is noted', () {
      expect(parseSegments({'post_credits': _json(0, 90000)}).postCredits, isTrue);
    });
  });

  group('SkipClient', () {
    const ep = (id: 'tt1', season: 4, episode: 2);
    final body = jsonEncode({'intro': _json(0, 90000)});

    test('asks for the episode, and only once', () async {
      final asked = <Uri>[];
      final client = SkipClient(client: MockClient((r) async {
        asked.add(r.url);
        return http.Response(body, 200);
      }));
      expect((await client.segments(ep))!.intro, isNotNull);
      expect((await client.segments(ep))!.intro, isNotNull);
      expect(asked.length, 1);
      expect(asked.single.host, 'api.introdb.app');
      expect(asked.single.path, '/segments');
      expect(asked.single.queryParameters, {'imdb_id': 'tt1', 'season': '4', 'episode': '2'});
    });

    test('movies ask with is_movie', () async {
      late Uri asked;
      final client = SkipClient(client: MockClient((r) async {
        asked = r.url;
        return http.Response(body, 200);
      }));
      await client.segments((id: 'tt1', season: null, episode: null));
      expect(asked.queryParameters, {'imdb_id': 'tt1', 'is_movie': 'true'});
    });

    test('a failure means no skipping, and is asked again next time', () async {
      var fail = true, calls = 0;
      final client = SkipClient(client: MockClient((r) async {
        calls++;
        if (fail) throw http.ClientException('down');
        return http.Response(body, 200);
      }));
      expect(await client.segments(ep), isNull);
      fail = false;
      expect(await client.segments(ep), isNotNull);
      expect(calls, 2);
    });

    test('bad responses mean no skipping', () async {
      for (final r in [http.Response('nope', 500), http.Response('{bad', 200), http.Response('[1]', 200)]) {
        expect(await SkipClient(client: MockClient((_) async => r)).segments(ep), isNull);
      }
    });

    test('429 stops all lookups until reset_at', () async {
      var calls = 0;
      var now = DateTime.utc(2026, 11, 4, 12);
      final client = SkipClient(now: () => now, client: MockClient((r) async {
        calls++;
        return calls == 1
            ? http.Response(jsonEncode({'limit': 10, 'reset_at': '2026-11-04T12:05:00Z'}), 429)
            : http.Response(body, 200);
      }));
      expect(await client.segments(ep), isNull);
      expect(await client.segments(ep), isNull);
      expect(await client.segments((id: 'tt2', season: 1, episode: 1)), isNull);
      expect(calls, 1);
      now = DateTime.utc(2026, 11, 4, 12, 5, 1);
      expect(await client.segments(ep), isNotNull);
      expect(calls, 2);
    });

    test('a 429 with no usable reset_at waits a minute', () async {
      var calls = 0;
      var now = DateTime.utc(2026, 11, 4, 12);
      final client = SkipClient(now: () => now, client: MockClient((r) async {
        calls++;
        return http.Response('slow down', 429);
      }));
      await client.segments(ep);
      await client.segments(ep);
      expect(calls, 1);
      now = now.add(const Duration(minutes: 2));
      await client.segments(ep);
      expect(calls, 2);
    });
  });

  group('startPastIntro', () {
    test('an intro at the very start moves the start position', () {
      expect(startPastIntro(_segments(intro: _seg(0, 90)), Duration.zero), _s(90));
      expect(startPastIntro(_segments(intro: _seg(1, 90)), _s(30)), _s(90));
    });
    test('later intros, later starts and missing data change nothing', () {
      expect(startPastIntro(_segments(intro: _seg(437, 531)), Duration.zero), Duration.zero);
      expect(startPastIntro(_segments(intro: _seg(0, 90)), _s(200)), _s(200));
      expect(startPastIntro(null, _s(5)), _s(5));
      expect(startPastIntro(_segments(), _s(5)), _s(5));
    });
  });

  group('outroStart', () {
    const duration = Duration(minutes: 40);
    test('a plausible outro counts', () {
      expect(outroStart(_segments(outro: _seg(2300, 2400)), duration), _s(2300));
    });
    test('never with a post-credits scene, before half way, or without data', () {
      expect(outroStart(_segments(outro: _seg(2300, 2400), postCredits: true), duration), isNull);
      expect(outroStart(_segments(outro: _seg(1100, 1200)), duration), isNull);
      expect(outroStart(_segments(), duration), isNull);
      expect(outroStart(null, duration), isNull);
      expect(outroStart(_segments(outro: _seg(2300, 2400)), Duration.zero), isNull);
    });
    test('Up Next opens at the outro when that comes first, otherwise at T-30 s', () {
      expect(upNextAt(duration, outro: _s(2300)), _s(2300));
      expect(upNextAt(duration, outro: _s(2395)), _s(2370));
      expect(upNextAt(duration), _s(2370));
      expect(upNextAt(_s(100), outro: _s(50)), isNull);
    });
  });

  group('SkipTracker', () {
    SkipTracker tracker() => SkipTracker(_segments(intro: _seg(100, 190), recap: _seg(200, 280)));

    test('skips each segment once as playback reaches it', () {
      final t = tracker();
      expect(t.position(_s(99)), isNull);
      expect(t.position(_s(100)), SkipKind.intro);
      expect(t.end(SkipKind.intro), _s(190));
      t.moved(_s(190));
      expect(t.position(_s(190)), isNull);
      expect(t.position(_s(195)), isNull);
      expect(t.position(_s(200)), SkipKind.recap);
    });
    test('landing in a segment after opening still skips it', () {
      expect(tracker().position(_s(150)), SkipKind.intro);
    });
    test('seeking back into a skipped segment plays it', () {
      final t = tracker();
      t.position(_s(100));
      t.moved(_s(190));
      t.position(_s(190));
      expect(t.position(_s(120)), isNull);
      expect(t.position(_s(121)), isNull);
    });
    test('seeking into a segment means the viewer wants it', () {
      final t = tracker();
      t.position(_s(50));
      expect(t.position(_s(150)), isNull);
      expect(t.position(_s(151)), isNull);
    });
    test('Undo watches from the start without skipping again', () {
      final t = tracker();
      t.position(_s(100));
      t.moved(_s(100));
      expect(t.position(_s(101)), isNull);
    });
    test('undoing a skip made at opening plays the intro instead of skipping it again', () {
      final t = tracker();
      t.position(_s(190));
      t.keep(SkipKind.intro);
      t.moved(_s(100));
      expect(t.position(_s(100)), isNull);
      expect(t.position(_s(101)), isNull);
    });
    test('a position past every segment does nothing', () {
      expect(tracker().position(_s(1000)), isNull);
    });
    test('a small rebuffer jump is not a seek', () {
      final t = tracker();
      t.position(_s(97));
      expect(t.position(_s(101)), SkipKind.intro);
    });
    test('a video with nothing to skip does nothing', () {
      expect(SkipTracker(_segments()).position(_s(10)), isNull);
    });
  });
}
