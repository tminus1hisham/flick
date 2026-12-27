import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/history.dart';
import 'package:flick/kit/cached_image.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/main.dart';
import 'package:flick/live.dart';
import 'package:flick/screens/discover.dart';
import 'package:flick/screens/live.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Real-font renders of Home, Title, Search and Live:
/// flutter test --dart-define=EXPORT_TITLE_HOME=true test/title_home_export_test.dart
/// Narrow it with --dart-define=EXPORT_DEVICE=phone (windows, tv) and --dart-define=EXPORT_STATES=search,live.
/// States ending in -loading, -error, -empty, -nosource or -failed show what the page does without an answer; states starting
/// with motion save one frame every 40 ms, with animations on. Both are only drawn when EXPORT_STATES names them.
/// Artwork is an optional build-only fixture (public Cinemeta answers) in build/browse-refresh-art; renders land in
/// build/browse-refresh-visual.
const art = 'build/browse-refresh-art';
const _device = String.fromEnvironment('EXPORT_DEVICE'), _states = String.fromEnvironment('EXPORT_STATES');

class _Games extends LiveClient {
  @override
  Future<List<LiveEvent>> events(int sport) async {
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
    LiveEvent game(int id, String name, String league, int hours, int status) =>
      (id: id, sport: sport, name: name, league: league, start: today.add(Duration(hours: hours)), status: status);
    return [
      game(1, 'Arsenal vs Chelsea', 'English Premier League', 15, 100), game(2, 'Real Madrid vs Barcelona', 'Spain: LaLiga', 16, 100),
      game(3, 'Liverpool vs Manchester City', 'English Premier League', 23, 0), game(4, 'Napoli vs Roma', 'Italy: Serie A', 39, 0),
      game(5, 'Wolverhampton Wanderers vs Brighton & Hove Albion', 'English Premier League', 90, 0),
      game(6, 'Porto vs Benfica', 'Portugal: Primeira Liga', 12, 10103),
    ];
  }
}

String? _image(Map m, String kind) {
  final name = '${m['id']}$kind';
  return File('$art/$name').existsSync() ? 'https://th.test/$name' : null;
}

class _Fixtures extends Addons {
  _Fixtures(this.data, this.state);
  final String state;
  /// What a page shows while a source is silent, or once it has failed.
  Future<void> _answer() => state.endsWith('-loading') ? Completer<void>().future
    : state.endsWith('-error') ? Future.error(AddonException(AddonError.unreachable)) : Future.value();
  final Map<String, dynamic> data;
  final source = Addon({'id': 'cinemeta', 'name': 'Cinemeta', 'resources': ['meta'], 'types': ['movie', 'series']},
    'https://th.test', bundled: true);
  Addon _named(String name) => Addon({'id': name, 'name': name, 'resources': ['stream']}, 'https://$name.test');
  late final sources = [for (final n in ['Torrentio', 'WatchHub', 'Comet', 'Public Domain Movies']) _named(n)];

  @override
  List<Catalog> get catalogs => state.endsWith('-empty') ? [] : [for (final type in ['movie', 'series'])
    (addon: source, type: type, id: 'top', name: 'Popular', searchable: true, genres: ['Action', 'Adventure', 'Animation', 'Biography', 'Comedy', 'Crime', 'Documentary',
      'Drama', 'Family', 'Fantasy', 'History', 'Horror', 'Mystery', 'Romance', 'Sci-Fi', 'Sport', 'Thriller', 'War', 'Western',
      if (type == 'series') ...['Reality-TV', 'Talk-Show', 'Game-Show']])];
  @override
  Future<List<MetaPreview>> catalog(Catalog c, {String? search, String? genre, int skip = 0}) async {
    await _answer();
    return [for (final m in data[c.type] as List) (id: m['id'], type: m['type'], name: m['name'], poster: _image(m, ''), scope: null,
      releaseInfo: m['releaseInfo'])];
  }
  @override
  Future<Meta> meta(String type, String id) async {
    await _answer();
    final m = (data['meta'] as Map)[id] as Map?;
    if (m == null) throw AddonException(AddonError.unreachable);
    List<String> names(Object? raw) => [if (raw is List) ...raw.whereType<String>()];
    return (id: id, type: m['type'] as String, name: m['name'] as String, poster: _image(m, ''), background: _image(m, '-bg'),
      logo: _image(m, '-logo'), description: m['description'] as String?, scope: null, releaseInfo: m['releaseInfo'] as String?,
      runtime: m['runtime'] as String?, imdbRating: m['imdbRating'] as String?,
      credits: (directors: names(m['director']), cast: names(m['cast'])), genres: names(m['genres']),
      trailers: const [(source: 'P6AaSMfXHbA', youtube: true)],
      videos: [for (final v in m['videos'] as List) (id: v['id'] as String, title: '${v['title'] ?? v['name']}',
        season: v['season'] as int?, episode: v['episode'] as int?, released: DateTime.tryParse('${v['released']}'),
        thumbnail: null, imdb: null)]);
  }
  @override
  List<Addon> streamSources(String type, String videoId) => sources;
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async {
    if (state.endsWith('-failed') && a.name == 'Comet') throw AddonException(AddonError.timeout);
    if (a.name != 'Torrentio' || state.endsWith('-nosource')) return [];
    return [for (final (q, size) in [('2160p', '18.2 GB'), ('1080p', '4.1 GB'), ('720p', '1.4 GB')])
      (name: 'Torrentio\n$q', title: 'Release.$q.WEB-DL.x265\n👤 284 💾 $size ⚙️ 1337x', infoHash: 'ed0afbc1$q', fileIdx: null,
        url: null, externalUrl: null, trackers: const [], filename: null, headers: const {}, subtitles: const [],
        videoSize: null, videoHash: null, bingeGroup: null)];
  }
}

void main() {
  if (!const bool.fromEnvironment('EXPORT_TITLE_HOME')) return;
  testWidgets('export Home and Title on phone, Windows and TV', (tester) async {
    final client = CachedImage.client, highlight = FocusManager.instance.highlightStrategy;
    final (originalAddons, originalDownloads) = (addons, downloads);
    addTearDown(() {
      CachedImage.client = client; FocusManager.instance.highlightStrategy = highlight;
      addons = originalAddons; downloads = originalDownloads; device.tv = false; debugDefaultTargetPlatformOverride = null;
      tester.view.reset(); tester.platformDispatcher.clearAllTestValues();
    });
    for (final channel in ['flick/live', 'flick/torrent', 'flick/pip', 'flick/audio']) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(channel),
        (call) async => call.method == 'events' ? [] : null);
    }
    late Map<String, dynamic> data;
    await tester.runAsync(() async {
      data = jsonDecode(await File('$art/fixtures.json').readAsString()) as Map<String, dynamic>;
      CachedImage.client = MockClient((r) async {
        final file = File('$art/${r.url.pathSegments.last}');
        return file.existsSync() ? http.Response.bytes(await file.readAsBytes(), 200) : http.Response('', 404);
      });
      final font = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) { font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf')); }
      await font.load();
      await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
      await (FontLoader('MaterialIcons')..addFont(File(
        '${Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter'}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)))).load();
    });
    final movies = data['movie'] as List, shows = data['series'] as List;
    MetaPreview preview(Map m) => (id: m['id'], type: m['type'], name: m['name'], poster: _image(m, ''), scope: null,
      releaseInfo: m['releaseInfo']);
    final film = preview(movies.firstWhere((m) => m['name'] == 'Dune: Part Two', orElse: () => movies.first));
    final show = preview(shows.first);
    final boundary = GlobalKey();
    for (final device_ in [
      (name: 'phone', size: const Size(360, 640), tv: false),
      (name: 'windows', size: const Size(1280, 800), tv: true),
      (name: 'tv', size: const Size(960, 540), tv: true),
    ]) {
      if (_device.isNotEmpty && device_.name != _device) continue;
      for (final scale in [1.0, 1.3]) {
        // The first pass only warms the image cache.
        for (final state in ['home', 'home', 'home-new', 'home-rows', 'film', 'film', 'film-sources', 'film-resume', 'show', 'show', 'search', 'live', 'live-more',
          'home-loading', 'home-error', 'home-empty', 'film-loading', 'film-error', 'film-nosource', 'film-failed',
          'motion-carousel', 'motion-open', 'motion-synopsis']) {
          final motion = state.startsWith('motion'), extra = motion || RegExp(r'-(loading|error|empty|nosource|failed)$').hasMatch(state);
          if (_states.isEmpty ? extra : !_states.split(',').contains(state)) continue;
          debugDefaultTargetPlatformOverride = device_.name == 'windows' ? TargetPlatform.windows : TargetPlatform.android;
          device.tv = device_.tv;
          FocusManager.instance.highlightStrategy = device_.name == 'tv'
            ? FocusHighlightStrategy.alwaysTraditional : FocusHighlightStrategy.alwaysTouch;
          tester.view.physicalSize = device_.size * 2; tester.view.devicePixelRatio = 2;
          tester.view.padding = tester.view.viewPadding = device_.tv ? FakeViewPadding.zero : const FakeViewPadding(top: 48);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: !motion);
          await tester.runAsync(() async {
            SharedPreferences.setMockInitialValues({});
            await settings.load(); await history.load(); await saved.load();
            for (final q in ['Christopher Nolan', 'Severance', 'Alien', 'The Lord of the Rings: The Return of the King', 'Dune']) { await settings.rememberSearch(q); }
            if (state != 'home-new' && !extra) {
              await saved.toggleMyList(film); await saved.toggleMyList(show);
              await saved.toggleLike(film.id, type: 'movie');
            }
            if (state.startsWith('home') && state != 'home-new' && !extra || state == 'film-resume') {
              await history.save(WatchProgress(type: 'movie', videoId: film.id, title: film.name, poster: film.poster,
                artwork: 'https://th.test/${film.id}-bg', position: const Duration(minutes: 62, seconds: 5), duration: const Duration(minutes: 166)));
              await history.save(WatchProgress(type: 'series', videoId: '${show.id}:1:3', title: show.name, subtitle: 'S1 E3 · Backseat Driver',
                poster: show.poster, artwork: 'https://th.test/${show.id}-bg', position: const Duration(minutes: 12), duration: const Duration(minutes: 50)));
            }
          });
          addons = _Fixtures(data, state); downloads = Downloads();
          final home = state.startsWith('home') || state == 'motion-carousel' || state == 'motion-open' || state == 'search' && device_.name == 'windows';
          await tester.pumpWidget(RepaintBoundary(key: boundary, child: home ? FlickApp(key: UniqueKey()) : MaterialApp(
            key: UniqueKey(), debugShowCheckedModeBanner: false, theme: flickTheme(tv: device_.tv),
            shortcuts: device_.tv ? tvShortcuts : null, home: state == 'search' ? const Scaffold(body: BrowseScreen(initialSearch: true))
              : state.startsWith('live') ? Scaffold(body: LiveTab(client: _Games())) : TitleScreen(state == 'show' ? show : film))));
          Future<void> settle([int times = 5]) async {
            for (var n = 0; n < times; n++) {
              await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
              await tester.pump(const Duration(milliseconds: 400));
            }
          }
          await settle(home ? 9 : 5);
          final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
          if (state == 'search' && home) { await tester.tap(find.byTooltip('Browse / Search')); await settle(2); }
          if (state == 'live-more') { await tester.drag(list.last, Offset(0, -device_.size.height)); await settle(2); }
          if (state == 'home-rows') { await tester.drag(list.first, Offset(0, -device_.size.height * 1.3)); await settle(3); }
          if (state == 'film-sources') { await tester.drag(list.first, Offset(0, -device_.size.height * .7)); await settle(2); }
          Future<void> save(String name) => tester.runAsync(() async {
            final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: device_.tv ? 1 : 2);
            try {
              final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
              final file = File('build/browse-refresh-visual/${device_.name}-$scale-$name.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List());
            } finally { image.dispose(); }
          });
          if (motion) {
            await tester.tap(switch (state) {
              'motion-carousel' when device_.tv => find.byTooltip('Next'),
              'motion-carousel' => find.byWidgetPredicate((w) => w is SizedBox && w.width == 36 && w.height == FlickTokens.minTouchTarget).at(1),
              'motion-open' => find.byTooltip('More Info'),
              _ => find.byWidgetPredicate((w) => w is Text && (w.data?.length ?? 0) > 90),
            });
            await tester.pump();
            for (var ms = 0; ms <= 400; ms += 40) {
              await save('$state-${'$ms'.padLeft(3, '0')}ms');
              await tester.pump(const Duration(milliseconds: 40));
            }
          } else { await save(state); }
          final error = tester.takeException();
          expect(error, isNull, reason: '${device_.name} $scale $state');
          await tester.pumpWidget(const SizedBox()); await tester.pump(const Duration(seconds: 1));
        }
      }
    }
    debugDefaultTargetPlatformOverride = null;
  }, timeout: const Timeout(Duration(minutes: 5)));
}
