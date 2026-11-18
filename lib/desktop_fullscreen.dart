import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native window state shared by F11 and the player toolbar.
final desktopFullscreen = ValueNotifier(false);
bool _changing = false;
Future<void>? _pending;

/// Restoration must wait for an in-flight F11 request before comparing state.
Future<void> setDesktopFullscreen(bool fullscreen) async {
  try { await _pending; } catch (_) { /* A failed toggle does not prevent restoration. */ }
  if (desktopFullscreen.value != fullscreen) await toggleDesktopFullscreen();
}

Future<void> toggleDesktopFullscreen() {
  if (_changing) return Future.value();
  _changing = true;
  return _pending = _toggle();
}

Future<void> _toggle() async {
  try {
    final next = !desktopFullscreen.value;
    // media_kit's convenience helpers swallow platform failures.
    await const MethodChannel('com.alexmercerind/media_kit_video').invokeMethod<void>(
      next ? 'Utils.EnterNativeFullscreen' : 'Utils.ExitNativeFullscreen');
    desktopFullscreen.value = next;
  } finally {
    _changing = false;
  }
}
