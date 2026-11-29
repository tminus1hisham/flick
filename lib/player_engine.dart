import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// What `PlayerScreen` needs of a player. media_kit's in the app; a fake in tests, where libmpv can't load.
abstract interface class PlayerEngine {
  PlayerState get state;
  PlayerStream get stream;
  Future<void> open(Media media, {bool play = true});
  Future<void> pause();
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  Future<void> setAudioTrack(AudioTrack track);
  Future<void> setSubtitleTrack(SubtitleTrack track);

  /// Create the video output before buffering; Android surface attachment seeks and discards the old cache.
  Future<void> prepareVideo();

  /// mpv properties, by name.
  Future<String> getProperty(String name);
  Future<void> setProperty(String name, String value);
  Future<void> observeProperty(String name, Future<void> Function(String) listener);

  /// Null [controls] disables them; null fullscreen callbacks keep media_kit's defaults.
  Widget video({
    Key? key,
    required BoxFit fit,
    required SubtitleViewConfiguration subtitleViewConfiguration,
    bool pauseUponEnteringBackgroundMode = true,
    VideoControlsBuilder? controls = AdaptiveVideoControls,
    Future<void> Function()? onEnterFullscreen,
    Future<void> Function()? onExitFullscreen,
  });
  Future<void> dispose();
}

/// Tests swap in a fake, as with `addons` and `downloads`.
PlayerEngine Function() newPlayerEngine = MediaKitEngine.new;

var _retiring = 0;
Completer<void>? _settled;

/// Records the teardown of a player handing off to the next one, so [playersSettled] can wait for it.
void retirePlayer(Future<void> done) {
  _retiring++;
  done.catchError((Object _) {}).whenComplete(() {
    if (--_retiring > 0) return;
    _settled?.complete();
    _settled = null;
  });
}

/// Waits until the players that handed off have released their decoder and video texture (at most [limit]). Up Next
/// calls it between episodes: a new video output made while the old one was still being torn down froze the picture
/// after a few episodes on Windows, with the audio still playing.
Future<void> playersSettled({Duration limit = const Duration(seconds: 3)}) async {
  if (_retiring == 0) return;
  await (_settled ??= Completer<void>()).future.timeout(limit, onTimeout: () {});
}

class MediaKitEngine implements PlayerEngine {
  final _player = Player(configuration: const PlayerConfiguration(bufferSize: 400 * 1024 * 1024));
  late final _controller = VideoController(_player);
  NativePlayer get _mpv => _player.platform as NativePlayer;

  @override
  PlayerState get state => _player.state;
  @override
  PlayerStream get stream => _player.stream;
  @override
  Future<void> open(Media media, {bool play = true}) => _player.open(media, play: play);
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> playOrPause() => _player.playOrPause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setRate(double rate) => _player.setRate(rate);
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> setAudioTrack(AudioTrack track) => _player.setAudioTrack(track);
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) => _player.setSubtitleTrack(track);
  @override
  Future<void> prepareVideo() async {
    final ready = _controller.platform.future;
    WidgetsBinding.instance.scheduleFrame();
    await ready;
  }
  @override
  Future<String> getProperty(String name) => _mpv.getProperty(name);
  @override
  Future<void> setProperty(String name, String value) => _mpv.setProperty(name, value);
  @override
  Future<void> observeProperty(String name, Future<void> Function(String) listener) =>
      _mpv.observeProperty(name, listener);
  @override
  Widget video({
    Key? key,
    required BoxFit fit,
    required SubtitleViewConfiguration subtitleViewConfiguration,
    bool pauseUponEnteringBackgroundMode = true,
    VideoControlsBuilder? controls = AdaptiveVideoControls,
    Future<void> Function()? onEnterFullscreen,
    Future<void> Function()? onExitFullscreen,
  }) => Video(
        key: key,
        controller: _controller,
        fit: fit,
        subtitleViewConfiguration: subtitleViewConfiguration,
        pauseUponEnteringBackgroundMode: pauseUponEnteringBackgroundMode,
        controls: controls,
        onEnterFullscreen: onEnterFullscreen ?? defaultEnterNativeFullscreen,
        onExitFullscreen: onExitFullscreen ?? defaultExitNativeFullscreen,
      );
  @override
  Future<void> dispose() => _player.dispose();
}
