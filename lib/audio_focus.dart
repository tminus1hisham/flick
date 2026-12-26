import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Shown when Android refuses the sound, which in practice means a call is on.
const audioBusy = 'Another app or a call is using the sound. Press Play to try again.';

/// Android audio focus and headphone unplugging (channel `flick/audio`; native side in AudioFocus.kt): playing takes the
/// sound from other apps, a call pauses the video and hands it back, and unplugged headphones never leave it playing out
/// loud. One owner at a time, as with `mediaControls`: a late detach by the last episode's player is ignored.
/// Platforms without a native side (Windows mixes sound) always play.
final audioFocus = AudioFocus();

class AudioFocus {
  static const _channel = MethodChannel('flick/audio');
  Object? _owner;
  VoidCallback? _pause, _resume, _denied;
  bool _playing = false;

  /// Paused by a call or a short sound, so playback returns with the focus.
  bool _interrupted = false;

  void attach(Object owner, {required VoidCallback pause, required VoidCallback resume, required VoidCallback denied}) {
    _owner = owner;
    _pause = pause;
    _resume = resume;
    _denied = denied;
    _playing = _interrupted = false;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'event') _event(call.arguments);
    });
  }

  /// Report every change of [owner]'s playing state, whatever caused it.
  void playing(Object owner, bool value) {
    if (_owner != owner || _playing == value) return;
    _playing = value;
    if (value) {
      _interrupted = false;
      _request(owner);
    } else if (!_interrupted) {
      _send('abandon');
    }
  }

  void detach(Object owner) {
    if (_owner != owner) return;
    _owner = _pause = _resume = _denied = null;
    _playing = _interrupted = false;
    _send('abandon');
  }

  void _event(Object? name) {
    if (_owner == null) return;
    switch (name) {
      case 'lostTransient' when _playing:
        // Set first: the pause it causes must keep the focus request alive.
        _interrupted = true;
        _pause?.call();
      case 'lost' || 'noisy':
        _interrupted = false;
        if (_playing) {
          _pause?.call();
        } else {
          _send('abandon');
        }
      case 'gained' when _interrupted:
        _interrupted = false;
        // Picture-in-picture counts as inactive: still on screen.
        final app = WidgetsBinding.instance.lifecycleState;
        if (app == null || app == AppLifecycleState.resumed || app == AppLifecycleState.inactive) {
          _resume?.call();
        } else {
          _send('abandon');
        }
    }
  }

  Future<void> _request(Object owner) async {
    if (await _send('request') != false || _owner != owner || !_playing) return;
    _pause?.call();
    _denied?.call();
  }

  Future<bool?> _send(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method);
    } on MissingPluginException {
      return null; // No native side on this platform.
    } on PlatformException {
      return null; // Best-effort: a failed request never blocks playback.
    }
  }
}
