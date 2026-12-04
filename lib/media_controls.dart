import 'package:flutter/services.dart';

/// System media controls (channel `flick/media`): the OS media session / notification / "Now playing" tile mirrors the
/// active player and sends its buttons back as `command`. One owner at a time: the newest player; a late dispose of an
/// older one must not clear the next episode's session. Platforms without a native side answer MissingPluginException.
final mediaControls = MediaControls();

class MediaControls {
  static const _channel = MethodChannel('flick/media');
  Object? _owner;
  Future<void> Function(String action, int? positionMs)? _onCommand;

  void attach(Object owner, Future<void> Function(String action, int? positionMs) onCommand) {
    _owner = owner;
    _onCommand = onCommand;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'command' || call.arguments is! Map) return;
      final args = call.arguments as Map;
      final action = args['action'], position = args['positionMs'];
      if (action is String) await _onCommand?.call(action, position is int ? position : null);
    });
  }

  void update(Object owner, {
    required String title,
    String? subtitle,
    String? artwork,
    required bool playing,
    required int positionMs,
    required int durationMs,
    required bool canNext,
    double rate = 1,
  }) {
    if (_owner != owner) return;
    _send('update', {
      'title': title, 'subtitle': subtitle, 'artwork': artwork, 'playing': playing,
      'positionMs': positionMs, 'durationMs': durationMs, 'canNext': canNext, 'rate': rate,
    });
  }

  void detach(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _onCommand = null;
    _send('clear', null);
  }

  Future<void> _send(String method, Object? args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // No native side on this platform.
    } on PlatformException {
      // Best-effort: media controls never affect playback.
    }
  }
}
