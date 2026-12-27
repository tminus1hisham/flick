import 'dart:async';
import 'dart:io';

import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/history.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/playback.dart';
import 'package:flick/queue.dart';
import 'package:flick/screens/completion.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/screens/replay.dart';
import 'package:flick/state.dart';
import 'package:flick/suggestions.dart';
import 'package:flick/theme.dart';
import 'package:flick/upnext.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_screen_test.dart' show FakeEngine;
import 'restart_test.dart' show episode, show, cursor;

class QuietDownloads extends Downloads {
  @override
  Future<void> beginPlayback(Object owner, {int? torrentId}) async {}
  @override
  Future<void> endPlayback(Object owner) async {}
}

class SelectionAddons extends Addons {
  int reads = 0;
  bool fail = false;
  Completer<Meta>? held;
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async {
    reads++;
    if (fail) throw StateError('offline');
    return held == null ? film : held!.future;
  }
}

const Meta film = (id: 'tt999', type: 'movie', name: 'Film', scope: null, poster: null, background: null,
  logo: null, description: null, releaseInfo: '2020', runtime: null, imdbRating: null, credits: null, genres: [], trailers: [], videos: []);

void main() {
  late FakeEngine engine;
  late Downloads previousDownloads;
  late Addons previousAddons;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    history = ViewingHistory(); await history.load();
    await movieQueue.load();
    previousDownloads = downloads; downloads = QuietDownloads();
    previousAddons = addons;
    engine = FakeEngine(); newPlayerEngine = () => engine;
    device.tv = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flick/torrent'), (call) async => call.method == 'online' ? true : null);
  });
  tearDown(() {
    downloads = previousDownloads;
    addons = previousAddons;
    newPlayerEngine = MediaKitEngine.new;
    device.tv = false;
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> open(WidgetTester tester, {Playback? playback, Future<NextUp?>? next, bool restart = false}) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: PlayerScreen(title: 'Film',
      source: 'https://example.test/film.mp4', playback: playback ?? titlePlayback(film), next: next, restart: restart)));
    await tester.pump(); await tester.pump();
    engine.duration(const Duration(hours: 1));
    engine.playing(true);
    engine.position(const Duration(seconds: 1));
    engine.position(const Duration(seconds: 2));
    await tester.pump();
  }
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('95 percent does not open completion; confirmed end opens once and Rewatch starts at zero', (tester) async {
    await open(tester);
    engine.position(const Duration(minutes: 58));
    await tester.pump();
    expect(find.byType(CompletionPanel), findsNothing);
    engine.position(const Duration(hours: 1)); engine.completed(true);
    await tester.pumpAndSettle();
    expect(find.byType(CompletionPanel), findsOneWidget);
    engine.completed(true); await tester.pump();
    expect(find.byType(CompletionPanel), findsOneWidget);
    await tester.tap(find.text('Rewatch')); await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
    expect(engine.opened.last.start, Duration.zero);
    expect(find.byType(CompletionPanel), findsNothing);
    await close(tester);
  });

  testWidgets('early terminal stop offers recovery instead of suggestions', (tester) async {
    await open(tester);
    engine.position(const Duration(minutes: 10)); engine.completed(true);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(CompletionPanel), findsNothing);
    await close(tester);
  });

  testWidgets('episode Up Next owns completion even with autoplay off', (tester) async {
    await settings.saveAutoplayNext(false);
    final meta = show([episode(1), episode(2)]);
    await open(tester, playback: episodePlayback(meta, meta.videos.first), next: Future.value((
      episode: (label: 'S1 E2', title: 'Episode 2', thumbnail: null), resolve: () async => null)));
    engine.position(const Duration(hours: 1)); engine.completed(true);
    await tester.pumpAndSettle();
    expect(find.byType(CompletionPanel), findsNothing);
    await close(tester);
  });

  testWidgets('restart commits only once playback advances and preserves watched marks', (tester) async {
    final meta = show([episode(1), episode(2)]);
    await history.setWatched('series', 'tt1:1:1', true);
    await history.startRestart('tt1', cursor('tt1:1:2'), meta.videos.map((v) => v.id));
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: PlayerScreen(title: 'Show',
      source: 'https://example.test/episode', playback: episodePlayback(meta, meta.videos.first), start: Duration.zero, restart: true)));
    await tester.pump(); await tester.pump();
    expect(history.restartCursor('series', 'tt1')?.videoId, 'tt1:1:2');
    engine.duration(const Duration(hours: 1)); engine.playing(true);
    engine.position(const Duration(seconds: 1)); engine.position(const Duration(seconds: 2));
    engine.position(const Duration(seconds: 3)); engine.position(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(history.restartCursor('series', 'tt1')?.videoId, 'tt1:1:1');
    expect(history.isWatched('series', 'tt1:1:1'), isTrue);
    await close(tester);
  });

  testWidgets('Restart has two choices, cancellation does not change history and specials remain selectable', (tester) async {
    final meta = show([episode(1), (id: 'tt1:0:1', title: 'Special', season: 0, episode: 1,
      released: null, thumbnail: null, imdb: null)]);
    Video? choice;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Builder(builder: (context) => TextButton(
      onPressed: () async { choice = await chooseRestartVideo(context, meta); }, child: const Text('Restart')))));
    await tester.tap(find.text('Restart')); await tester.pumpAndSettle();
    expect(find.text('Start from the beginning'), findsOneWidget);
    expect(find.text('Choose season / episode'), findsOneWidget);
    await tester.tap(find.text('Choose season / episode')); await tester.pumpAndSettle();
    await tester.tap(find.text('Season 1')); await tester.pumpAndSettle();
    await tester.tap(find.text('Specials')); await tester.pumpAndSettle();
    expect(find.text('Special'), findsWidgets);
    await tester.tap(find.byTooltip('Close episodes')); await tester.pumpAndSettle();
    expect(choice, isNull);
    expect(history.restartCursor('series', 'tt1'), isNull);
    await close(tester);
  });

  testWidgets('a manually queued movie keeps priority over suggestions', (tester) async {
    await open(tester);
    await movieQueue.add(QueuedMovie(id: 'tt2', title: 'Queued film', provider: 'https://unavailable.test'));
    engine.position(const Duration(hours: 1)); engine.completed(true);
    await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CompletionPanel), findsNothing);
    expect(movieQueue.items.single.title, 'Queued film');
    await close(tester);
  });

  testWidgets('Restart with no listed episodes stays dismissible and cannot open an empty picker', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Builder(builder: (context) => TextButton(
      onPressed: () => chooseRestartVideo(context, show([])), child: const Text('Restart')))));
    await tester.tap(find.text('Restart')); await tester.pumpAndSettle();
    expect(find.text('No episodes are listed yet.'), findsOneWidget);
    await tester.tap(find.text('Choose season / episode')); await tester.pumpAndSettle();
    expect(find.text('No episodes are listed yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('last released episode says caught up when a future episode exists', (tester) async {
    final meta = show([episode(1), episode(2, released: DateTime.now().add(const Duration(days: 30)))]);
    await open(tester, playback: episodePlayback(meta, meta.videos.first));
    engine.position(const Duration(hours: 1)); engine.completed(true);
    await tester.pumpAndSettle();
    expect(find.text('You’re caught up'), findsOneWidget);
    expect(find.text('Restart'), findsOneWidget);
    await close(tester);
  });

  testWidgets('selecting a suggestion returns the playback handoff; lookup failure remains retryable', (tester) async {
    final fake = SelectionAddons()..fail = true;
    addons = fake;
    Object? result;
    const MetaPreview next = (id: 'tt999', type: 'movie', name: 'Next film', poster: null, releaseInfo: '2020', scope: null);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Builder(builder: (context) => TextButton(
      onPressed: () async { result = await Navigator.push<Object>(context, MaterialPageRoute(builder: (_) => Scaffold(
        body: CompletionPanel(playback: titlePlayback(film), meta: film, suggestions: Future<TitleSuggestions>.value((story: next, others: <MetaPreview>[])))))); },
      child: const Text('Open')))));
    await tester.tap(find.text('Open')); await tester.pumpAndSettle();
    expect(fake.reads, 0);
    await tester.tap(find.text('Next film')); await tester.pumpAndSettle();
    expect(find.text('Could not open this title. Try again.'), findsOneWidget);
    expect(result, isNull);
    fake.fail = false;
    await tester.tap(find.text('Next film')); await tester.pumpAndSettle();
    expect(result, isA<TitleNext>());
    expect((result as TitleNext).playback.videoId, 'tt999');
    expect(engine.opened, isEmpty, reason: 'The caller starts the new player after closing the old stream.');
    await close(tester);
  });

  testWidgets('late title metadata cannot start a handoff after the completion panel is dismissed', (tester) async {
    final fake = SelectionAddons()..held = Completer<Meta>();
    addons = fake;
    const MetaPreview next = (id: 'tt999', type: 'movie', name: 'Next film', poster: null, releaseInfo: null, scope: null);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(body: CompletionPanel(
      playback: titlePlayback(film), meta: film, suggestions: Future<TitleSuggestions>.value((story: next, others: <MetaPreview>[]))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next film')); await tester.pump();
    await close(tester);
    fake.held!.complete(film); await tester.pump();
    expect(tester.takeException(), isNull);
    expect(engine.opened, isEmpty);
  });

  testWidgets('download replay uses the local file and its episode picker returns a normal playback handoff', (tester) async {
    final directory = await tester.runAsync(() => Directory.systemTemp.createTemp('flick-local-replay-'));
    final path = '${directory!.path}/episode.mp4';
    await tester.runAsync(() => File(path).writeAsString('fixture'));
    final meta = show([episode(1), episode(2)]);
    downloads.items.add(Download(hash: 'local', magnet: 'magnet:fixture', file: 0,
      playback: episodePlayback(meta, meta.videos.first), path: path, state: DownloadState.done));
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Builder(builder: (context) => TextButton(
      onPressed: () => play(context, null, episodePlayback(meta, meta.videos.first),
        preferDownload: true, start: Duration.zero, local: true), child: const Text('Local replay')))));
    await tester.tap(find.text('Local replay'));
    for (var attempt = 0; attempt < 20 && find.byType(PlayerScreen).evaluate().isEmpty; attempt++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    final player = tester.widget<PlayerScreen>(find.byType(PlayerScreen));
    expect(player.source, path);
    expect(player.starter, isNull);
    expect(player.start, Duration.zero);
    final result = await player.resolveEpisode!(meta.videos.last);
    expect(result, isA<TitleNext>());
    expect((result as TitleNext).playback.videoId, 'tt1:1:2');
    Navigator.pop(tester.element(find.byType(PlayerScreen)));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
    await close(tester);
    await tester.runAsync(() => directory.delete(recursive: true));
  });

  testWidgets('cinematic route fills the player, exposes mixed posters and Escape dismisses it', (tester) async {
    tester.view.physicalSize = const Size(960, 540); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pending = Completer<TitleSuggestions>();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), shortcuts: tvShortcuts,
      home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => showCompletion(context,
        (_) => CompletionPanel(playback: titlePlayback(film), meta: film, suggestions: pending.future)),
        child: const Text('Open completion'))))));
    await tester.tap(find.text('Open completion')); await tester.pumpAndSettle();
    final backFrame = find.ancestor(of: find.text('Back'), matching: find.byType(FocusFrame)).first;
    final backFocus = tester.widget<FocusableActionDetector>(find.descendant(of: backFrame,
      matching: find.byType(FocusableActionDetector))).focusNode!;
    expect(backFocus.hasFocus, isTrue);
    pending.complete((story: null, others: [
      for (var n = 0; n < 13; n++) (id: 'tt$n', type: n.isEven ? 'movie' : 'series', name: 'Suggestion $n',
        poster: null, releaseInfo: '2020', scope: null),
    ]));
    await tester.pumpAndSettle();
    expect(backFocus.hasFocus, isTrue, reason: 'Arriving recommendations must not steal Back focus.');
    expect(tester.getSize(find.byType(CompletionPanel)), const Size(960, 540));
    expect(find.text('Your next watch'), findsOneWidget);
    expect(find.text('Because you watched Film'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Movie · 2020'), findsWidgets);
    expect(find.text('Series · 2020'), findsWidgets);
    final last = find.text('Suggestion 12');
    final frame = find.ancestor(of: last, matching: find.byType(FocusFrame)).first;
    final detector = find.descendant(of: frame, matching: find.byType(FocusableActionDetector));
    tester.widget<FocusableActionDetector>(detector).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    expect(find.text('Back').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
    expect(find.byType(CompletionPanel), findsNothing);
    await close(tester);
  });

  testWidgets('recommendation failure leaves replay and navigation reachable', (tester) async {
    final pending = Completer<TitleSuggestions>();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: CompletionPanel(
      playback: titlePlayback(film), meta: film, suggestions: pending.future)));
    pending.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('No recommendations right now. You can watch again or head back.'), findsOneWidget);
    expect(find.text('Back').hitTestable(), findsOneWidget);
    expect(find.text('Rewatch').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  for (final size in [const Size(360, 640), const Size(960, 540)]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('completion fits $size at $scale text with reachable Back and delayed results after dismissal', (tester) async {
        tester.view.physicalSize = size; tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final pending = Completer<TitleSuggestions>();
        await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: Scaffold(body: CompletionPanel(playback: titlePlayback(film), meta: film, suggestions: pending.future))));
        await tester.pump();
        expect(find.text('Back').hitTestable(), findsOneWidget);
        expect(find.text('Rewatch').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await close(tester);
        pending.complete(noSuggestions); await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
