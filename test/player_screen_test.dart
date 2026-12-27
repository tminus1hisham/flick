// PlayerScreen's own wiring, driven through a fake engine: libmpv can't load in a widget test.
import 'dart:async';
import 'dart:io';
import 'package:flick/desktop_fullscreen.dart';

import 'package:flick/kit/pressable.dart';
import 'package:flick/addons.dart';
import 'package:flick/companion.dart';
import 'package:flick/companion_playback.dart';
import 'package:flick/downloads.dart';
import 'package:flick/history.dart';
import 'package:flick/offline_subtitles.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/desktop_pip.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/stall.dart';
import 'package:flick/stream_start.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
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

class _SubtitleCalls extends Addons {
  final calls = <({String? hash, int? size, String? filename})>[];
  @override
  Future<List<Subtitle>> subtitles(String type, String videoId, {String? hash, int? size, String? filename}) async {
    calls.add((hash: hash, size: size, filename: filename));
    return const [];
  }
}

class _CaptionFile extends OfflineSubtitle {
  const _CaptionFile() : super(path: 'C:/Videos/caption.srt', label: 'English', lang: 'en');
  @override
  Future<String> read() async => '1\n00:00:00,000 --> 00:01:00,000\nHello\n';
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
  final volumes = <double>[];
  final subtitleChanges = <String>[];
  final audioChanges = <String>[];
  bool videoPrepared = false;
  int externalAdds = 0;
  bool failSubtitle = false;
  bool failOpen = false;

  /// Property names setProperty throws for, as an mpv build lacking the option or filter would.
  final failingProperties = <String>{};
  Completer<void>? openHold;
  Map<String, String>? lastHeaders;
  bool? pauseInBackground;
  BoxFit? lastFit;
  MaterialVideoControlsThemeData? controlsTheme;
  Future<void> Function()? enterFullscreen, exitFullscreen;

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
    lastHeaders = media.httpHeaders;
    await openHold?.future;
    if (failOpen) throw StateError('reload failed');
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
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
    state = state.copyWith(volume: volume);
  }
  @override
  Future<void> setAudioTrack(AudioTrack track) async {
    audioChanges.add(track.id);
    state = state.copyWith(track: state.track.copyWith(audio: track));
  }
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    subtitleChanges.add(track.id);
    if (failSubtitle) throw StateError('subtitle failed');
    if (track.data) {
      final id = '${100 + ++externalAdds}';
      properties['sid'] = id;
      properties['track-list'] = '[{"id":$id,"type":"sub","external":true}]';
    }
    state = state.copyWith(track: state.track.copyWith(subtitle: track));
  }
  @override
  Future<void> prepareVideo() async { videoPrepared = true; }
  @override
  Future<String> getProperty(String name) async =>
      name == 'idle-active' || name == 'eof-reached' ? (idle ? 'yes' : 'no') : properties[name] ?? '';
  @override
  Future<void> setProperty(String name, String value) async {
    if (failingProperties.contains(name)) throw StateError('no such option: $name');
    properties[name] = value;
  }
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
  }) {
    pauseInBackground = pauseUponEnteringBackgroundMode;
    lastFit = fit;
    enterFullscreen = onEnterFullscreen;
    exitFullscreen = onExitFullscreen;
    return Builder(builder: (context) {
      controlsTheme = MaterialVideoControlsTheme.maybeOf(context)?.normal;
      return const SizedBox.expand();
    });
  }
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
    debugDefaultTargetPlatformOverride = null;
  });

  final failed = find.text("Couldn't play this video");

  group('subtitle file hash', () {
    late Addons real;
    late _SubtitleCalls recorder;
    late Directory dir;
    setUp(() {
      real = addons;
      addons = recorder = _SubtitleCalls();
      dir = Directory.systemTemp.createTempSync('playerhash');
    });
    tearDown(() {
      addons = real;
      dir.deleteSync(recursive: true);
    });

    Future<void> open(WidgetTester tester, String source, {String? downloadId}) async {
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: PlayerScreen(
        title: 'The Kid', source: source, playback: _film, downloadId: downloadId)));
      // File reads finish on the real clock, each step needing a pump to continue.
      for (var i = 0; i < 20 && recorder.calls.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    testWidgets('a download sends its hash, size and file name', (tester) async {
      final file = File('${dir.path}/The Kid.mkv')
        ..writeAsBytesSync(Uint8List.fromList([for (var i = 0; i < 200000; i++) (i * 31 + 7) & 0xFF]));
      await open(tester, file.path, downloadId: 'task');
      expect(recorder.calls, [(hash: '5f9fe02060a3cd40', size: 200000, filename: 'The Kid.mkv')]);
    });

    testWidgets('a remote stream is not hashed', (tester) async {
      await open(tester, 'https://example.test/episode.mkv');
      expect(recorder.calls, [(hash: null, size: null, filename: null)]);
    });
  });

  testWidgets('DramaWave starts portrait and fit-to-frame, returns to portrait after fullscreen and restores on exit', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
    addTearDown(tester.view.reset);
    await settings.saveVideoFit(BoxFit.cover);
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call); return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    const Playback drama = (scope: (provider: 'bundled:dev.local.flick.dramawave', titleId: 'dramawave:Show1'),
      title: 'Drama', subtitle: 'Episode 1', logo: null, poster: null, type: 'series',
      videoId: 'dramawave:Show1:Ep1', season: 1, episode: 1, meta: null);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const PlayerScreen(
      title: 'Drama', source: 'https://example.test/episode.m3u8', playback: drama)));
    await tester.pump(); await tester.pump();
    List<Object?> orientation() => calls.lastWhere((c) => c.method == 'SystemChrome.setPreferredOrientations').arguments as List<Object?>;
    expect(orientation(), ['DeviceOrientation.portraitUp']);
    expect(engine.lastFit, BoxFit.contain);
    expect(engine.controlsTheme!.buttonBarHeight, 128);
    expect(engine.controlsTheme!.topButtonBarMargin.top, 24);
    expect(engine.controlsTheme!.bottomButtonBarMargin.bottom, 16);
    expect(engine.controlsTheme!.seekBarMargin.bottom, 144);
    await engine.enterFullscreen!();
    expect(orientation(), ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight']);
    await engine.exitFullscreen!();
    expect(orientation(), ['DeviceOrientation.portraitUp']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(orientation(), isEmpty);
    expect(settings.videoFit, BoxFit.cover); // Opening a drama must not overwrite the viewer's movie setting.
    debugDefaultTargetPlatformOverride = null;
  });

  for (final seconds in [60, 200]) {
    testWidgets('DramaWave ${seconds}s episode hands off only after completion', (tester) async {
      device.tv = true;
      const Playback drama = (scope: (provider: 'bundled:dev.local.flick.dramawave', titleId: 'dramawave:Show1'),
        title: 'Drama', subtitle: 'Episode 1', logo: null, poster: null, type: 'series',
        videoId: 'dramawave:Show1:Ep1', season: 1, episode: 1, meta: null);
      final navigator = GlobalKey<NavigatorState>();
      Object? returned;
      final result = Object();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: flickTheme(tv: true), home: const SizedBox()));
      unawaited(navigator.currentState!.push<Object>(MaterialPageRoute(builder: (_) => PlayerScreen(
        title: 'Drama', source: 'https://example.test/episode.m3u8', playback: drama,
        next: Future.value((episode: (label: 'E2', title: 'Next drama', thumbnail: null), resolve: () async => result)),
      ))).then((value) => returned = value));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
      engine.duration(Duration(seconds: seconds));
      engine.playing(true);
      engine.position(const Duration(milliseconds: 40));
      engine.position(const Duration(seconds: 2));
      engine.position(Duration(seconds: seconds - 15));
      await tester.pump(); await tester.pump(const Duration(seconds: 12));
      expect(returned, isNull);
      expect(find.byType(PlayerScreen), findsOneWidget);
      engine.position(Duration(seconds: seconds));
      engine.playing(false);
      engine.completed(true);
      await tester.pump(); await tester.pump(const Duration(seconds: 1)); await tester.pump();
      expect(returned, same(result));
      expect(find.byType(PlayerScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
      PlayerScreen.handingOff = false;
    });
  }

  for (final initiallyFullscreen in [false, true]) {
    testWidgets('desktop player restores initial fullscreen=$initiallyFullscreen on exit', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      device.tv = true;
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const channel = MethodChannel('com.alexmercerind/media_kit_video');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method); return null;
      });
      addTearDown(() {
        desktopFullscreen.value = false;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });
      desktopFullscreen.value = initiallyFullscreen;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: flickTheme(tv: true),
        home: const Scaffold(body: Text('Previous screen'))));
      unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const PlayerScreen(
        title: 'Film', source: 'https://example.test/film.mp4'))));
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      await toggleDesktopFullscreen();
      navigator.currentState!.pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1)); await tester.pump();
      expect(find.byType(PlayerScreen), findsNothing);
      expect(desktopFullscreen.value, initiallyFullscreen);
      expect(calls, initiallyFullscreen
        ? ['Utils.ExitNativeFullscreen', 'Utils.EnterNativeFullscreen']
        : ['Utils.EnterNativeFullscreen', 'Utils.ExitNativeFullscreen']);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });
  }

  group('desktop picture-in-picture', () {
    const pipChannel = MethodChannel('flick/pip');
    const videoChannel = MethodChannel('com.alexmercerind/media_kit_video');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<String> calls;
    Object? entered;

    Future<void> native(WidgetTester tester, bool active) async {
      await messenger.handlePlatformMessage(pipChannel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('changed', active)), (_) {});
      await tester.pump();
    }

    Future<GlobalKey<NavigatorState>> open(WidgetTester tester, {bool fullscreen = false, bool active = false,
        bool? restored}) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      device.tv = true;
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      calls = [];
      entered = null;
      messenger.setMockMethodCallHandler(pipChannel, (call) async {
        calls.add('pip.${call.method}');
        if (call.method == 'enter') entered = call.arguments;
        return switch (call.method) { 'supported' || 'enter' => true, 'active' => active, 'exit' => restored, _ => null };
      });
      messenger.setMockMethodCallHandler(videoChannel, (call) async { calls.add(call.method); return null; });
      addTearDown(() {
        desktopFullscreen.value = false;
        messenger.setMockMethodCallHandler(pipChannel, null);
        messenger.setMockMethodCallHandler(videoChannel, null);
      });
      // An earlier test's last fullscreen request completes in that test's zone, which no longer runs.
      await toggleDesktopFullscreen(); await toggleDesktopFullscreen();
      desktopFullscreen.value = fullscreen;
      calls.clear();
      engine.state = engine.state.copyWith(width: 1920, height: 800);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: flickTheme(tv: true),
        home: const Scaffold(body: Text('Previous screen'))));
      unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const PlayerScreen(
        title: 'Film', source: 'https://example.test/film.mp4'))));
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      return navigator;
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    }

    testWidgets('the toolbar button leaves fullscreen for the mini window, and Back to full window returns to fullscreen', (tester) async {
      final navigator = await open(tester, fullscreen: true);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.tap(find.byTooltip('Picture-in-picture'));
      await tester.pump();
      expect(calls, containsAllInOrder(['Utils.ExitNativeFullscreen', 'pip.enter']));
      expect(entered, {'aspect': 2.4});
      await native(tester, true);
      expect(find.byType(DesktopPipControls), findsOneWidget);
      expect(find.byType(TvPlayerControls), findsNothing);
      calls.clear();
      await tester.tap(find.byTooltip('Back to full window'));
      await tester.pump();
      expect(calls, ['pip.exit', 'Utils.EnterNativeFullscreen']);
      await native(tester, false);
      expect(find.byType(TvPlayerControls), findsOneWidget);
      expect(desktopFullscreen.value, isTrue);
      navigator.currentState!.pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      await finish(tester);
    });

    testWidgets('a mini window that does not come back stays out of fullscreen and says so', (tester) async {
      final navigator = await open(tester, fullscreen: true, restored: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      await native(tester, true);
      calls.clear();
      await tester.tap(find.byTooltip('Back to full window'));
      await tester.pump();
      await native(tester, false);
      expect(calls, ['pip.exit']);
      expect(desktopFullscreen.value, isFalse);
      expect(find.textContaining('full window didn’t come back'), findsOneWidget);
      navigator.currentState!.pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      await finish(tester);
    });

    testWidgets('Close in the mini window restores the full window and closes the player', (tester) async {
      await open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(calls.last, 'pip.enter');
      expect(calls, isNot(contains('Utils.ExitNativeFullscreen')));
      await native(tester, true);
      calls.clear();
      await tester.tap(find.byTooltip('Close player'));
      await tester.pump(); await tester.pump(const Duration(seconds: 1)); await tester.pump();
      expect(find.byType(PlayerScreen), findsNothing);
      expect(find.text('Previous screen'), findsOneWidget);
      expect(calls.first, 'pip.exit');
      expect(calls, isNot(contains('Utils.EnterNativeFullscreen')));
      await finish(tester);
    });

    testWidgets('a player that leaves while small gives the full window back', (tester) async {
      final navigator = await open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      await native(tester, true);
      calls.clear();
      navigator.currentState!.pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1)); await tester.pump();
      expect(calls, contains('pip.exit'));
      await finish(tester);
    });

    testWidgets('the mini window seeks the video', (tester) async {
      final navigator = await open(tester, active: true);
      engine.state = engine.state.copyWith(position: const Duration(minutes: 5), duration: const Duration(minutes: 40));
      engine._duration.add(const Duration(minutes: 40));
      engine._position.add(const Duration(minutes: 5));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.text('+20 s'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(engine.seeks, [const Duration(minutes: 5, seconds: 20)]);
      navigator.currentState!.pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      await finish(tester);
    });

    testWidgets('the next episode opens inside an existing mini window', (tester) async {
      final navigator = await open(tester, active: true);
      expect(find.byType(DesktopPipControls), findsOneWidget);
      expect(find.byType(TvPlayerControls), findsNothing);
      navigator.currentState!.pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      await finish(tester);
    });
  });

  testWidgets('a player resumed after a GPU reset enters fullscreen and leaves the window as it found it', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('com.alexmercerind/media_kit_video');
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method); return null;
    });
    addTearDown(() {
      desktopFullscreen.value = false;
      PlayerScreen.fullscreenOnOpen = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
    // An earlier test's last fullscreen request completes in that test's zone, which no longer runs.
    await toggleDesktopFullscreen(); await toggleDesktopFullscreen(); calls.clear();
    PlayerScreen.fullscreenOnOpen = true;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: flickTheme(tv: true),
      home: const Scaffold(body: Text('Previous screen'))));
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const PlayerScreen(
      title: 'Film', source: 'https://example.test/film.mp4'))));
    await tester.pump(); await tester.pump(const Duration(seconds: 1));
    expect(desktopFullscreen.value, isTrue);
    expect(PlayerScreen.fullscreenOnOpen, isFalse);
    navigator.currentState!.pop();
    await tester.pump(); await tester.pump(const Duration(seconds: 1)); await tester.pump();
    expect(desktopFullscreen.value, isFalse);
    expect(calls, ['Utils.EnterNativeFullscreen', 'Utils.ExitNativeFullscreen']);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Episodes keeps playing on lookup failure and hands the chosen episode back through the player route', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    try {
      const first = (id: 'tt1:1:1', title: 'First', season: 1, episode: 1, released: null, thumbnail: null, imdb: null);
      const second = (id: 'tt1:1:2', title: 'Second', season: 1, episode: 2, released: null, thumbnail: null, imdb: null);
      const Meta meta = (id: 'tt1', type: 'series', name: 'Show', poster: null, background: null, logo: null, description: null,
        scope: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null, genres: [], trailers: [], videos: [first, second]);
      var fail = true;
      Object? result;
      final chosen = Object();
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Builder(builder: (context) => TextButton(
        onPressed: () async { result = await Navigator.push<Object?>(context, MaterialPageRoute(builder: (_) => PlayerScreen(
          title: 'Show', source: 'https://example.test/episode1', playback: episodePlayback(meta, first),
          resolveEpisode: (video) async {
            expect(video.id, second.id);
            if (fail) throw StateError('not available');
            return chosen;
          }))); }, child: const Text('Open player')))));
      await tester.tap(find.text('Open player')); await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
      engine.duration(const Duration(hours: 1));
      engine.playing(true);
      engine.position(const Duration(milliseconds: 40));
      engine.position(const Duration(seconds: 2));
      engine.position(const Duration(seconds: 10));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab); await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Episodes')); await tester.pumpAndSettle();
      // The Next block and the season list both name it.
      await tester.tap(find.text('Second').first); await tester.pumpAndSettle();
      expect(find.textContaining('Could not open'), findsOneWidget);
      expect(engine.state.playing, isTrue);
      fail = false;
      // The error line pushed Next under the panel's edge at this window size.
      await tester.ensureVisible(find.text('Second').first); await tester.pumpAndSettle();
      await tester.tap(find.text('Second').first); await tester.pumpAndSettle();
      expect(result, same(chosen));
      expect(engine.state.playing, isFalse);
      await tester.pumpWidget(const SizedBox());
    } finally { debugDefaultTargetPlatformOverride = null; }
  });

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

  Future<void> refreshKey(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets('desktop Refresh menu and Ctrl+R reload the same source and position', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    final starter = _Starter();
    await open(tester, starter: starter);
    await playTo(tester, const Duration(minutes: 10));
    await tester.pump(const Duration(seconds: 6));
    await tester.tapAt(const Offset(350, 200), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.text('Ctrl+R'), findsOneWidget);
    await tester.tap(find.text('Refresh'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.opened.length, 2);
    expect(engine.opened.last, (url: engine.opened.first.url, start: const Duration(minutes: 10), play: true));
    expect(starter.starts, 1);
    await playTo(tester, const Duration(minutes: 11));
    engine.playing(false);
    await engine.setRate(1.25);
    await engine.setVolume(35);
    await refreshKey(tester);
    expect(engine.opened.last, (url: engine.opened.first.url, start: const Duration(minutes: 11), play: false));
    expect(engine.state.rate, 1.25);
    expect(engine.state.volume, 35);
    expect(starter.starts, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyR);
    await tester.pump(); await tester.pump();
    final opens = engine.opened.length;
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    expect(engine.opened.length, opens);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Refresh ignores duplicate requests and reports reload failure', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    await open(tester);
    await playTo(tester, const Duration(minutes: 10));
    engine.openHold = Completer<void>();
    await refreshKey(tester);
    await refreshKey(tester);
    expect(engine.opened.length, 2);
    engine.failOpen = true;
    engine.idle = true; // as mpv is after a failed load
    engine.openHold!.complete();
    for (var i = 0; i < 5; i++) { await tester.pump(const Duration(milliseconds: 50)); }
    // A reload that can't connect is retried silently first, from the same position.
    for (final wait in [2, 4, 6]) {
      expect(failed, findsNothing);
      await tester.pump(Duration(seconds: wait));
      for (var i = 0; i < 5; i++) { await tester.pump(const Duration(milliseconds: 50)); }
    }
    expect(failed, findsOneWidget);
    expect(engine.opened.length, 5);
    expect(engine.opened.last.start, const Duration(minutes: 10));
    expect(history.position(_film.type, _film.videoId), const Duration(minutes: 10));
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Refresh menu dismisses without reloading', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester);
    await playTo(tester, const Duration(minutes: 10));
    for (final escape in [true, false]) {
      await tester.tapAt(const Offset(790, 590), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('Refresh'), findsOneWidget);
      if (escape) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.tapAt(const Offset(20, 20));
      }
      await tester.pumpAndSettle();
      expect(find.text('Refresh'), findsNothing);
      expect(engine.opened.length, 1);
    }
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Refresh preserves local paths, headers and paused embedded tracks', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    engine.state = engine.state.copyWith(
      tracks: const Tracks(audio: [AudioTrack('2', 'French', 'fr')], subtitle: [SubtitleTrack('3', 'English', 'en')]),
      track: const Track(audio: AudioTrack('2', 'French', 'fr'), subtitle: SubtitleTrack('3', 'English', 'en')),
    );
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: const PlayerScreen(
      title: 'Local', source: 'C:/Videos/episode.mkv', headers: {'Referer': 'https://example.test'}, playback: _film)));
    await tester.pump(); await tester.pump();
    await playTo(tester, const Duration(seconds: 50));
    engine.playing(false);
    await refreshKey(tester);
    await tester.pump();
    expect(engine.opened.last.url, engine.opened.first.url);
    expect(engine.lastHeaders, {'Referer': 'https://example.test'});
    expect(engine.opened.last.play, isFalse);
    expect(engine.audioChanges.last, '2');
    expect(engine.subtitleChanges.last, '3');
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Refresh restores added subtitle files with a new native id', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: const PlayerScreen(
      title: 'Local', source: 'C:/Videos/episode.mkv', playback: _film,
      offlineSubtitle: _CaptionFile())));
    await tester.pump(); await tester.pump();
    await playTo(tester, const Duration(seconds: 20));
    await tester.pump();
    expect(engine.externalAdds, 1);
    engine.playing(false);
    await refreshKey(tester);
    await tester.pump(); await tester.pump();
    expect(engine.externalAdds, 2);
    expect(engine.properties['sid'], '102');
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Refresh shortcut respects panels and unrelated dialogs, menu accepts Enter', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    var controls = tester.widget<TvPlayerControls>(find.byType(TvPlayerControls));
    controls.onTracks(); await tester.pump();
    await refreshKey(tester);
    expect(engine.opened.length, 1);
    controls = tester.widget<TvPlayerControls>(find.byType(TvPlayerControls));
    controls.onCloseTracks(); await tester.pump();
    final context = tester.element(find.byType(PlayerScreen));
    unawaited(showDialog<void>(context: context, builder: (_) => const Dialog(child: TextField(autofocus: true))));
    await tester.pumpAndSettle();
    await refreshKey(tester);
    expect(engine.opened.length, 1);
    Navigator.of(context).pop(); await tester.pumpAndSettle();
    await tester.tapAt(const Offset(350, 200), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(); await tester.pump(const Duration(milliseconds: 300));
    expect(engine.opened.length, 2);
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Refresh holds Auto Next until the reload finishes', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    final resolved = Completer<Object?>();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: PlayerScreen(
      title: 'Episode', source: 'https://example.test/episode.mp4', playback: _film,
      next: Future.value((episode: (label: 'S1 E2', title: 'Next', thumbnail: null), resolve: () => resolved.future)))));
    await tester.pump(); await tester.pump();
    await playTo(tester, const Duration(minutes: 59, seconds: 35));
    engine.openHold = Completer<void>();
    final controls = tester.widget<TvPlayerControls>(find.byType(TvPlayerControls));
    await tester.tapAt(const Offset(350, 200), buttons: kSecondaryMouseButton);
    await tester.pump(); await tester.pump(const Duration(seconds: 12));
    expect(engine.state.playing, isTrue);
    expect(find.text('Refresh'), findsOneWidget);
    await tester.tap(find.text('Refresh'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 300));
    controls.onNext!();
    await tester.pump(const Duration(seconds: 12));
    expect(engine.opened.length, 2);
    expect(find.byType(PlayerScreen), findsOneWidget);
    engine.openHold!.complete();
    await tester.pump(); await tester.pump();
    await playTo(tester, const Duration(minutes: 59, seconds: 35));
    expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).onRefresh, isNotNull);
    // A committed handoff cannot be refreshed, even using the old callback.
    controls.onNext!(); await tester.pump();
    await refreshKey(tester);
    expect(engine.opened.length, 2);
    await close(tester);
    resolved.complete(null);
    await tester.pump();
    debugDefaultTargetPlatformOverride = null;
  });

  for (final mode in [
    (name: 'desktop', platform: TargetPlatform.windows, tv: true, pause: false),
    (name: 'phone PiP', platform: TargetPlatform.android, tv: false, pause: false),
    (name: 'Android TV', platform: TargetPlatform.android, tv: true, pause: true),
  ]) {
    for (final live in [true, false]) {
      testWidgets('${mode.name} ${live ? 'live' : 'movie'} video background policy', (tester) async {
        debugDefaultTargetPlatformOverride = mode.platform;
        device.tv = mode.tv;
        await open(tester, live: live);
        expect(engine.pauseInBackground, mode.pause);
        await playTo(tester, const Duration(seconds: 20));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(engine.state.playing, isTrue);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await close(tester);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }

  testWidgets('phone commands use player seek/volume paths and reject stale sessions', (tester) async {
    device.tv = true;
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    final session = companionPlayback.session;
    Future<Map<String, dynamic>> command(String action, [Map<String, dynamic> args = const {}]) =>
      companionPlayback.handle({'session': session, 'action': action, 'args': args});
    await command('pause');
    expect(engine.state.playing, isFalse);
    await command('resume');
    expect(engine.state.playing, isTrue);
    await command('seek', {'position': 999999999});
    expect(engine.seeks.last, const Duration(hours: 1));
    await command('volume', {'volume': 35});
    expect(engine.volumes.last, 35);
    await expectLater(command('volume', {'volume': 101}), throwsA(isA<CompanionException>()));
    await expectLater(command('next'), throwsA(isA<CompanionException>()));
    await companionPlayback.handle({'session': session, 'action': 'subtitle', 'args': {'id': 'off'}});
    expect(engine.subtitleChanges.last, 'no');
    expect(companionPlayback.snapshot.toString(), isNot(contains('https://example.test/film.mp4')));
    await close(tester);
    await expectLater(command('pause'), throwsA(isA<CompanionException>()));
  });

  testWidgets('phone audio command picks a track by its published id', (tester) async {
    device.tv = true;
    engine.state = engine.state.copyWith(
      tracks: Tracks(audio: [AudioTrack.auto(), const AudioTrack('1', 'English', 'en'), const AudioTrack('2', 'Japanese', 'ja')]),
      track: const Track(audio: AudioTrack('1', 'English', 'en')),
    );
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    final session = companionPlayback.session;
    final audio = companionPlayback.snapshot['audio'] as List;
    expect([for (final a in audio) a['label']], ['English', 'Japanese']);
    expect([for (final a in audio) a['selected']], [true, false]);
    await companionPlayback.handle({'session': session, 'action': 'audio', 'args': {'id': audio.last['id']}});
    expect(engine.audioChanges.last, '2');
    await expectLater(companionPlayback.handle({'session': session, 'action': 'audio', 'args': {'id': 'stale'}}),
      throwsA(isA<CompanionException>()));
    await close(tester);
  });

  testWidgets('handoff state waits for advancing playback and keeps the start request', (tester) async {
    device.tv = true;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: const PlayerScreen(
      title: 'The Kid', source: 'https://example.test/film.mp4', playback: _film, companionRequest: 'handoff-1')));
    await tester.pump(); await tester.pump();
    expect(companionPlayback.snapshot['advancing'], isFalse);
    expect(companionPlayback.snapshot['startRequest'], 'handoff-1');
    await playTo(tester, const Duration(seconds: 20));
    expect(companionPlayback.snapshot['advancing'], isFalse, reason: 'A resume/seek jump is not sustained playback.');
    engine.position(const Duration(seconds: 21));
    engine.position(const Duration(seconds: 22));
    expect(companionPlayback.snapshot['advancing'], isTrue);
    engine.buffering(true);
    expect(companionPlayback.snapshot['advancing'], isFalse);
    await close(tester);
  });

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

  testWidgets('desktop C restores captions through selection and keeps the previous track on failure', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine.state = engine.state.copyWith(
      tracks: const Tracks(subtitle: [SubtitleTrack('1', 'English', 'en')]),
      track: const Track(subtitle: SubtitleTrack('1', 'English', 'en')),
    );
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    // Mimic a current, manually selected embedded track after automatic selection settles.
    engine.state = engine.state.copyWith(track: const Track(subtitle: SubtitleTrack('1', 'English', 'en')));
    final controls = tester.widget<TvPlayerControls>(find.byType(TvPlayerControls));
    controls.onToggleCaptions!();
    await tester.pumpAndSettle();
    expect(engine.subtitleChanges.last, 'no');
    controls.onToggleCaptions!();
    await tester.pumpAndSettle();
    expect(engine.subtitleChanges.last, '1');
    engine.failSubtitle = true;
    controls.onToggleCaptions!();
    await tester.pumpAndSettle();
    expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).subtitlesOn, isTrue);
    engine.failSubtitle = false;
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop keyboard volume clamps and C without a selected track opens choices', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    engine.state = engine.state.copyWith(volume: 98);
    var controls = tester.widget<TvPlayerControls>(find.byType(TvPlayerControls));
    controls.onVolumeStep!(5);
    await tester.pump();
    expect(engine.volumes.last, 100);
    engine.state = engine.state.copyWith(volume: 2);
    controls.onVolumeStep!(-5);
    await tester.pump();
    expect(engine.volumes.last, 0);
    controls.onToggleCaptions!();
    await tester.pumpAndSettle();
    controls = tester.widget<TvPlayerControls>(find.byType(TvPlayerControls));
    expect(controls.panel, isTrue);
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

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

  testWidgets('desktop panels close with the mouse and the controls then hide', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await playTo(tester, const Duration(seconds: 20));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 250));
    await mouse.moveTo(const Offset(401, 250));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.byTooltip('Player tools')));
    await mouse.down(tester.getCenter(find.byTooltip('Player tools')));
    await mouse.up();
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.byTooltip('Close Player tools')));
    await mouse.down(tester.getCenter(find.byTooltip('Close Player tools')));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close Player tools'), findsNothing);
    await mouse.moveTo(tester.getCenter(find.byTooltip('Subtitles')));
    await mouse.down(tester.getCenter(find.byTooltip('Subtitles')));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).panel, isTrue);
    await mouse.moveTo(const Offset(200, 250));
    await mouse.down(const Offset(200, 250));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).panel, isFalse);
    expect(engine.state.playing, isTrue);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsNothing);
    await mouse.removePointer();
    await close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('tools detail Back returns to index and chapter selection seeks without a second surface', (tester) async {
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester); await playTo(tester, const Duration(seconds: 20));
    await engine.observers['chapter-list']!('[{"time":0,"title":"Opening"},{"time":60,"title":"Film"}]');
    await tester.pump(); await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Player tools')); await tester.pumpAndSettle();
    await tester.tap(find.text('Picture')); await tester.pumpAndSettle();
    expect(find.text('Sleep timer'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
    expect(find.text('Sleep timer'), findsOneWidget); expect(engine.state.playing, isTrue);
    await tester.tap(find.text('Chapters')); await tester.pumpAndSettle();
    expect(find.text('Film'), findsOneWidget);
    await tester.tap(find.text('Film')); await tester.pumpAndSettle();
    expect(engine.seeks.last, const Duration(seconds: 60));
    expect(find.text('Player tools'), findsNothing);
    expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).modal, isFalse);
    await close(tester);
  });

  group('Dialogue boost', () {
    const filter = 'lavfi=[dynaudnorm=f=250:g=31:p=0.5:m=10]';

    Future<void> tools(WidgetTester tester) async {
      device.tv = true;
      tester.view.physicalSize = const Size(960, 540); tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(tester);
      await playTo(tester, const Duration(minutes: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Player tools')); await tester.pumpAndSettle();
    }

    /// The word beside the row's name, not another row's.
    Finder state(String word) => find.descendant(
      of: find.ancestor(of: find.text('Dialogue boost'), matching: find.byType(Row)).first, matching: find.text(word));

    testWidgets('on in settings: opening a video sets the loudness filter', (tester) async {
      await settings.saveDialogueBoost(true);
      await open(tester);
      expect(engine.properties['af'], filter);
      await close(tester);
    });

    testWidgets('off in settings: opening a video leaves the audio chain alone', (tester) async {
      await open(tester);
      expect(engine.properties.containsKey('af'), isFalse);
      await close(tester);
    });

    testWidgets('the Player tools row switches it on and off while playing, and remembers the choice', (tester) async {
      await tools(tester);
      expect(find.text('Dialogue boost'), findsOneWidget);
      await tester.tap(find.text('Dialogue boost')); await tester.pumpAndSettle();
      expect(engine.properties['af'], filter);
      expect(settings.dialogueBoost, isTrue);
      expect(state('On'), findsOneWidget);
      expect(engine.state.playing, isTrue);
      await tester.tap(find.text('Dialogue boost')); await tester.pumpAndSettle();
      expect(engine.properties['af'], '');
      expect(settings.dialogueBoost, isFalse);
      expect(state('Off'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
      await close(tester);
    });

    testWidgets('a build without the filter keeps playing, reads Off and says so in the row', (tester) async {
      engine.failingProperties.add('af');
      await tools(tester);
      await tester.tap(find.text('Dialogue boost')); await tester.pumpAndSettle();
      expect(find.text('Dialogue boost is not available on this device.'), findsOneWidget);
      expect(state('Off'), findsOneWidget);
      expect(settings.dialogueBoost, isFalse, reason: 'a failed switch-on is not saved');
      expect(engine.state.playing, isTrue);
      expect(find.text("Couldn't play this video"), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
      await close(tester);
    });

    testWidgets('a saved On that this build refuses reads Off for the session without stopping the video', (tester) async {
      await settings.saveDialogueBoost(true);
      engine.failingProperties.add('af');
      await tools(tester);
      expect(engine.state.playing, isTrue);
      expect(state('Off'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
      await close(tester);
    });
  });

  group('choosing a quality in Player tools', () {
    Future<_Starter> pick(WidgetTester tester, {bool works = true}) async {
      device.tv = true;
      tester.view.physicalSize = const Size(960, 540); tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final starter = _Starter()..chosenWorks = works;
      await open(tester, starter: starter);
      await playTo(tester, const Duration(minutes: 10));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Player tools')); await tester.pumpAndSettle();
      expect(find.text('1080p'), findsOneWidget, reason: 'the row reads what is playing');
      await tester.tap(find.text('Quality')); await tester.pumpAndSettle();
      await tester.tap(find.text('720p')); await tester.pump();
      for (var i = 0; i < 5; i++) { await tester.pump(const Duration(milliseconds: 50)); }
      return starter;
    }

    testWidgets('loads the chosen quality at the same position, the old one playing until then', (tester) async {
      final starter = await pick(tester);
      expect(starter.chosen, ['720p']);
      expect(find.text('Player tools'), findsNothing);
      expect(engine.opened.last, (url: 'https://example.test/2.mp4', start: const Duration(minutes: 10), play: true));
      engine.position(const Duration(minutes: 10, seconds: 1));
      await tester.pump();
      expect(find.text('Switched to 720p'), findsOneWidget);
      await close(tester);
    });

    testWidgets('nothing at that quality: says so and keeps playing', (tester) async {
      await pick(tester, works: false);
      expect(engine.opened, hasLength(1));
      expect(find.text('No 720p stream is working right now'), findsOneWidget);
      expect(engine.state.playing, isTrue);
      await close(tester);
    });

    testWidgets('absent without a starter: a download or a direct link has one file', (tester) async {
      device.tv = true;
      tester.view.physicalSize = const Size(960, 540); tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(tester);
      await playTo(tester, const Duration(seconds: 20));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Player tools')); await tester.pumpAndSettle();
      expect(find.text('Quality'), findsNothing);
      await close(tester);
    });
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

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('track tabs stay aligned and adjustments return to subtitles ($platform, $scale)', (tester) async {
        device.tv = true;
        debugDefaultTargetPlatformOverride = platform;
        tester.view.physicalSize = const Size(960, 540);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        engine.state = engine.state.copyWith(tracks: const Tracks(
          audio: [AudioTrack('a', 'Original surround mix', 'en')],
          subtitle: [SubtitleTrack('s', 'English', 'en')],
        ));
        await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale)), child: child!),
          home: const PlayerScreen(title: 'The Kid', source: 'https://example.test/film.mp4')));
        await tester.pump(); await tester.pump();
        await playTo(tester, const Duration(seconds: 20));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab); await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Subtitles')); await tester.pumpAndSettle();
        final subtitles = tester.getRect(find.text('Subtitles'));
        final audio = tester.getRect(find.text('Audio'));
        expect(subtitles.top, audio.top);
        expect(subtitles.right, lessThan(audio.left));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Audio')); await tester.pumpAndSettle();
        expect(find.text('Original surround mix'), findsOneWidget);
        expect(find.text('Adjustments'), findsNothing);
        await tester.tap(find.text('Subtitles')); await tester.pumpAndSettle();
        await tester.tap(find.text('Adjustments')); await tester.pumpAndSettle();
        expect(find.text('Subtitle adjustments'), findsOneWidget);
        expect(find.text('Timing & appearance'), findsOneWidget);
        expect(find.text('Audio'), findsNothing);
        await tester.tap(find.bySemanticsLabel('Back to subtitles')); await tester.pumpAndSettle();
        expect(find.text('Subtitles & audio'), findsOneWidget);
        await tester.tap(find.text('Adjustments')); await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
        expect(find.text('Subtitles & audio'), findsOneWidget);
        expect(tester.widget<TvPlayerControls>(find.byType(TvPlayerControls)).panel, isTrue);
        await tester.tap(find.byTooltip('Close subtitles')); await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'Subtitles');
        await close(tester);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }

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
        expect(find.byWidgetPredicate((w) => w is Material && w.color == FlickTokens.surface1.withValues(alpha: 0.94)), findsWidgets);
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
    await tester.tap(find.text('Playback options')); await tester.pumpAndSettle();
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

  testWidgets('a title that never connects retries silently three times, then offers Retry', (tester) async {
    final starter = _Starter()..failFirst = 99;
    await open(tester, starter: starter);
    expect(starter.starts, 1);
    for (final (wait, starts) in [(2, 2), (4, 3), (6, 4)]) {
      expect(failed, findsNothing, reason: 'still retrying silently before start $starts');
      await tester.pump(Duration(seconds: wait));
      await tester.pump();
      expect(starter.starts, starts);
    }
    expect(failed, findsOneWidget);
    expect(engine.opened, isEmpty);
    await close(tester);
  });

  testWidgets('a silent retry that connects plays without ever showing the failure', (tester) async {
    final starter = _Starter()..failFirst = 2;
    await open(tester, starter: starter);
    for (final wait in [2, 4]) {
      expect(failed, findsNothing);
      await tester.pump(Duration(seconds: wait));
      await tester.pump();
    }
    expect(failed, findsNothing);
    expect(engine.opened.single.url, 'https://example.test/3.mp4');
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
    await tester.tap(find.widgetWithText(FlickButton, 'Retry'));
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
  final chosen = <String>[];
  bool chosenWorks = true;
  int failFirst = 0;

  @override
  Future<List<String>> qualities({Duration? duration}) async => ['1080p', '720p'];

  @override
  Future<StartedStream?> start({int? maxQuality, String? quality, Duration? duration}) async {
    final n = ++starts;
    if (quality != null) chosen.add(quality);
    await gate?.future;
    if (n <= failFirst) return null;
    if (quality != null ? !chosenWorks : n == 2) return null;
    const AddonStream stream = (name: null, title: null, infoHash: null, fileIdx: null, url: 'x', externalUrl: null,
        trackers: [], filename: null, headers: {}, subtitles: [], videoSize: null, videoHash: null, bingeGroup: null);
    return (url: 'https://example.test/$n.mp4', headers: const <String, String>{}, torrent: null, filename: null,
        size: null, hash: null, subtitles: const <Subtitle>[], stream: stream, addon: null, fileIndex: null, quality: quality ?? '1080p');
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
