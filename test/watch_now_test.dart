import 'dart:async';

import 'package:flick/addons.dart';
import 'package:flick/companion.dart';
import 'package:flick/history.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/kit/route.dart';
import 'package:flick/moviepire.dart' show moviepireId;
import 'package:flick/playback.dart' show Playback;
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/screens/watch_now.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Video _v(int season, int episode) => (id: 'tt1:$season:$episode', title: 'E$episode', season: season, episode: episode,
    released: null, thumbnail: null, imdb: null);

Meta _meta({String id = 'tt1', String type = 'series', List<Video> videos = const [], String? logo}) => (id: id, type: type, name: 'Title',
    poster: 'https://x.test/p.jpg', background: null, logo: logo, description: null, scope: null, releaseInfo: null,
    runtime: '68 min', imdbRating: null, credits: null, genres: const [], trailers: const <Trailer>[], videos: videos);

const MetaPreview _preview = (id: 'tt1', type: 'movie', name: 'Title', poster: null, releaseInfo: null, scope: null);
const MetaPreview _show = (id: 'tt1', type: 'series', name: 'Title', poster: null, releaseInfo: null, scope: null);
final _addon = Addon({'id': 'org.test', 'name': 'Test', 'resources': const []}, 'https://example.invalid');

class _Addons extends Addons {
  _Addons(this.answer, {this.sources = true});
  Object answer;
  final bool sources;
  int calls = 0;
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async {
    calls++;
    final a = answer;
    if (a is Completer<Meta>) return a.future;
    if (a is Meta) return a;
    throw a;
  }
  @override
  Future<Meta> meta(String type, String id) => scopedMeta(type, id, null);
  @override
  List<Addon> streamSources(String type, String videoId) => sources ? [_addon] : const [];
  final asked = <String>[];
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async {
    asked.add(videoId);
    return const [];
  }
}

class _OnlyMoviepire extends _Addons {
  _OnlyMoviepire(super.answer);
  @override
  List<Addon> streamSources(String type, String videoId) =>
      [Addon({'id': moviepireId, 'name': 'Moviepire', 'resources': const []}, 'https://moviepire.sc', bundled: true)];
}

Future<void> _pump(WidgetTester tester, MetaPreview preview, List<Playback> played,
    {Size size = const Size(360, 640), double text = 1, Completer<void>? finish}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Builder(builder: (context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(size: size, textScaler: TextScaler.linear(text)),
    child: Scaffold(body: Center(child: TextButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => WatchNowScreen(preview,
        player: (_, stream, playback) async {
          expect(stream, isNull, reason: 'Watch Now leaves the choice to the player');
          played.add(playback);
          await finish?.future;
        }))),
      child: const Text('open'))))))));
  await tester.tap(find.text('open'));
  await tester.pump();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    await history.load();
    device.tv = false;
  });
  tearDown(() {
    device.tv = false;
    addons = Addons();
  });

  group('videoToWatch', () {
    final meta = _meta(videos: [_v(1, 2), _v(2, 1), _v(0, 1), _v(1, 1)]);
    WatchProgress at(String id, {String type = 'series'}) =>
        WatchProgress(type: type, videoId: id, title: 'Title', position: const Duration(minutes: 3), duration: const Duration(minutes: 40));

    test('the latest unfinished episode of this show', () {
      expect(videoToWatch(meta, [at('tt1:2:1'), at('tt1:1:2')])!.id, 'tt1:2:1');
    });
    test('other titles and missing episodes are ignored', () {
      expect(videoToWatch(meta, [at('tt9:1:1'), at('tt1:9:9'), at('tt1:1:2')])!.id, 'tt1:1:2');
      expect(videoToWatch(meta, [at('tt1:1:2', type: 'movie')])!.id, 'tt1:1:1');
    });
    test('otherwise the first regular episode, never a special', () {
      expect(videoToWatch(meta, const [])!.id, 'tt1:1:1');
    });
    test('a show with only specials opens one; no episodes means nothing', () {
      expect(videoToWatch(_meta(videos: [_v(0, 2), _v(0, 1)]), const [])!.id, 'tt1:0:1');
      expect(videoToWatch(_meta(), const []), isNull);
    });
  });

  testWidgets('a movie goes straight to the player, carrying its runtime', (tester) async {
    addons = _Addons(_meta(type: 'movie'));
    final played = <Playback>[];
    await _pump(tester, _preview, played);
    await tester.pumpAndSettle();
    expect(played.single.videoId, 'tt1');
    expect(played.single.meta?.runtime, '68 min');
    expect(played.single.poster, 'https://x.test/p.jpg');
    expect(find.byType(WatchNowScreen), findsNothing, reason: 'back from the player returns to Discover');
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a connected receiver does not require phone stream sources', (tester) async {
    final original = companion;
    companion = Companion()..connected = true;
    addTearDown(() => companion = original);
    addons = _Addons(_meta(id: 'tt0012349', type: 'movie'), sources: false);
    final played = <Playback>[];
    await _pump(tester, (id: 'tt0012349', type: 'movie', name: 'Title', poster: null, releaseInfo: null, scope: null), played);
    await tester.pumpAndSettle();
    expect(played.single.videoId, 'tt0012349');
  });

  testWidgets('a film asks for its streams at the tap, before its details arrive', (tester) async {
    final fake = _Addons(Completer<Meta>());
    addons = fake;
    await _pump(tester, _preview, []);
    expect(fake.asked, ['tt1']);
  });

  testWidgets('a show asks early only for the unfinished episode in history', (tester) async {
    final fake = _Addons(Completer<Meta>());
    addons = fake;
    await history.save(const WatchProgress(type: 'series', videoId: 'tt1:2:3', title: 'Title',
        position: Duration(minutes: 5), duration: Duration(minutes: 40)));
    await _pump(tester, _show, []);
    expect(fake.asked, ['tt1:2:3']);
  });

  testWidgets('a show with no history waits for its details: the episode is not known before them', (tester) async {
    final fake = _Addons(Completer<Meta>());
    addons = fake;
    await _pump(tester, _show, []);
    expect(fake.asked, isEmpty);
  });

  testWidgets('a series opens its first episode with next-episode data', (tester) async {
    addons = _Addons(_meta(videos: [_v(1, 2), _v(1, 1)]));
    final played = <Playback>[];
    await _pump(tester, _show, played);
    await tester.pumpAndSettle();
    expect(played.single.videoId, 'tt1:1:1');
    expect(played.single.season, 1);
    expect(played.single.meta, isNotNull);
  });

  testWidgets('the loading panel shows from the tap, with no list or peer counts', (tester) async {
    final pending = Completer<Meta>();
    addons = _Addons(pending);
    final played = <Playback>[];
    await _pump(tester, _preview, played);
    await tester.pump();
    expect(find.byType(BufferingPanel), findsOneWidget);
    expect(find.byType(ArtworkProgress), findsOneWidget);
    expect(find.textContaining('peer'), findsNothing);
    expect(played, isEmpty);
    pending.complete(_meta(type: 'movie'));
    await tester.pumpAndSettle();
  });

  testWidgets('Back while the title resolves cancels: the player never opens', (tester) async {
    final pending = Completer<Meta>();
    addons = _Addons(pending);
    final played = <Playback>[];
    await _pump(tester, _preview, played);
    await tester.pump(const Duration(seconds: 1));
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    pending.complete(_meta(type: 'movie'));
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the player keeps nothing on screen behind it', (tester) async {
    addons = _Addons(_meta(type: 'movie'));
    final finish = Completer<void>();
    await _pump(tester, _preview, [], finish: finish);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(BufferingPanel), findsNothing);
    finish.complete();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('no stream source switched on: the title page explains it', (tester) async {
    addons = _Addons(_meta(type: 'movie'), sources: false);
    final played = <Playback>[];
    await _pump(tester, _preview, played);
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    expect(find.byType(TitleScreen), findsOneWidget);
    expect(find.text('Install a stream source to find playable links'), findsOneWidget);
    final route = ModalRoute.of(tester.element(find.byType(TitleScreen)));
    expect(route, isA<EpisodeRoute<void>>().having((r) => r.crossfade, 'crossfade', isTrue), reason: 'fades in, no stock slide');
  });

  testWidgets('only Moviepire switched on: the title page offers its explicit lookup', (tester) async {
    addons = _OnlyMoviepire(_meta(type: 'movie'));
    final played = <Playback>[];
    await _pump(tester, _preview, played);
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    expect(find.byType(TitleScreen), findsOneWidget);
  });

  testWidgets('a show with no episodes opens the title page', (tester) async {
    addons = _Addons(_meta());
    final played = <Playback>[];
    await _pump(tester, _show, played);
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    expect(find.byType(TitleScreen), findsOneWidget);
  });

  testWidgets('loading crossfades into the error, and Retry can only fire once', (tester) async {
    final fake = _Addons(AddonException(AddonError.timeout));
    addons = fake;
    await _pump(tester, _preview, []);
    await tester.pump();
    expect(find.byType(BufferingPanel), findsOneWidget, reason: 'still fading out');
    expect(find.text('Retry'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(BufferingPanel), findsNothing);

    fake.answer = Completer<Meta>();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget, reason: 'fading out, still under the finger');
    await tester.tap(find.text('Retry'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(fake.calls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final tv in [false, true]) {
    testWidgets('the error names the title, says no more than it knows, and lines up (${tv ? 'TV' : 'phone'})', (tester) async {
      device.tv = tv;
      addons = _Addons(AddonException(AddonError.timeout));
      await _pump(tester, _preview, [], size: tv ? const Size(960, 540) : const Size(360, 640));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't open Title"), findsOneWidget);
      expect(find.text('Its details took too long to load. Try again.'), findsOneWidget);
      expect(find.textContaining('addon'), findsNothing);
      expect(find.byType(Icon), findsNothing);
      final left = tester.getTopLeft(find.byType(SlashMarker)).dx;
      expect(tester.getTopLeft(find.ancestor(of: find.text('Retry'), matching: find.byType(FlickButton))).dx, left);
      if (tv) {
        for (final label in ['Retry', 'More Info', 'Back']) {
          expect(tester.getSize(find.ancestor(of: find.text(label), matching: find.byType(FlickButton))).height, greaterThanOrEqualTo(48));
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a long title wraps with the marker on its first line', (tester) async {
    addons = _Addons(AddonException(AddonError.timeout));
    const long = (id: 'tt1', type: 'movie', name: 'A Title Long Enough That It Has To Wrap', poster: null, releaseInfo: null, scope: null);
    await _pump(tester, long, []);
    await tester.pumpAndSettle();
    final heading = tester.getRect(find.textContaining("Couldn't open"));
    expect(heading.height, greaterThan(26));
    expect(tester.getCenter(find.byType(SlashMarker)).dy, closeTo(heading.top + 13, 0.5));
  });

  for (final tv in [false, true]) {
    testWidgets('failed lookup offers Retry, More Info and Back at 1.3x (${tv ? 'TV' : 'phone'})', (tester) async {
      device.tv = tv;
      final fake = _Addons(AddonException(AddonError.timeout));
      addons = fake;
      final played = <Playback>[];
      await _pump(tester, _preview, played, size: tv ? const Size(960, 540) : const Size(360, 640), text: 1.3);
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('More Info'), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);
      expect(find.textContaining('peer'), findsNothing);
      expect(tester.takeException(), isNull);
      fake.answer = _meta(type: 'movie');
      if (tv) {
        expect(FocusManager.instance.primaryFocus?.hasFocus, isTrue);
      }
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(played.length, 1);
      expect(fake.calls, 2);
    });
  }
}
