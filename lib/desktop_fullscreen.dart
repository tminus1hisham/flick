import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native window state shared by F11 and the player toolbar.
final desktopFullscreen = ValueNotifier(false);
bool _changing = false;

Future<void> toggleDesktopFullscreen() async {
  if (_changing) return;
  _changing = true;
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
