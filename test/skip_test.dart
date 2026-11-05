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
  test('reads a real IntroDB response', () {
    // Naruto S1E1, verbatim from the API on 2026-11-05 apart from the shortened fields.
    final s = parseSegments(jsonDecode('''{"imdb_id":"tt0409591","media_type":"tv","is_movie":false,"season":1,"episode":1,
      "intro":{"start_sec":0,"end_sec":91,"start_ms":0,"end_ms":91000,"confidence":1,"submission_count":2,"updated_at":"2026-04-08T18:29:11.621Z"},
      "recap":{"start_sec":103.707,"end_sec":182.733,"start_ms":103707,"end_ms":182733,"confidence":1,"submission_count":1,"updated_at":"2026-04-08T18:29:11.621Z"},
      "outro":{"start_sec":1281,"end_sec":1375,"start_ms":1281000,"end_ms":1375000,"confidence":1,"submission_count":1,"updated_at":"2026-04-08T18:29:11.621Z"},
      "post_credits":null}''') as Map<String, dynamic>);
    expect(s.intro!.end, const Duration(seconds: 91));
    expect(s.recap!.start, const Duration(milliseconds: 103707));
    expect(s.outro!.start, const Duration(seconds: 1281));
    expect(s.postCredits, isFalse);
  });

  test('an intro or recap too long to be one is dropped, so nothing opens past the end of a video', () {
    Map<String, dynamic> segment(int seconds) => {'start_ms': 0, 'end_ms': seconds * 1000, 'confidence': 1};
    expect(parseSegments({'intro': segment(300)}).intro, isNotNull);
    expect(parseSegments({'intro': segment(301)}).intro, isNull);
    expect(parseSegments({'recap': segment(301)}).recap, isNull);
    // Film credits run long, and an outro only ever opens Up Next.
    expect(parseSegments({'outro': segment(433)}).outro, isNotNull);
    expect(startPastIntro(parseSegments({'intro': segment(99999)}), Duration.zero, auto: true), Duration.zero);
  });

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
      expect(startPastIntro(_segments(intro: _seg(0, 90)), Duration.zero, auto: true), _s(90));
      expect(startPastIntro(_segments(intro: _seg(1, 90)), _s(30), auto: true), _s(90));
    });
    test('later intros, later starts and missing data change nothing', () {
      expect(startPastIntro(_segments(intro: _seg(437, 531)), Duration.zero, auto: true), Duration.zero);
      expect(startPastIntro(_segments(intro: _seg(0, 90)), _s(200), auto: true), _s(200));
      expect(startPastIntro(null, _s(5), auto: true), _s(5));
      expect(startPastIntro(_segments(), _s(5), auto: true), _s(5));
    });
    test('without auto-skip the video opens where it was going to, intro and all', () {
      expect(startPastIntro(_segments(intro: _seg(0, 90)), Duration.zero, auto: false), Duration.zero);
      expect(startPastIntro(_segments(intro: _seg(0, 90)), _s(30), auto: false), _s(30));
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
    test('an outro ending far from the video\'s end is another cut, or hides an ending', () {
      expect(outroStart(_segments(outro: _seg(1400, 1500)), duration), isNull, reason: '15 min of story after it');
      expect(outroStart(_segments(outro: _seg(2300, 2400)), _s(2520)), _s(2300), reason: 'exactly 2 min after');
      expect(outroStart(_segments(outro: _seg(2300, 2400)), _s(2521)), isNull);
      expect(outroStart(_segments(outro: _seg(2300, 2400)), _s(2280)), _s(2300), reason: 'exactly 2 min past the end');
      expect(outroStart(_segments(outro: _seg(2300, 2400)), _s(2279)), isNull);
    });
    test('an outro too long to be one is junk, even starting past half way', () {
      expect(outroStart(_segments(outro: _seg(1200, 1500)), _s(1500)), _s(1200));
      expect(outroStart(_segments(outro: _seg(1200, 1501)), _s(1501)), isNull);
    });
    test('real episodes open Up Next at their outro', () {
      // Timestamps from IntroDB (2026-11-05). Runtimes are approximate, since no stream was played.
      UpNextView view(Segment outro, int runtime, int at) => upNextView(position: _s(at), duration: _s(runtime),
          dismissed: false, forced: false, autoplay: true, counted: Duration.zero, resolving: false,
          outro: outroStart(_segments(outro: outro), _s(runtime)));
      for (final (name, outro, runtime) in [
        ('The Office S1E1', _seg(1228, 1268), 1380),
        ('Game of Thrones S1E2', _seg(3252, 3320), 3360),
        ('Naruto S1E1', _seg(1281, 1375), 1380),
      ]) {
        final at = outro.start.inSeconds;
        expect(view(outro, runtime, at - 1).visible, isFalse, reason: name);
        expect(view(outro, runtime, at).visible, isTrue, reason: name);
      }
      // The Dark Knight's junk outro, on an episode-length video.
      expect(outroStart(_segments(outro: _seg(150, 210)), _s(3360)), isNull);
    });
    test('Up Next opens at the outro when that comes first, otherwise at T-30 s', () {
      expect(upNextAt(duration, outro: _s(2300)), _s(2300));
      expect(upNextAt(duration, outro: _s(2395)), _s(2370));
      expect(upNextAt(duration), _s(2370));
      expect(upNextAt(_s(100), outro: _s(50)), isNull);
    });
  });

  group('SkipTracker', () {
    SkipTracker tracker() => SkipTracker(_segments(intro: _seg(100, 190), recap: _seg(200, 280)), auto: true);

    test('without auto-skip nothing moves by itself, and nothing is used up', () {
      final t = SkipTracker(_segments(intro: _seg(100, 190)), auto: false);
      expect(t.position(_s(100)), isNull);
      expect(t.position(_s(101)), isNull);
      expect(t.offer(_s(101), _s(1000)), SkipKind.intro);
    });

    group('offer', () {
      SkipTracker offering() => SkipTracker(_segments(intro: _seg(100, 190), recap: _seg(200, 280)), auto: false);
      const video = Duration(minutes: 40);

      test('names the segment the viewer is in, for as long as they are in it', () {
        final t = offering();
        expect(t.offer(_s(99), video), isNull);
        expect(t.offer(_s(100), video), SkipKind.intro);
        expect(t.offer(_s(189), video), SkipKind.intro);
        expect(t.offer(_s(190), video), isNull);
        expect(t.offer(_s(200), video), SkipKind.recap);
        expect(t.offer(_s(280), video), isNull);
      });
      test('is still there after seeking in, and with no duration known yet', () {
        final t = offering();
        expect(t.offer(_s(50), video), isNull);
        expect(t.offer(_s(150), video), SkipKind.intro);
        expect(t.offer(_s(150), Duration.zero), SkipKind.intro);
      });
      test('never when the end is at or past the video\'s, which would finish it', () {
        final t = offering();
        expect(t.offer(_s(150), _s(190)), isNull);
        expect(t.offer(_s(150), _s(100)), isNull);
        expect(t.offer(_s(150), _s(191)), SkipKind.intro);
      });
      test('goes as soon as a skip is on its way, and returns when the viewer comes back', () {
        final t = offering()..leaving(SkipKind.intro);
        expect(t.offer(_s(150), video), isNull, reason: 'a torrent seek can take seconds');
        expect(t.offer(_s(151), video), isNull);
        expect(t.offer(_s(190), video), isNull, reason: 'landed');
        expect(t.offer(_s(150), video), SkipKind.intro, reason: 'sought back in');
      });
      test('landing inside the next segment offers that one', () {
        final t = SkipTracker(_segments(intro: _seg(0, 90), recap: _seg(90, 180)), auto: false)..leaving(SkipKind.intro);
        expect(t.offer(_s(90), video), SkipKind.recap);
      });
      test('with auto-skip on, a segment the viewer chose to stay in is still offered', () {
        final t = tracker();
        expect(t.position(_s(50)), isNull);
        expect(t.position(_s(150)), isNull, reason: 'a seek into it');
        expect(t.offer(_s(150), video), SkipKind.intro);
      });
    });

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
    test('a position past every segment does nothing', () {
      expect(tracker().position(_s(1000)), isNull);
    });
    test('a small rebuffer jump is not a seek', () {
      final t = tracker();
      t.position(_s(97));
      expect(t.position(_s(101)), SkipKind.intro);
    });
    test('a video with nothing to skip does nothing', () {
      expect(SkipTracker(_segments(), auto: true).position(_s(10)), isNull);
    });
  });
}
