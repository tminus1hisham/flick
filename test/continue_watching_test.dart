import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/anime.dart';
import 'package:flick/downloads.dart';
import 'package:flick/history.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/resume_source.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/anime.dart';
import 'package:flick/screens/continue_watching.dart';
import 'package:flick/screens/discover.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'player_screen_test.dart' show FakeEngine;

const _video = (id: 'tt1:2:3', title: 'Third episode', season: 2, episode: 3,
  released: null, thumbnail: null, imdb: null);
const _source = {'id': 'test', 'name': 'Test source', 'types': ['movie', 'series'],
  'resources': ['stream'], 'catalogs': []};
final _testAddon = Addon(_source, 'https://example.test', scopeId: 'resume-provider');
const AddonStream _freshStream = (name: 'Server A', title: '1080p release', infoHash: null, fileIdx: null,
  url: 'https://fresh.test/video?token=new', externalUrl: null, trackers: [], filename: 'episode.mp4',
  headers: {'X-Fresh': 'yes'}, subtitles: [], videoSize: null, videoHash: null, bingeGroup: null);

class _PlayerDownloads extends Downloads {
  @override
  Future<void> beginPlayback(Object owner, {int? torrentId}) async {}
  @override
  Future<void> endPlayback(Object owner) async {}
}

class _Addons extends Addons {
  bool fail = false, missing = false;
  bool enabled = true;
  List<AddonStream> found = [];
  @override
  List<Addon> get active => enabled ? [_testAddon] : [];
  Completer<Meta>? pending;
  final metas = <(String, String)>[], videos = <String>[];
  @override
  List<Catalog> get catalogs => [];
  @override
  Future<Meta> meta(String type, String id) async {
    metas.add((type, id));
    if (pending != null) return pending!.future;
    if (fail) throw StateError('Offline');
    return (id: id, type: type, name: 'Saved title', poster: null,
      background: null, logo: null, description: null, scope: null, releaseInfo: null, runtime: null,
      imdbRating: null, credits: null, genres: <String>[], trailers: const <Trailer>[], videos: missing ? <Video>[] : <Video>[
        _video, (id: 'kitsu:42:3', title: 'Kitsu episode', season: 1, episode: 3,
          released: null, thumbnail: null, imdb: null)]);
  }
  @override
  List<Addon> streamSources(String type, String videoId) => [Addon(_source, 'https://example.test')];
  @override
  Future<List<AddonStream>> streams(Addon addon, String type, String videoId) async {
    videos.add(videoId);
    return found;
  }
}

class _Anime extends Anime {
  final ids = <int>[], resolved = <AnimeEpisode>[];
  List<AnimeVariant> variants = [];
  @override
  Future<List<AnimeEpisode>> episodes(int id) async {
    ids.add(id);
    return [(animeId: id, id: 'fresh-catalog', number: 3, title: 'Fresh episode')];
  }
  @override
  Future<AnimeResolution> resolve(AnimeEpisode episode) async {
    resolved.add(episode);
    return (episode: episode, variants: variants);
  }
}

WatchProgress progress({String type = 'series', String id = 'tt1:2:3', String title = 'Saved title',
  int seconds = 123}) => WatchProgress(type: type, videoId: id, title: title, subtitle: 'Saved episode',
    position: Duration(seconds: seconds), duration: const Duration(minutes: 20));

void main() {
  final original = addons;
  final originalDownloads = downloads;
  late _Addons fake;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await history.load();
    await saved.load();
    await settings.load();
    addons = fake = _Addons();
  });
  tearDown(() {
    addons = original;
    downloads = originalDownloads;
    newPlayerEngine = MediaKitEngine.new;
    device.tv = false;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  Future<void> pump(WidgetTester tester, Widget home, {bool tv = false, bool settle = true}) async {
    device.tv = tv;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    tester.view.physicalSize = tv ? const Size(960, 540) : const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), shortcuts: tv ? tvShortcuts : null,
      home: home));
    if (settle) await tester.pumpAndSettle();
  }

  for (final tv in [false, true]) {
    testWidgets('artwork card resumes directly on saved server at millisecond checkpoint ($tv)', (tester) async {
      final engine = FakeEngine();
      newPlayerEngine = () => engine;
      downloads = _PlayerDownloads();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flick/torrent'), (c) async => c.method == 'online' ? true : null);
      fake.found = [_freshStream];
      final source = addonResumeSource(_freshStream, _testAddon)!;
      await history.save(WatchProgress(type: 'series', videoId: _video.id, title: 'Saved title',
        subtitle: 'Saved episode', source: source, position: const Duration(milliseconds: 123456),
        duration: const Duration(minutes: 20)));
      await pump(tester, const Scaffold(body: ContinueWatching()), tv: tv);
      expect(tester.widget<AspectRatio>(find.byType(AspectRatio)).aspectRatio, 16 / 9);
      expect(find.text('17:56 left'), findsOneWidget);
      await tester.tap(find.text('Resume · 2:03'));
      for (var i = 0; i < 15; i++) { await tester.pump(const Duration(milliseconds: 100)); }
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(find.byType(StreamsScreen), findsNothing);
      expect(engine.opened.single.url, _freshStream.url);
      expect(engine.opened.single.start, const Duration(milliseconds: 123456));
      expect(fake.videos, [_video.id]);
      final screen = tester.widget<PlayerScreen>(find.byType(PlayerScreen));
      expect(screen.starter!.current!.headers, {'X-Fresh': 'yes'});
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('missing saved server offers Retry and explicit picker without losing progress', (tester) async {
    final engine = FakeEngine();
    newPlayerEngine = () => engine;
    downloads = _PlayerDownloads();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flick/torrent'), (c) async => c.method == 'online' ? true : null);
    final source = addonResumeSource(_freshStream, _testAddon)!;
    final p = WatchProgress(type: 'series', videoId: _video.id, title: 'Saved title', source: source,
      position: const Duration(milliseconds: 123456), duration: const Duration(minutes: 20));
    await history.save(p);
    await pump(tester, WatchSourcesScreen(p));
    for (var i = 0; i < 15; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    expect(engine.opened, isEmpty);
    expect(find.text('Choose another server'), findsOneWidget);
    expect(history.entries.single.position, p.position);
    await tester.tap(find.text('Choose another server'));
    for (var i = 0; i < 15; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    expect(find.byType(StreamsScreen), findsOneWidget);
    expect(history.entries.single.position, p.position);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Miruro resumes the saved dub and server using fresh resolution', (tester) async {
    final engine = FakeEngine();
    newPlayerEngine = () => engine;
    downloads = _PlayerDownloads();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flick/torrent'), (c) async => c.method == 'online' ? true : null);
    const AnimeLink link = (url: 'https://fresh.test/anime', quality: '720p', server: 'beta',
      kind: AnimeLinkKind.hls, headers: {'X-Fresh': 'anime'});
    const AnimeVariant variant = (provider: 'provider', language: 'dub', streams: [link], downloads: [], subtitles: []);
    final anime = _Anime()..variants = [variant];
    addTearDown(anime.close);
    final p = WatchProgress(type: 'anime', videoId: 'anilist:20:3', title: 'Anime',
      source: miruroResumeSource(variant, link), position: const Duration(milliseconds: 123456),
      duration: const Duration(minutes: 20));
    await history.save(p);
    await pump(tester, WatchSourcesScreen(p, anime: anime), settle: false);
    for (var i = 0; i < 15; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    expect(engine.opened.single.url, link.url);
    expect(engine.opened.single.start, p.position);
    expect(anime.resolved.single.number, 3);
    final player = tester.widget<PlayerScreen>(find.byType(PlayerScreen));
    expect(player.starter!.checkpointSource, p.source);
    expect(player.starter!.current!.headers, link.headers);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a saved download resumes locally without contacting a provider', (tester) async {
    final root = Directory.systemTemp.createTempSync('continue-download');
    addTearDown(() => root.deleteSync(recursive: true));
    final file = File('${root.path}/film.mp4')..writeAsStringSync('fixture');
    final engine = FakeEngine();
    newPlayerEngine = () => engine;
    final local = _PlayerDownloads();
    downloads = local;
    const playback = (title: 'Offline movie', subtitle: null, logo: null, poster: null, type: 'movie',
      videoId: 'tt123', scope: null, season: null, episode: null, meta: null);
    final download = Download(hash: 'abc', magnet: 'magnet', file: 0, playback: playback, path: file.path);
    local.items.add(download);
    final p = WatchProgress(type: 'movie', videoId: 'tt123', title: 'Offline movie',
      source: ResumeSource('download', download.taskId), position: const Duration(milliseconds: 123456),
      duration: const Duration(minutes: 20));
    await history.save(p);
    await pump(tester, WatchSourcesScreen(p), settle: false);
    for (var i = 0; i < 15; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    expect(engine.opened.single.url, contains('film.mp4'));
    expect(engine.opened.single.start, p.position);
    expect(fake.metas, isEmpty);
    expect(fake.videos, isEmpty);
    expect(tester.widget<PlayerScreen>(find.byType(PlayerScreen)).downloadId, download.taskId);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  if (const bool.fromEnvironment('EXPORT_CONTINUE')) {
    for (final tv in [false, true]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('export Continue Watching artwork cards ($tv, $scale)', (tester) async {
          await tester.runAsync(() async {
            final font = FontLoader('Manrope');
            for (final weight in [400, 500, 600, 700, 800]) {
              font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
            }
            await font.load();
            final icons = FontLoader('MaterialIcons')..addFont(File(
              '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
              .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
            await icons.load();
          });
          await history.save(progress(title: 'A very long series title that spans the card'));
          await history.save(WatchProgress(type: 'movie', videoId: 'tt9', title: 'A quiet evening',
            position: const Duration(minutes: 42), duration: const Duration(minutes: 100)));
          final boundary = GlobalKey();
          await pump(tester, RepaintBoundary(key: boundary, child: const Scaffold(
            body: SafeArea(child: SingleChildScrollView(child: ContinueWatching())))), tv: tv);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
            try {
              final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
              await Directory('build/continue-watching-visual').create(recursive: true);
              await File('build/continue-watching-visual/${tv ? 'tv' : 'phone'}-$scale.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            } finally { image.dispose(); }
          });
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }

  for (final tv in [false, true]) {
    testWidgets('a next episode reads as one and opens with no resume choice (${tv ? 'TV' : 'phone'})', (tester) async {
      final semantics = tester.ensureSemantics();
      await history.save(WatchProgress(type: 'series', videoId: 'tt1:2:2', title: 'Saved title', position: const Duration(minutes: 20),
        duration: const Duration(minutes: 20)), next: WatchProgress(type: 'series', videoId: _video.id, title: 'Saved title',
          subtitle: 'Saved episode', position: Duration.zero, duration: Duration.zero, isNext: true));
      await pump(tester, const Scaffold(body: DiscoverScreen()), tv: tv);
      await tester.scrollUntilVisible(find.text('Continue Watching'), 250, scrollable: find.byType(Scrollable).first);
      expect(find.text('Next episode'), findsOneWidget);
      expect(find.textContaining('Resume'), findsNothing);
      if (tv) {
        final frame = tester.widget<FocusFrame>(find.widgetWithText(FocusFrame, 'Next episode').first);
        expect(frame.semanticLabel, 'Saved title, Saved episode, next episode');
        final detector = find.descendant(of: find.widgetWithText(FocusFrame, 'Next episode').first,
          matching: find.byType(FocusableActionDetector));
        tester.widget<FocusableActionDetector>(detector).focusNode!.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
      } else {
        expect(find.bySemanticsLabel('Saved title, Saved episode, next episode'), findsOneWidget);
        await tester.tap(find.text('Next episode'));
      }
      await tester.pumpAndSettle();
      expect(tester.widget<StreamsScreen>(find.byType(StreamsScreen)).video.id, _video.id);
      expect(find.textContaining('Resume'), findsNothing);
      semantics.dispose();
    });

    testWidgets('Discover resumes exact episode with fresh source lookup (${tv ? 'TV' : 'phone'})', (tester) async {
      final semantics = tester.ensureSemantics();
      await history.save(progress());
      await pump(tester, const Scaffold(body: DiscoverScreen()), tv: tv);
      await tester.scrollUntilVisible(find.text('Continue Watching'), 250, scrollable: find.byType(Scrollable).first);
      expect(find.text('Continue Watching'), findsOneWidget);
      final target = find.bySemanticsLabel('Saved title, Saved episode, resume at 2:03');
      if (tv) {
        final detector = find.descendant(of: find.widgetWithText(FocusFrame, 'Saved title').first,
          matching: find.byType(FocusableActionDetector));
        tester.widget<FocusableActionDetector>(detector).focusNode!.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
      } else {
        final node = tester.getSemantics(target);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        tester.binding.performSemanticsAction(SemanticsActionEvent(
          type: SemanticsAction.tap, nodeId: node.id, viewId: tester.view.viewId));
      }
      await tester.pumpAndSettle();
      expect(find.byType(StreamsScreen), findsOneWidget);
      expect(tester.widget<StreamsScreen>(find.byType(StreamsScreen)).video.id, _video.id);
      expect(fake.metas, [('series', 'tt1')]);
      expect(fake.videos, [_video.id]);
      Navigator.of(tester.element(find.byType(StreamsScreen))).pop();
      await tester.pumpAndSettle();
      expect(history.position('series', _video.id), const Duration(seconds: 123));
      await history.save(progress(seconds: 1140));
      await tester.pumpAndSettle();
      expect(find.text('Continue Watching'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  for (final identity in [('movie', 'tt1', 'tt1'), ('series', 'kitsu:42:3', 'kitsu:42')]) {
    testWidgets('resolves ${identity.$2} with the correct metadata identity', (tester) async {
      await pump(tester, WatchSourcesScreen(progress(type: identity.$1, id: identity.$2)));
      expect(fake.metas, [(identity.$1, identity.$3)]);
      // A movie is asked for early and again by the list (one request in the real client), so compare identities.
      expect(fake.videos.toSet(), {identity.$2});
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('missing episode and offline failures preserve progress and can retry', (tester) async {
    await history.save(progress());
    fake.fail = true;
    await pump(tester, WatchSourcesScreen(progress()));
    expect(find.text('Retry'), findsOneWidget);
    fake.fail = false;
    fake.missing = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(StreamsScreen), findsNothing);
    expect(fake.videos, isEmpty);
    fake.missing = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(StreamsScreen), findsOneWidget);
    expect(fake.metas.length, 3);
    expect(history.position('series', _video.id), const Duration(seconds: 123));
  });

  testWidgets('Miruro refreshes catalog episode identity before resolving sources', (tester) async {
    final anime = _Anime();
    addTearDown(anime.close);
    await pump(tester, WatchSourcesScreen(progress(type: 'anime', id: 'anilist:20:3'), anime: anime));
    expect(find.byType(AnimeSourcesScreen), findsOneWidget);
    expect(anime.ids, [20]);
    expect(anime.resolved.single.id, 'fresh-catalog');
    expect(anime.resolved.single.number, 3);
    expect(fake.metas, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV can reveal and select later checkpoints at larger text', (tester) async {
    for (var i = 0; i < 12; i++) {
      await history.save(progress(id: 'tt1:2:$i', title: 'Video $i'));
    }
    await pump(tester, const Scaffold(body: ContinueWatching()), tv: true);
    final detectors = find.byType(FocusableActionDetector);
    tester.widget<FocusableActionDetector>(detectors.first).focusNode!.requestFocus();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    final focused = FocusManager.instance.primaryFocus!.context!
      .findAncestorWidgetOfExactType<FocusFrame>()!;
    expect(focused.semanticLabel, startsWith('Video 1,'));
    expect(tester.getRect(find.text('Video 1')).overlaps(const Rect.fromLTWH(0, 0, 960, 540)), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back during metadata lookup safely ignores its late result', (tester) async {
    fake.pending = Completer<Meta>();
    await pump(tester, const Scaffold(body: ContinueWatching()));
    final context = tester.element(find.byType(ContinueWatching));
    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchSourcesScreen(progress())));
    await tester.pumpAndSettle();
    expect(find.text('Finding sources…'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    fake.pending!.completeError(StateError('late failure'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
