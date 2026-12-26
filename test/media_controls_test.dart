// System media controls: PlayerScreen mirrors its state to `flick/media` and obeys the commands that come back.
import 'dart:async';

import 'package:flick/downloads.dart';
import 'package:flick/media_controls.dart';
import 'package:flick/player_engine.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/player.dart';
import 'package:flick/state.dart';
import 'package:flick/upnext.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

class QuietDownloads extends Downloads {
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
  final volumes = <double>[];
  final subtitleChanges = <String>[];
  final audioChanges = <String>[];
  bool videoPrepared = false;
  int externalAdds = 0;
  bool failSubtitle = false;
  bool failOpen = false;
  Completer<void>? openHold;
  Map<String, String>? lastHeaders;
  bool? pauseInBackground;
  BoxFit? lastFit;
  MaterialVideoControlsThemeData? controlsTheme;
  Future<void> Function()? enterFullscreen, exitFullscreen;

  /// What mpv would answer for `idle-active` and `eof-reached`.
  var idle = false;
  void Function()? onOpen;
  void Function(String name)? onSet;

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
  Future<void> setProperty(String name, String value) async { properties[name] = value; onSet?.call(name); }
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
  final calls = <MethodCall>[];
  const channel = MethodChannel('flick/media');

  Map<String, Object?> lastUpdate() => Map<String, Object?>.from(calls.lastWhere((c) => c.method == 'update').arguments as Map);

  Future<void> command(WidgetTester tester, String action, [int? positionMs]) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flick/media',
      const StandardMethodCodec().encodeMethodCall(MethodCall('command', {'action': action, 'positionMs': ?positionMs})),
      (_) {},
    );
    await tester.pump();
  }

  Future<void> open(WidgetTester tester, {Playback? playback = _film, Future<NextUp?>? next}) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => PlayerScreen(
        title: 'The Kid', source: 'https://example.test/kid.mp4', playback: playback, next: next))),
      child: const Text('Open player')))));
    await tester.tap(find.text('Open player'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.duration(const Duration(hours: 1));
    engine.position(const Duration(minutes: 5));
    await tester.pump();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    await history.load();
    downloads = QuietDownloads();
    engine = FakeEngine();
    newPlayerEngine = () => engine;
    calls.clear();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flick/torrent'), (c) async => c.method == 'online' ? true : null);
    messenger.setMockMethodCallHandler(channel, (c) async { calls.add(c); return null; });
  });

  tearDown(() {
    newPlayerEngine = MediaKitEngine.new;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('update follows play and pause, with the title and duration', (tester) async {
    await open(tester);
    engine.playing(true);
    await tester.pump();
    var u = lastUpdate();
    expect(u['playing'], isTrue);
    expect(u['title'], 'The Kid');
    expect(u['durationMs'], const Duration(hours: 1).inMilliseconds);
    expect(u['canNext'], isFalse);
    engine.playing(false);
    await tester.pump();
    u = lastUpdate();
    expect(u['playing'], isFalse);
    expect(u['rate'], 1.0);
    await engine.setRate(2);
    engine.playing(true);
    await tester.pump();
    expect(lastUpdate()['rate'], 2.0);
  });

  testWidgets('toggle pauses and seekForward seeks ten seconds on', (tester) async {
    await open(tester);
    engine.playing(true);
    await tester.pump();
    await command(tester, 'toggle');
    expect(engine.state.playing, isFalse);
    await command(tester, 'seekForward');
    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.seeks, [const Duration(minutes: 5, seconds: 10)]);
    expect(lastUpdate()['positionMs'], const Duration(minutes: 5, seconds: 10).inMilliseconds);
    await command(tester, 'seekTo', 60000);
    expect(engine.seeks.last, const Duration(minutes: 1));
  });

  testWidgets('next goes through the Next episode path and canNext follows it', (tester) async {
    var resolved = false;
    final next = Future<NextUp?>.value((
      episode: (label: 'S1 E2', title: 'Second', thumbnail: null),
      resolve: () async { resolved = true; return null; },
    ));
    await open(tester, next: next);
    await tester.pump();
    expect(lastUpdate()['canNext'], isTrue);
    await command(tester, 'next');
    await tester.pump(const Duration(milliseconds: 100));
    expect(resolved, isTrue);
  });

  testWidgets('disposing clears the session', (tester) async {
    await open(tester);
    expect(calls.where((c) => c.method == 'clear'), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(calls.where((c) => c.method == 'clear'), hasLength(1));
  });

  test('an older owner detaching does not clear a newer one', () async {
    final older = Object(), newer = Object();
    mediaControls.attach(older, (_, _) async {});
    mediaControls.attach(newer, (_, _) async {});
    mediaControls.detach(older);
    mediaControls.update(older, title: 'old', playing: true, positionMs: 0, durationMs: 0, canNext: false);
    mediaControls.update(newer, title: 'new', playing: true, positionMs: 0, durationMs: 0, canNext: false);
    await Future<void>.delayed(Duration.zero);
    expect(calls.map((c) => c.method), ['update']);
    expect((calls.single.arguments as Map)['title'], 'new');
    mediaControls.detach(newer);
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.method, 'clear');
  });
}
