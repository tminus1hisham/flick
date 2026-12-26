import 'dart:async';
import 'package:flick/addons.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/episodes.dart';
import 'package:flick/state.dart';
import 'package:flick/stream_start.dart';
import 'package:flick/theme.dart';
import 'package:flick/torrent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Video episode(int season, int number) => (id: 'tt1:$season:$number', title: 'Episode $number', season: season,
  episode: number, released: null, thumbnail: null, imdb: null);
final meta = (id: 'tt1', type: 'series', name: 'Show', poster: null, background: null, logo: null, description: null,
  scope: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null, genres: <String>[], trailers: <Trailer>[],
  videos: [episode(1, 1), episode(1, 2), episode(2, 1)]);
final owner = Addon({'id': 'test', 'name': 'Current source'}, 'https://example.invalid');
AddonStream source({String? hash = 'abc', String? url, String? group = 'release'}) => (name: '720p', title: 'Release',
  infoHash: hash, fileIdx: 0, url: url, externalUrl: null, trackers: <String>[], filename: null, headers: <String, String>{},
  subtitles: <Subtitle>[], videoSize: null, videoHash: 'old-episode-hash', bingeGroup: group);
class Sources extends Addons {
  List<AddonStream> found = [];
  final asked = <Addon>[];
  bool enabled = true;
  int autoLookups = 0;
  @override List<Addon> autoSources(String type, String videoId) { autoLookups++; return [owner]; }
  @override bool isEnabled(Addon a) => enabled;
  @override Future<List<AddonStream>> streams(Addon a, String type, String videoId) async {
    asked.add(a);
    return found;
  }
}
class Pack implements TorrentEngine {
  List<TorrentFile> entries = [];
  @override Future<List<TorrentFile>> files(int id) async => entries;
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Addons original;
  late Sources sources;
  late Pack pack;
  late StreamStarter starter;
  setUp(() async {
    original = addons;
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    sources = Sources(); addons = sources;
    pack = Pack();
    starter = StreamStarter(episodePlayback(meta, episode(1, 1)), first: source(), addon: owner);
    starter.current = (url: 'http://127.0.0.1/1/0', headers: <String, String>{}, torrent: (engine: pack, id: 1),
      filename: 'S01E01.mkv', size: 100, hash: null, subtitles: <Subtitle>[], stream: source(), addon: owner,
      fileIndex: 0, quality: '720p');
  });
  tearDown(() { addons = original; device.tv = false; });

  test('a unique named episode reuses the current pack and clears old episode metadata', () async {
    pack.entries = [(index: 0, name: 'Show.S01E01.mkv', size: 100), (index: 4, name: 'Show.S01E02.mkv', size: 200)];
    final result = await resolveEpisode(starter, episode(1, 2));
    expect(result.stream.infoHash, 'abc');
    expect(result.stream.fileIdx, 4);
    expect(result.stream.videoHash, isNull);
    expect(result.stream.subtitles, isEmpty);
    expect(result.playback.videoId, 'tt1:1:2');
    expect(result.sameAddon, isTrue);
    expect(sources.asked, isEmpty);
  });
  for (final files in [
    <TorrentFile>[(index: 0, name: 'Show.S01E01.mkv', size: 100)],
    <TorrentFile>[(index: 0, name: 'Show.S01E02.mkv', size: 100), (index: 1, name: 'Other.S01E02.mkv', size: 200)],
  ]) {
    test('missing or ambiguous pack episode looks up only the current addon (${files.length})', () async {
      pack.entries = files;
      sources.found = [source(hash: null, url: 'https://example.invalid/episode2')];
      final result = await resolveEpisode(starter, episode(1, 2));
      expect(result.stream.url, 'https://example.invalid/episode2');
      expect(sources.asked, [owner]);
      expect(result.sameAddon, isTrue);
    });
  }
  test('an unavailable or disabled source never chooses another addon', () async {
    await expectLater(resolveEpisode(starter, episode(1, 2)), throwsStateError);
    sources.enabled = false;
    await expectLater(resolveEpisode(starter, episode(1, 2)), throwsStateError);
    expect(sources.asked, [owner]);
  });
  test('the episode starter never enters the all-source fallback and refuses a disabled source', () async {
    final next = StreamStarter(episodePlayback(meta, episode(1, 2)), addon: owner, sameAddon: true);
    expect(await next.start(), isNull);
    expect(sources.asked, [owner]);
    expect(sources.autoLookups, 0);
    sources.enabled = false;
    final disabled = StreamStarter(episodePlayback(meta, episode(1, 2)), first: source(), addon: owner, sameAddon: true);
    await expectLater(disabled.start(), throwsStateError);
  });

  testWidgets('picker marks current episode, changes season, retries failure and returns the selected result', (tester) async {
    final result = Completer<Object?>();
    var fail = true;
    Video? selected;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Builder(builder: (context) => TextButton(
      onPressed: () async => result.complete(await Navigator.push<Object?>(context, MaterialPageRoute(builder: (_) => Scaffold(
        body: EpisodesPanel(meta: meta, current: 'tt1:1:1', resolve: (video) async {
          selected = video;
          if (fail) throw StateError('unavailable');
          return 'selected';
        }))))), child: const Text('Open')))));
    await tester.tap(find.text('Open')); await tester.pumpAndSettle();
    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(find.text('Playing'), findsOneWidget);
    await tester.tap(find.text('Season 1')); await tester.pumpAndSettle();
    await tester.tap(find.text('Season 2')); await tester.pumpAndSettle();
    expect(find.text('NOW PLAYING'), findsNothing);
    await tester.tap(find.text('Episode 1')); await tester.pumpAndSettle();
    expect(find.textContaining('Could not open'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Episode 1')); await tester.pumpAndSettle();
    expect(selected?.id, 'tt1:2:1');
    expect(await result.future, 'selected');
  });
}
