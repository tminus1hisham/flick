// PlayerScreen's own wiring, driven through a fake engine: libmpv can't load in a widget test.
import 'dart:async';

import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/history.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/stall.dart';
import 'package:flick/stream_start.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Downloads extends Downloads {
  @override
  Future<void> beginPlayback(Object owner, {int? torrentId}) async {}
  @override
  Future<void> endPlayback(Object owner) async {}
}

class FakeEngine implements PlayerEngine {
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _completed = StreamController<bool>.broadcast(sync: true);
  final _position = StreamController<Duration>.broadcast(sync: true);
  final _duration = StreamController<Duration>.broadcast(sync: true);
  final _buffering = StreamController<bool>.broadcast(sync: true);
  final _error = StreamController<String>.broadcast(sync: true);

  @override
  PlayerState state = const PlayerState();
  @override
  late final PlayerStream stream = PlayerStream(
    const Stream.empty(), _playing.stream, _completed.stream, _position.stream, _duration.stream,
    const Stream.empty(), const Stream.empty(), const Stream.empty(), _buffering.stream, const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), _error.stream,
  );

  final opened = <({String url, Duration? start, bool play})>[];
  final properties = <String, String>{};
  final observers = <String, Future<void> Function(String)>{};
  final seeks = <Duration>[];
  final rates = <double>[];

  /// What mpv would answer for `idle-active` and `eof-reached`.
  var idle = false;
  void Function()? onOpen;

  // As media_kit does: the state changes first, then the stream reports it.
  void playing(bool v) { state = state.copyWith(playing: v); _playing.add(v); }
  void buffering(bool v) { state = state.copyWith(buffering: v); _buffering.add(v); }
  void position(Duration v) { state = state.copyWith(position: v); _position.add(v); }
  void duration(Duration v) { state = state.copyWith(duration: v); _duration.add(v); }
  void completed(bool v) { state = state.copyWith(completed: v); _completed.add(v); }

  @override
  Future<void> open(Media media, {bool play = true}) async {
    onOpen?.call();
    opened.add((url: media.uri, start: media.start, play: play));
    state = state.copyWith(position: Duration.zero, playing: false, completed: false);
  }

  @override
  Future<void> pause() async => playing(false);
  @override
  Future<void> playOrPause() async => playing(!state.playing);
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> setRate(double rate) async {
    rates.add(rate);
    state = state.copyWith(rate: rate);
  }
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setAudioTrack(AudioTrack track) async {}
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {}
  @override
  Future<String> getProperty(String name) async =>
      name == 'idle-active' || name == 'eof-reached' ? (idle ? 'yes' : 'no') : properties[name] ?? '';
  @override
  Future<void> setProperty(String name, String value) async => properties[name] = value;
  @override
  Future<void> observeProperty(String name, Future<void> Function(String) listener) async {
    observers[name] = listener;
    if (properties[name] case final value?) await listener(value);
  }
  @override
  Widget video({
    Key? key,
    required BoxFit fit,
    required SubtitleViewConfiguration subtitleViewConfiguration,
    bool pauseUponEnteringBackgroundMode = true,
    VideoControlsBuilder? controls,
    Future<void> Function()? onEnterFullscreen,
    Future<void> Function()? onExitFullscreen,
  }) => const SizedBox.expand();
  @override
  Future<void> dispose() async {}
}

const Playback _film = (scope: null, title: 'The Kid', subtitle: null, logo: null, poster: null, type: 'movie',
    videoId: 'tt0012349', season: null, episode: null, meta: null);

void main() {
  late FakeEngine engine;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    await history.load();
    downloads = _Downloads();
    engine = FakeEngine();
    newPlayerEngine = () => engine;
    // Unanswered, a platform call completes outside the test's clock.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flick/torrent'), (c) async => c.method == 'online' ? true : null);
  });

  tearDown(() {
    newPlayerEngine = MediaKitEngine.new;
    device.tv = false;
  });

  final failed = find.text("Couldn't play this video");

  BufferPhase phase(WidgetTester tester) => tester.widget<BufferingPanel>(find.byType(BufferingPanel)).view.phase;

  /// Plays to [at] of an hour-long film.
  Future<void> playTo(WidgetTester tester, Duration at) async {
    engine.duration(const Duration(hours: 1));
    engine.playing(true);
    engine.position(const Duration(milliseconds: 40));
    engine.position(const Duration(seconds: 2));
    engine.position(at);
    await tester.pump();
  }

  Future<void> open(WidgetTester tester, {bool live = false, Duration? start, StreamStarter? starter, bool exactResume = false}) async {
    await tester.pumpWidget(MaterialApp(
      theme: flickTheme(tv: device.tv),
      home: PlayerScreen(title: 'The Kid', source: starter == null ? 'https://example.test/film.mp4' : '',
          starter: starter, playback: live ? null : _film, live: live, start: start, exactResume: exactResume),
    ));
    await tester.pump();
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  for (final exact in [false, true]) {
  testWidgets('resume preserves milliseconds and suppresses an intro arriving after open (exact: $exact)', (tester) async {
    await settings.saveAutoSkip(true);
    const at = Duration(milliseconds: 12345);
    await open(tester, start: at, exactResume: exact);
    expect(engine.opened.single.start, at);
    await engine.observers['chapter-list']!('[{"time":0,"title":"Intro"},{"time":60,"title":"Film"}]');
    engine.duration(const Duration(hours: 1));
    engine.playing(true);
    engine.position(at);
    engine.position(const Duration(milliseconds: 13345));
    await tester.pump();
    expect(engine.seeks, isEmpty);
    await close(tester);
  });
  }

  for (final resume in [false, true]) {
    testWidgets('an intro known before open respects resume and Start Over (resume: $resume)', (tester) async {
      await settings.saveAutoSkip(true);
      engine.properties['chapter-list'] = '[{"time":0,"title":"Intro"},{"time":60,"title":"Film"}]';
      final at = resume ? const Duration(milliseconds: 12345) : Duration.zero;
      await open(tester, start: at, exactResume: resume);
      expect(engine.opened.single.start, resume ? at : const Duration(seconds: 60));
      await close(tester);
    });
  }

  testWidgets('a short session saves its server and updates it even at the same timestamp', (tester) async {
    final starter = _Starter()..saved = const ResumeSource('addon', 'server-a', provider: 'p');
    await open(tester, starter: starter);
    await playTo(tester, const Duration(milliseconds: 12345));
    engine.playing(false);
    await tester.pump();
    expect(history.entries.single.position.inMilliseconds, 12345);
    expect(history.entries.single.source, starter.saved);
    starter.saved = const ResumeSource('addon', 'server-b', provider: 'p');
    engine.playing(false);
    await tester.pump();
    expect(history.entries.single.source, starter.saved);
    await close(tester);
  });

  testWidgets('a failed exact resume offers server selection without starting another server', (tester) async {
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final starter = _Starter(resume: const ResumeSource('addon', 'server', provider: 'p'));
    await open(tester, starter: starter, start: const Duration(milliseconds: 12345));
    await playTo(tester, const Duration(minutes: 10));
    engine.idle = true;
    engine.completed(true);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(starter.starts, 1);
    expect(find.text('Choose another server'), findsOneWidget);
    await close(tester);
  });

  testWidgets('closing the starter before the route finishes cannot erase the saved server', (tester) async {
    const source = ResumeSource('addon', 'server-a', provider: 'p');
    final starter = _Starter()..saved = source;
    await open(tester, starter: starter);
    await playTo(tester, const Duration(milliseconds: 12345));
    await starter.close();
    await close(tester);
    expect(history.entries.single.source, source);
    expect(history.entries.single.position.inMilliseconds, 12345);
  });

  testWidgets('speed popover holds player controls and changes the engine without pausing', (tester) async {
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.speed));
    await tester.pumpAndSettle();
    expect(engine.state.playing, isTrue);
    expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).modal, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(engine.rates, [1.25]);
    expect(engine.seeks, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).modal, isFalse);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Speed');
    expect(engine.state.playing, isTrue);
    await close(tester);
  });

  for (final languages in [false, true]) {
      testWidgets('subtitle X closes the whole TV panel (languages: $languages)', (tester) async {
        device.tv = true;
        tester.view.physicalSize = const Size(960, 540);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        engine.state = engine.state.copyWith(tracks: const Tracks(subtitle: [SubtitleTrack('1', 'English', 'en')]));
        await open(tester);
        await playTo(tester, const Duration(seconds: 20));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Subtitles'));
        await tester.pumpAndSettle();
        if (languages) {
          await tester.ensureVisible(find.text('Language'));
          await tester.tap(find.text('Language'));
          await tester.pumpAndSettle();
          expect(find.text('Languages'), findsOneWidget);
        }
        expect(find.byWidgetPredicate((w) => w is Material && w.color == FlickTokens.surface1.withValues(alpha: 0.85)), findsWidgets);
        final closeButton = find.byTooltip('Close subtitles');
        expect(tester.getSize(closeButton).height, greaterThanOrEqualTo(48));
        if (languages) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
        } else {
          await tester.tap(closeButton);
        }
        await tester.pumpAndSettle();
        expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).panel, isFalse);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Subtitles');
        await close(tester);
      });
  }

  testWidgets('player Back returns to the previous route while controls are showing', (tester) async {
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: flickTheme(tv: true),
      home: const Scaffold(body: Text('Previous screen'))));
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const PlayerScreen(
      title: 'The Kid', source: 'https://example.test/film.mp4', playback: _film))));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerScreen), findsNothing);
    expect(find.text('Previous screen'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the screen opens its source on the engine it is given', (tester) async {
    await open(tester, start: const Duration(minutes: 3));
    expect(engine.opened.single, (url: 'https://example.test/film.mp4', start: const Duration(minutes: 3), play: true));
    expect(find.byType(BufferingPanel), findsOneWidget);
    await close(tester);
  });

  testWidgets('connections are not reused between HLS segments: set before the file opens', (tester) async {
    engine.onOpen = () => expect(engine.properties['demuxer-lavf-o'], 'http_persistent=0');
    await open(tester);
    expect(engine.opened, hasLength(1));
    await close(tester);
  });

  testWidgets('TV player tools apply auto-skip changes now and turning skipping off clears its tracker', (tester) async {
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    await engine.observers['chapter-list']!('[{"time":0,"title":"Intro"},{"time":60,"title":"Film"}]');
    await tester.pump();
    expect(engine.seeks, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto-skip intros and recaps'));
    await tester.pumpAndSettle();
    expect(settings.autoSkip, isTrue);
    engine.position(const Duration(seconds: 21));
    await tester.pump();
    expect(engine.seeks.last, const Duration(seconds: 60));
    await tester.tap(find.text('Skip intro button'));
    await tester.pumpAndSettle();
    expect(settings.skipSegments, isFalse);
    final count = engine.seeks.length;
    engine.position(const Duration(seconds: 22));
    await tester.pump();
    expect(engine.seeks, hasLength(count));
    await close(tester);
  });

  testWidgets('the loading title holds through the first report, until playback has moved a second', (tester) async {
    await open(tester);
    expect(phase(tester), BufferPhase.starting);
    engine.playing(true);
    engine.position(const Duration(milliseconds: 40)); // mpv's first report, about half a second before it buffers
    await tester.pump();
    expect(phase(tester), BufferPhase.starting);
    engine.position(const Duration(milliseconds: 600));
    await tester.pump();
    expect(phase(tester), BufferPhase.starting);
    engine.position(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(phase(tester), BufferPhase.hidden);
    await close(tester);
  });

  testWidgets('a stream that ends at 10 of 60 minutes and stays stopped offers Retry', (tester) async {
    await open(tester);
    await playTo(tester, const Duration(minutes: 10));
    engine.idle = true;
    engine.completed(true);
    await tester.pump();
    expect(failed, findsNothing); // asked a second later: a seek can report end of file in passing
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(failed, findsOneWidget);
    await close(tester);
  });

  testWidgets('an end of file that has cleared a second later is not a failure', (tester) async {
    await open(tester);
    await playTo(tester, const Duration(minutes: 10));
    engine.completed(true);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(failed, findsNothing);
    await close(tester);
  });

  testWidgets('Retry reopens where playback was before the new lookup, whatever is reported during it', (tester) async {
    final starter = _Starter();
    await open(tester, starter: starter);
    expect(engine.opened.single.url, 'https://example.test/1.mp4');
    await playTo(tester, const Duration(minutes: 10));
    engine.idle = true;
    engine.completed(true);
    await tester.pump(const Duration(milliseconds: 1100));
    // The automatic switch finds nothing (the second start), so the failure shows.
    for (var i = 0; i < 5; i++) { await tester.pump(const Duration(milliseconds: 50)); }
    expect(failed, findsOneWidget);
    starter.gate = Completer();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await tester.pump();
    engine.position(const Duration(seconds: 2)); // a stale report while the fresh link resolves
    starter.gate!.complete();
    for (var i = 0; i < 5; i++) { await tester.pump(const Duration(milliseconds: 50)); }
    expect(engine.opened.last, (url: 'https://example.test/3.mp4', start: const Duration(minutes: 10), play: true));
    await close(tester);
  });

  testWidgets('the cached range of a live stream reaches the controls', (tester) async {
    device.tv = true;
    await open(tester, live: true);
    TvPlayerControls controls() => tester.widget(find.byType(TvPlayerControls));
    expect(controls().liveRange, isNull);
    engine.position(const Duration(seconds: 20));
    await engine.observers['demuxer-cache-state']!('{"seekable-ranges":[{"start":10.5,"end":30.25}]}');
    await tester.pump();
    expect(controls().liveRange, (start: const Duration(milliseconds: 10500), end: const Duration(milliseconds: 30250)));
    await close(tester);
  });
}

/// Hands out one direct link per start; the second (the automatic switch) finds nothing.
class _Starter extends StreamStarter {
  _Starter({ResumeSource? resume}) : super(_film, resume: resume);
  ResumeSource? saved;
  bool closed = false;
  @override
  ResumeSource? get checkpointSource => closed ? null : saved;
  int starts = 0;
  Completer<void>? gate;

  @override
  Future<StartedStream?> start({int? maxQuality, Duration? duration}) async {
    final n = ++starts;
    await gate?.future;
    if (n == 2) return null;
    const AddonStream stream = (name: null, title: null, infoHash: null, fileIdx: null, url: 'x', externalUrl: null,
        trackers: [], filename: null, headers: {}, subtitles: [], videoSize: null, videoHash: null, bingeGroup: null);
    return (url: 'https://example.test/$n.mp4', headers: const <String, String>{}, torrent: null, filename: null,
        size: null, hash: null, subtitles: const <Subtitle>[], stream: stream, addon: null, fileIndex: null, quality: '1080p');
  }

  @override
  void reset() {}
  @override
  Future<void> retirePrevious() async {}
  @override
  Future<void> keepPrevious() async {}
  @override
  Future<void> close() async { closed = true; }
}
