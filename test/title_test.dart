import 'package:flick/kit/notice.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/kit/progress.dart';
import 'package:flick/kit/choice.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flick/addons.dart';
import 'package:flick/moviepire.dart';
import 'package:flick/downloads.dart';
import 'package:flick/playback.dart';
import 'package:flick/history.dart';
import 'package:flick/screens/replay.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A row's release name may break after its dots and dashes.
Finder _release(String name) => find.text(name.replaceAllMapped(RegExp(r'[.\-_](?=\w)'), (m) => '${m[0]}\u200B'));

class _Addon implements Addon {
  @override
  String get scopeId => id;
  _Addon(this.name);
  @override
  final String name;
  @override
  String get id => name;
  @override
  String get base => 'https://$name.example';
  @override
  bool get bundled => false;
  @override
  bool get locked => false;
  @override
  bool serves(String resource, String type, String id) => true;
  @override
  List<Catalog> get catalogs => const [];
  @override
  String get capability => 'Streams';
}

class _Moviepire extends _Addon {
  _Moviepire() : super('Moviepire');
  @override
  String get id => moviepireId;
  @override
  bool get bundled => true;
}

class _SlowMeta extends _Addons {
  _SlowMeta(this.pending, {super.sources, super.results}) : super(_meta('movie'));
  final Future<Meta> pending;
  @override
  Future<Meta> meta(String type, String id) => pending;
}

/// Answers from [results] by addon name: a stream list, or an error to throw.
class _Addons extends Addons {
  _Addons(this.m, {this.sources = const [], this.results = const {}});
  final Meta m;
  final List<Addon> sources;
  final Map<String, Object> results;
  int metaRequests = 0;
  final streamRequests = <String>[];

  @override
  Future<Meta> meta(String type, String id) async { metaRequests++; return m; }
  @override
  List<Addon> streamSources(String type, String videoId) => sources;
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async {
    streamRequests.add(a.name);
    return switch (results[a.name]) { final List<AddonStream> l => l, final e => throw e! };
  }
  @override
  Future<List<AddonStream>> moviepireStreams(String type, String videoId, {required Object owner}) async =>
      streams(sources.single, type, videoId);
}

class _Downloads extends Downloads {
  final requests = <({String url, Map<String, String> headers, StreamDownload data})>[];
  Completer<void>? pending;
  var fail = false;

  @override
  Future<void> enqueueStream({
    required String url,
    Map<String, String> headers = const {},
    required String title,
    String? poster,
    required Playback playback,
    List<Subtitle> subtitles = const [],
  }) async {
    requests.add((url: url, headers: headers,
        data: StreamDownload(title: title, poster: poster, playback: playback, subtitles: subtitles)));
    if (pending != null) await pending!.future;
    if (fail) throw StateError('Queue unavailable');
  }
}

AddonStream _stream(String title, {
  String? infoHash = 'ed0afbc1',
  String? externalUrl,
  String? name,
  String? url,
  Map<String, String> headers = const {},
}) => (
      name: name,
      title: title,
      infoHash: infoHash,
      fileIdx: null,
      url: url,
      externalUrl: externalUrl,
      trackers: const [],
      filename: null,
      headers: headers,
      subtitles: const [],
      videoSize: null,
      videoHash: null,
      bingeGroup: null,
    );

Meta _meta(String type, [List<Video> videos = const [], bool artwork = false]) => (
      id: 'tt1',
      type: type,
      name: 'Rick and Morty',
      poster: artwork ? 'https://images.example/poster.jpg' : null,
      background: null,
      logo: artwork ? 'https://images.example/logo.png' : null,
      description: null,
      scope: null, releaseInfo: '2013',
      runtime: null,
      imdbRating: null, credits: null,
      genres: const ['Animation'],
      trailers: const <Trailer>[],
      videos: videos,
    );

Future<void> _open(WidgetTester tester, Addons fake, String type) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addons = fake;
  await tester.pumpWidget(MaterialApp(
    theme: flickTheme(),
    home: TitleScreen((id: 'tt1', type: type, name: 'Rick and Morty', poster: null, scope: null, releaseInfo: null)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  final originalAddons = addons;
  final originalDownloads = downloads;
  final originalDescribe = describeStream;

  setUp(() => describeStream = (s) => (
        quality: '1080p',
        seeders: s.title!.contains('unknown') ? null : 284,
        size: '812 MB',
        origin: '1337x',
        lines: [s.title!],
      ));

  tearDown(() {
    addons = originalAddons;
    downloads = originalDownloads;
    describeStream = originalDescribe;
  });

  testWidgets('a movie asks its sources for streams while the meta is still loading; a series waits', (tester) async {
    for (final type in ['movie', 'series']) {
      final pending = Completer<Meta>();
      final fake = _SlowMeta(pending.future, sources: [_Addon('One')], results: {'One': [_stream('First')]});
      addons = fake;
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: TitleScreen(
        key: ValueKey(type), (id: 'tt1', type: type, name: 'Rick and Morty', poster: null, scope: null, releaseInfo: null))));
      await tester.pump();
      expect(fake.streamRequests, type == 'movie' ? ['One'] : isEmpty);
      pending.complete(_meta(type));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('movie refresh reloads metadata and all stream providers', (tester) async {
    final fake = _Addons(_meta('movie'), sources: [_Addon('One'), _Addon('Two')],
      results: {'One': [_stream('First')], 'Two': [_stream('Second')]});
    await _open(tester, fake, 'movie');
    expect(fake.metaRequests, 1);
    fake.streamRequests.clear();
    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pumpAndSettle();
    expect(fake.metaRequests, 2);
    expect(fake.streamRequests, ['One', 'Two']);
    expect(find.text('First'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('stream row text', () {
    setUp(() => describeStream = describe);

    testWidgets('telemetry and a flags-only line are not repeated as text', (tester) async {
      await _open(tester, _Addons(_meta('movie'), sources: [_Addon('One')], results: {'One': [
        _stream('The Kid 1921 1080p BluRay\n👤 38 💾 1.11 GB ⚙️ MagnetDL\n🇬🇧 / 🇪🇸 / 🇫🇷'),
      ]}), 'movie');
      expect(find.text('The Kid 1921 1080p BluRay'), findsOneWidget);
      expect(find.text('38 1.11 GB MagnetDL'), findsNothing);
      expect(find.text('/ / /'), findsNothing);
      expect(find.textContaining('1.11 GB', findRichText: true), findsOneWidget);
    });

    testWidgets('a stream with no release text names the title, not its quality again', (tester) async {
      await _open(tester, _Addons(_meta('movie'), sources: [_Addon('One')], results: {'One': [
        _stream('💾 859.37 MB', name: '1080p'),
      ]}), 'movie');
      expect(find.text('1080p'), findsOneWidget);
      expect(find.text('859.37 MB'), findsNothing);
      // The page's own title, and the row's.
      expect(find.text('Rick and Morty'), findsNWidgets(2));
    });
  });

  group('Moviepire lookup outcome', () {
    Addons fake(Object result) => _Addons(_meta('movie'), sources: [_Moviepire()], results: {'Moviepire': result});
    final prompt = find.text('Find Moviepire sources');

    testWidgets('cancelling returns to the prompt rather than reporting a failure', (tester) async {
      await _open(tester, fake(const MoviepireException('Moviepire lookup was cancelled.', cancelled: true)), 'movie');
      await tester.tap(prompt);
      await tester.pumpAndSettle();
      expect(find.text("Moviepire didn't answer"), findsNothing);
      expect(find.text('Moviepire lookup was cancelled.'), findsNothing);
      expect(prompt, findsOneWidget);
    });

    testWidgets('a real failure still says so and offers Retry', (tester) async {
      await _open(tester, fake(const MoviepireException('Moviepire took too long. Try again.')), 'movie');
      await tester.tap(prompt);
      await tester.pumpAndSettle();
      expect(find.text("Moviepire didn't answer"), findsOneWidget);
      expect(find.text('Moviepire took too long. Try again.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  testWidgets('scrolled content passes under a solid bar, and the artwork keeps the top at rest', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 40);
    await _open(tester, _Addons(_meta('movie'), sources: [_Addon('One')],
      results: {'One': [for (var i = 0; i < 60; i++) _stream('Release $i')]}), 'movie');
    final bar = find.byKey(const ValueKey('title-bar'));
    final touch = find.ancestor(of: bar, matching: find.byType(IgnorePointer)).first;
    expect(tester.widget<Opacity>(bar).opacity, 0);
    expect(tester.widget<IgnorePointer>(touch).ignoring, isTrue);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(bar).opacity, 1);
    expect(tester.widget<IgnorePointer>(touch).ignoring, isFalse);
    final rect = tester.getRect(bar);
    expect(rect.top, 0);
    expect(rect.bottom, greaterThanOrEqualTo(tester.getRect(find.byType(BackButton)).bottom));
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(bar).opacity, 0);
  });

  test('stream filenames sanitize titles and keep the URL extension without its query', () {
    expect(streamDownloadFilename('  Rick: Morty / Pilot?  ', 'https://cdn.example/video.MKV?token=secret#part'),
        'Rick_ Morty _ Pilot_.MKV');
    expect(streamDownloadFilename('Episode', 'https://cdn.example/video.mp4', season: 4, episode: 2),
        'Episode S04E02.mp4');
    expect(streamDownloadFilename('Special', 'https://cdn.example/video.webm', season: 0, episode: 100),
        'Special S00E100.webm');
  });

  test('stream filenames use MP4 when the URL has no extension', () {
    expect(streamDownloadFilename('Film', 'https://cdn.example/play?file=film.mkv'), 'Film.mp4');
    expect(streamDownloadFilename('Film', 'https://cdn.example/video/'), 'Film.mp4');
    expect(streamDownloadFilename('Film', 'https://cdn.example/video'), 'Film.mp4');
    expect(streamDownloadFilename('Film', 'https://cdn.example/video.mp4', season: 1), 'Film.mp4');
  });

  test('stream filenames handle empty, reserved and long titles safely', () {
    expect(streamDownloadFilename(' ... ', 'https://cdn.example/video'), 'Video.mp4');
    expect(streamDownloadFilename('CON', 'https://cdn.example/video'), '_CON.mp4');
    expect(streamDownloadFilename('nul.txt', 'https://cdn.example/video'), '_nul.txt.mp4');
    expect(streamDownloadFilename('A\\B<C>D"E|F*G\u0000.', 'https://cdn.example/video'),
        'A_B_C_D_E_F_G_.mp4');
    final title = List.filled(200, '😀').join();
    final name = streamDownloadFilename(title, 'https://cdn.example/video');
    expect(name, '${List.filled(160, '😀').join()}.mp4');
    expect(name.contains('\uFFFD'), isFalse);
  });

  test('stream metadata round trips episode playback without online Up Next', () {
    final meta = _meta('series', [
      (id: 'tt1:4:2', title: 'The Old Man and the Seat', season: 4, episode: 2,
          released: null, thumbnail: null, imdb: null),
    ], true);
    final p = episodePlayback(meta, meta.videos.single);
    expect(p.logo, meta.logo);
    expect(p.poster, meta.poster);
    final data = StreamDownload(title: p.title, poster: 'https://images.example/poster.jpg', playback: p);
    final encoded = data.toMetaData();
    final decoded = StreamDownload.fromMetaData(encoded)!;

    expect(decoded.title, data.title);
    expect(decoded.poster, data.poster);
    expect(decoded.playback, (
      title: p.title,
      subtitle: p.subtitle,
      logo: p.logo,
      poster: p.poster ?? data.poster,
      type: p.type,
      videoId: p.videoId,
      season: p.season,
      episode: p.episode,
      scope: null, meta: null,
    ));
    final json = jsonDecode(encoded) as Map<String, dynamic>;
    expect((json['playback'] as Map).containsKey('meta'), isFalse);
    expect(json.containsKey('headers'), isFalse);
    expect(json.containsKey('url'), isFalse);
  });

  test('stream metadata round trips a movie and ignores metadata without stream fields', () {
    const Playback p = (
      title: 'The Kid',
      subtitle: null,
      logo: 'https://images.example/movie-logo.png',
      poster: 'https://images.example/movie-cover.jpg',
      type: 'movie',
      videoId: 'tt123',
      season: null,
      episode: null,
      scope: null, meta: null,
    );
    const data = StreamDownload(title: 'The Kid', playback: p);
    final decoded = StreamDownload.fromMetaData(data.toMetaData())!;

    expect(decoded.title, 'The Kid');
    expect(decoded.poster, isNull);
    expect(decoded.playback, p);
    expect(StreamDownload.fromMetaData(jsonEncode({'Id': 'x', 'Name': 'Film'})), isNull);
  });

  test('older download metadata keeps its poster without requiring new artwork fields', () {
    final decoded = StreamDownload.fromMetaData(jsonEncode({
      'flickDownload': 'stream', 'title': 'Old download',
      'poster': 'https://images.example/old-cover.jpg',
      'playback': {'title': 'Old download', 'subtitle': null, 'type': 'movie',
        'videoId': 'tt-old', 'season': null, 'episode': null},
    }))!;
    expect(decoded.playback.logo, isNull);
    expect(decoded.playback.poster, decoded.poster);
  });

  testWidgets('a movie groups streams per source, and a failing source keeps the others', (tester) async {
    await _open(
        tester,
        _Addons(_meta('movie'), sources: [_Addon('Northstar'), _Addon('Open Reel')], results: {
          'Northstar': [_stream('The.Kid.1921.1080p')],
          'Open Reel': AddonException(AddonError.unreachable),
        }),
        'movie');

    expect(find.text('Northstar'), findsWidgets); // group heading + filter chip
    expect(_release('The.Kid.1921.1080p'), findsOneWidget);
    expect(find.text("Open Reel didn't answer"), findsOneWidget);
    expect(find.text('Check your connection.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.widgetWithText(FlickChoice, 'All'), findsOneWidget);
  });

  testWidgets('Windows torrent rows offer downloads alongside direct links', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await _open(
          tester,
          _Addons(_meta('movie'), sources: [_Addon('Northstar'), _Addon('Open Reel')], results: {
            'Northstar': [_stream('The.Kid.1921.1080p'), _stream('The.Kid.1921.720p')],
            'Open Reel': [_stream('The.Kid.direct', infoHash: null, url: 'https://video.example/kid.mp4')],
          }),
          'movie');

      expect(_release('The.Kid.1921.1080p'), findsOneWidget);
      expect(find.textContaining('need the Android app'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Download torrent')), findsWidgets);
      expect(find.byTooltip('Download torrent'), findsNWidgets(2));
      expect(_release('The.Kid.direct'), findsOneWidget);
      expect(_downloadButton(), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('without a torrent engine (iOS), torrent rows give way to a count and direct links stay playable', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _open(
          tester,
          _Addons(_meta('movie'), sources: [_Addon('Northstar'), _Addon('Open Reel')], results: {
            'Northstar': [_stream('The.Kid.1921.1080p'), _stream('The.Kid.1921.720p')],
            'Open Reel': [_stream('The.Kid.direct', infoHash: null, url: 'https://video.example/kid.mp4')],
          }),
          'movie');

      expect(_release('The.Kid.1921.1080p'), findsNothing);
      expect(find.text('2 torrent streams need the Android app'), findsOneWidget);
      expect(find.text('Nothing found'), findsNothing);
      expect(_release('The.Kid.direct'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('quality chips narrow rows, keep Unknown reachable and say when nothing matches', (tester) async {
    describeStream = (s) => (
          quality: s.title!.contains('720') ? '720p' : s.title!.contains('4k') ? '4K' : 'Unknown',
          seeders: 1, size: null, origin: null, lines: [s.title!],
        );
    await _open(
        tester,
        _Addons(_meta('movie'), sources: [_Addon('Northstar'), _Addon('Open Reel')], results: {
          'Northstar': [_stream('Movie 720'), _stream('Movie 4k')],
          'Open Reel': [_stream('Movie mystery')],
        }),
        'movie');

    expect(find.widgetWithText(FlickChoice, 'Any quality'), findsOneWidget);
    await tester.tap(find.widgetWithText(FlickChoice, '720p')); await tester.pumpAndSettle();
    expect(find.text('Movie 720'), findsOneWidget);
    expect(find.text('Movie 4k'), findsNothing);
    expect(find.text('Movie mystery'), findsNothing);
    expect(find.text('No 720p streams from this source', skipOffstage: false), findsOneWidget); // Open Reel
    final unknown = find.widgetWithText(FlickChoice, 'Unknown');
    await tester.ensureVisible(unknown); await tester.pumpAndSettle(); // the filters keep to one line
    await tester.tap(unknown); await tester.pumpAndSettle();
    expect(find.text('Movie mystery', skipOffstage: false), findsOneWidget);
    expect(find.text('Nothing found'), findsNothing);
  });

  testWidgets('timed out stream lookup explains the delay and retries only the failed source', (tester) async {
    final fake = _Addons(_meta('movie'), sources: [_Addon('Northstar'), _Addon('Open Reel')], results: {
      'Northstar': [_stream('Available movie')],
      'Open Reel': AddonException(AddonError.timeout),
    });
    await _open(tester, fake, 'movie');
    expect(find.text('It took too long to respond.'), findsOneWidget);
    expect(find.text('Available movie'), findsOneWidget);
    fake.results['Open Reel'] = [_stream('Recovered movie')];
    await tester.ensureVisible(find.text('Retry')); await tester.pumpAndSettle();
    await tester.tap(find.text('Retry')); await tester.pumpAndSettle();
    // This fake counts calls to streams(); the real client joins the early request and the list's into one.
    expect(fake.streamRequests, ['Northstar', 'Open Reel', 'Northstar', 'Open Reel', 'Open Reel']);
    expect(find.text('Recovered movie'), findsOneWidget);
    expect(find.text('It took too long to respond.'), findsNothing);
  });

  testWidgets('unknown seeders read "—", never 0', (tester) async {
    await _open(
        tester,
        _Addons(_meta('movie'),
            sources: [_Addon('Northstar')], results: {'Northstar': [_stream('unknown seeders')]}),
        'movie');

    expect(find.textContaining('—'), findsOneWidget);
    expect(find.textContaining(' 0'), findsNothing);
    expect(find.bySemanticsLabel('1080p, unknown seeders, 812 MB, from 1337x'), findsOneWidget);
  });

  testWidgets('a framed notice keeps the page gutters', (tester) async {
    await _open(tester, _Addons(_meta('series')), 'series');
    final notice = tester.getRect(find.byType(FlickNotice));
    expect((notice.left, notice.right), (20, 380));
  });

  testWidgets('no stream sources asks to add one', (tester) async {
    await _open(tester, _Addons(_meta('movie')), 'movie');

    expect(find.text('Install a stream source to find playable links'), findsOneWidget);
    expect(find.text('Add a source'), findsOneWidget);
  });

  testWidgets('an externalUrl stream is a where-to-watch row, not a stream found', (tester) async {
    await _open(
        tester,
        _Addons(_meta('movie'), sources: [_Addon('WatchHub')], results: {
          'WatchHub': [_stream('Rent · Buy', name: 'Rakuten TV', infoHash: null, externalUrl: 'https://rakuten.tv')],
        }),
        'movie');

    expect(find.text('Where to watch'), findsOneWidget);
    expect(find.text('Rakuten TV'), findsOneWidget);
    expect(find.text('WatchHub · Opens another app or website.'), findsOneWidget);
    expect(find.bySemanticsLabel('Rakuten TV, Rent · Buy. Opens another app or website.'), findsOneWidget);
    expect(find.text('No streams for this movie'), findsOneWidget);
  });

  testWidgets('a noHandler error from openExternal shows the URL inline', (tester) async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'), (call) async {
      throw PlatformException(code: 'noHandler', message: 'No app can open this link');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'), null));
    await _open(
        tester,
        _Addons(_meta('movie'), sources: [_Addon('WatchHub')], results: {
          'WatchHub': [_stream('Rent · Buy', name: 'Rakuten TV', infoHash: null, externalUrl: 'https://rakuten.tv/x')],
        }),
        'movie');

    await tester.tap(find.text('Rakuten TV'));
    await tester.pump();
    await tester.pump();

    expect(find.text('No browser on this device. Open on your phone:'), findsOneWidget);
    expect(find.text('https://rakuten.tv/x'), findsOneWidget);
    expect(find.text("Couldn't open Rakuten TV"), findsNothing);
  });

  testWidgets('URL and torrent streams show an accessible 48 dp download button, services none', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(
        tester,
        _Addons(_meta('movie'), sources: [_Addon('Northstar')], results: {
          'Northstar': [
            _stream('Direct file', infoHash: null, url: 'https://cdn.example/video.mp4'),
            _stream('Torrent'),
            _stream('Mixed torrent', url: 'https://cdn.example/mixed.mp4'),
            _stream('Service', infoHash: null, externalUrl: 'https://service.example'),
            _stream('Mixed service', infoHash: null, url: 'https://cdn.example/offer.mp4',
                externalUrl: 'https://service.example/offer'),
          ],
        }),
        'movie');

    expect(_downloadButton(), findsOneWidget);
    expect(find.bySemanticsLabel('Download'), findsOneWidget);
    // Step 04: torrent streams (incl. infoHash + url) download through the engine.
    expect(find.byTooltip('Download torrent'), findsNWidgets(2));
    final size = tester.getSize(_downloadButton());
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    semantics.dispose();
  });

  testWidgets('download tap passes stream headers and shows queued state without opening playback', (tester) async {
    final fake = _Downloads()..pending = Completer<void>();
    downloads = fake;
    await _open(
        tester,
        _Addons(_meta('movie'), sources: [_Addon('Northstar')], results: {
          'Northstar': [
            _stream('Direct file', infoHash: null, url: 'https://cdn.example/video.mp4',
                headers: const {'Referer': 'https://source.example'}),
          ],
        }),
        'movie');

    await tester.tap(_downloadButton());
    await tester.pump();

    expect(fake.requests, hasLength(1));
    expect(fake.requests.single.url, 'https://cdn.example/video.mp4');
    expect(fake.requests.single.headers, {'Referer': 'https://source.example'});
    expect(fake.requests.single.data.title, 'Rick and Morty');
    expect(fake.requests.single.data.playback.videoId, 'tt1');
    expect(find.text('Queuing…'), findsOneWidget);
    expect(tester.widget<FlickButton>(find.widgetWithIcon(FlickButton, Icons.download_outlined)).onPressed, isNull);

    fake.pending!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Queued'), findsOneWidget);
    expect(find.text('Queuing…'), findsNothing);
    expect(tester.widget<FlickButton>(find.widgetWithIcon(FlickButton, Icons.check)).onPressed, isNull);
    expect(fake.requests, hasLength(1));
    expect(find.byType(TitleScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed download queue shows inline feedback and can retry', (tester) async {
    final fake = _Downloads()..fail = true;
    downloads = fake;
    await _open(
        tester,
        _Addons(_meta('movie'), sources: [_Addon('Northstar')], results: {
          'Northstar': [_stream('Direct file', infoHash: null, url: 'https://cdn.example/video.mp4')],
        }),
        'movie');

    await tester.tap(_downloadButton());
    await tester.pumpAndSettle();

    expect(find.text("Couldn't queue download. Try again."), findsOneWidget);
    expect(find.text('Queued'), findsNothing);
    fake.fail = false;
    await tester.tap(_downloadButton());
    await tester.pumpAndSettle();

    expect(fake.requests, hasLength(2));
    expect(find.text('Queued'), findsOneWidget);
    expect(find.text("Couldn't queue download. Try again."), findsNothing);
  });

  testWidgets('episode download retains season, episode and canonical video identity', (tester) async {
    final fake = _Downloads();
    downloads = fake;
    const Video video = (
      id: 'tt1:4:2', title: 'The Old Man and the Seat', season: 4, episode: 2,
      released: null, thumbnail: null, imdb: null,
    );
    final meta = _meta('series', [video]);
    addons = _Addons(meta, sources: [_Addon('Northstar')], results: {
      'Northstar': [_stream('Direct episode', infoHash: null, url: 'https://cdn.example/episode.mkv')],
    });
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: StreamsScreen(meta, video)));
    await tester.pumpAndSettle();

    await tester.tap(_downloadButton());
    await tester.pumpAndSettle();

    final p = fake.requests.single.data.playback;
    expect(p.videoId, 'tt1:4:2');
    expect(p.season, 4);
    expect(p.episode, 2);
    expect(p.subtitle, 'S4 E2 · The Old Man and the Seat');
    expect(find.text('Queued'), findsOneWidget);
  });

  testWidgets('sources that answered with nothing share one line under the ones that have streams', (tester) async {
    await _open(tester, _Addons(_meta('movie'), sources: [_Addon('Empty A'), _Addon('Northstar'), _Addon('Empty B')],
      results: {'Empty A': <AddonStream>[], 'Northstar': [_stream('Found')], 'Empty B': <AddonStream>[]}), 'movie');
    expect(find.text('All sources'), findsOneWidget);
    expect(find.text('No streams from Empty A, Empty B'), findsOneWidget);
    expect(find.byType(FlickChoice), findsNothing, reason: 'an empty source is no filter, and one source needs none');
    expect(tester.getTopLeft(find.text('No streams from Empty A, Empty B')).dy,
      greaterThan(tester.getTopLeft(find.text('Found')).dy));
    expect(find.text('Nothing found'), findsNothing);
  });

  group('main button', () {
    Video ep(int s, int e, {DateTime? released}) => (id: 'tt1:$s:$e', title: 'Episode $e', season: s, episode: e,
      released: released ?? DateTime(2013), thumbnail: null, imdb: null);
    WatchProgress at(String type, String id, Duration position) => WatchProgress(type: type, videoId: id,
      title: 'Rick and Morty', position: position, duration: const Duration(hours: 1));

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await history.load();
      addons = _Addons(_meta('movie'), sources: [_Addon('Northstar')]);
    });
    tearDown(() => history.clear());

    test('a film: Play, then where it resumes, then Play once finished', () async {
      final film = _meta('movie');
      expect(mainPlay(film)?.label, 'Play');
      expect(replayLabel(film), isNull);
      await history.save(at('movie', 'tt1', const Duration(minutes: 30)));
      expect(mainPlay(film)?.label, 'Resume 30:00');
      expect(replayLabel(film), 'Restart');
      await history.setWatched('movie', 'tt1', true);
      expect(mainPlay(film)?.label, 'Play');
      expect(replayLabel(film), 'Rewatch');
    });

    test('a show: the first episode, the half-watched one, the one after a finished one, nothing when caught up', () async {
      final show = _meta('series', [ep(1, 1), ep(1, 2), ep(1, 3, released: DateTime(2099))]);
      expect(mainPlay(show)?.label, 'Play S1 E1');
      expect(replayLabel(show), isNull, reason: 'nothing to restart yet');
      await history.save(at('series', 'tt1:1:1', const Duration(minutes: 20)));
      expect(mainPlay(show)?.label, 'Resume S1 E1');
      expect(replayLabel(show), 'Restart');
      await history.setWatched('series', 'tt1:1:1', true);
      expect(mainPlay(show)?.playback.videoId, 'tt1:1:2');
      expect(mainPlay(show)?.label, 'Play S1 E2');
      await history.setWatched('series', 'tt1:1:2', true);
      expect(mainPlay(show), isNull, reason: 'the third episode has not aired');
    });

    testWidgets('Resume shows how far the film got and what is left', (tester) async {
      addons = _Addons(_meta('movie'), sources: [_Addon('Northstar')], results: {'Northstar': [_stream('Film 1080p')]});
      await history.save(at('movie', 'tt1', const Duration(minutes: 15)));
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const TitleScreen(
        (id: 'tt1', type: 'movie', name: 'Film', poster: null, scope: null, releaseInfo: null))));
      await tester.pumpAndSettle();
      expect(find.text('45:00 left'), findsOneWidget);
      expect(tester.widget<FlickProgress>(find.byType(FlickProgress)).value, 0.25);
    });

    test('nothing without a source that can start by itself', () {
      addons = _Addons(_meta('movie'));
      expect(mainPlay(_meta('movie')), isNull);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('Play is above the fold on a small phone at ${scale}x, and the long synopsis opens in place', (tester) async {
        final semantics = tester.ensureSemantics();
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final Meta film = (id: 'tt1', type: 'movie', name: 'A Fairly Long Film Title That Wraps', poster: null, background: null,
          logo: null, description: 'What happens in it. ' * 30, scope: null, releaseInfo: '2013', runtime: '148 min',
          imdbRating: '8.8', credits: (directors: ['Ada Example'], cast: ['Ben Example', 'Cy Example']),
          genres: const ['Action'], trailers: const <Trailer>[], videos: const <Video>[]);
        addons = _Addons(film, sources: [_Addon('Northstar')], results: {'Northstar': [_stream('Film 1080p')]});
        await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const TitleScreen(
          (id: 'tt1', type: 'movie', name: 'Film', poster: null, scope: null, releaseInfo: null))));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getBottomLeft(find.widgetWithText(FlickButton, 'Play')).dy, lessThan(400));
        expect(find.text('IMDb 8.8 · 2013 · 148 min'), findsOneWidget);
        expect(find.text('Director  Ada Example', findRichText: true, skipOffstage: false), findsOneWidget);
        expect(find.text('Cast  Ben Example, Cy Example', findRichText: true, skipOffstage: false), findsOneWidget);

        final synopsis = find.bySemanticsLabel(film.description!);
        expect(tester.getSemantics(synopsis), isSemantics(hasExpandedState: true, isExpanded: false));
        await tester.ensureVisible(find.text('More'));
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        expect(find.text('Less'), findsOneWidget);
        expect(tester.getSemantics(synopsis), isSemantics(hasExpandedState: true, isExpanded: true));
        semantics.dispose();
      });
    }
  });

  testWidgets('Trailer opens outside the app, and says so when nothing can open it', (tester) async {
    final film = _meta('movie');
    final Meta withTrailer = (id: film.id, type: film.type, name: film.name, poster: null, background: null, logo: null,
      description: null, scope: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null, genres: const [],
      trailers: const [(source: 'P6AaSMfXHbA', youtube: true)], videos: const <Video>[]);
    var works = true;
    final opened = <Object?>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'), (call) async {
      opened.add(call.arguments);
      return works ? null : throw PlatformException(code: 'noHandler');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'), null));
    await _open(tester, _Addons(film), 'movie');
    expect(find.text('Trailer'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, _Addons(withTrailer), 'movie');
    await tester.tap(find.text('Trailer')); await tester.pumpAndSettle();
    expect('$opened', contains('P6AaSMfXHbA'));
    expect(find.textContaining('Could not open the trailer'), findsNothing);
    works = false;
    await tester.tap(find.text('Trailer')); await tester.pumpAndSettle();
    expect(find.textContaining('Could not open the trailer'), findsOneWidget);
  });

  testWidgets('a series shows season chips and episodes; a future episode is not tappable', (tester) async {
    Video ep(String id, int s, int e, String title, DateTime released) =>
        (id: id, title: title, season: s, episode: e, released: released, thumbnail: null, imdb: null);
    await _open(
        tester,
        _Addons(_meta('series', [
          ep('tt1:1:1', 1, 1, 'Pilot', DateTime(2013, 12, 2)),
          ep('tt1:4:2', 4, 2, 'The Old Man and the Seat', DateTime(2019, 11, 17)),
          ep('tt1:4:3', 4, 3, 'One Crew over the Crewcoo', DateTime(2099, 11, 12)),
        ])),
        'series');

    expect(find.widgetWithText(FlickChoice, 'S1'), findsOneWidget);
    expect(find.text('E1 · Pilot'), findsOneWidget);

    await tester.tap(find.widgetWithText(FlickChoice, 'S4'));
    await tester.pumpAndSettle();
    expect(find.text('E2 · The Old Man and the Seat'), findsOneWidget);
    expect(find.text('Airs 12 Nov'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel(RegExp('Airs 12 Nov'))),
        isSemantics(hasEnabledState: true, isEnabled: false));

    await tester.tap(find.text('Airs 12 Nov'));
    await tester.pumpAndSettle();
    expect(find.text('Streams'), findsNothing);

    await tester.tap(find.text('E2 · The Old Man and the Seat'));
    await tester.pumpAndSettle();
    expect(find.text('Streams'), findsOneWidget);
    expect(find.text('Rick and Morty · S4 E2'), findsOneWidget);
  });
}

/// The kit's button shows tooltips on desktop only, so find the download button by its `tooltip` property.
Finder _downloadButton() => find.byWidgetPredicate((w) => w is FlickButton && w.tooltip == 'Download');
