import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PictureInPicture extends ChangeNotifier {
  PictureInPicture({required this.onStop, this.onCommand});

  static const _channel = MethodChannel('flick/pip');
  static PictureInPicture? _owner;

  /// Whether the desktop window is currently the mini player.
  static bool get desktopActive => _desktop;
  static bool _desktop = false;
  final VoidCallback onStop;

  /// A button in Android's picture-in-picture window: the same action names as
  /// the system media controls.
  final ValueChanged<String>? onCommand;
  bool supported = false, active = false;
  bool _disposed = false;

  Future<void> init() async {
    _owner = this;
    _channel.setMethodCallHandler((call) async {
      if (_disposed) return;
      if (call.method == 'changed') {
        active = _desktop = call.arguments == true;
        notifyListeners();
      } else if (call.method == 'stopped') {
        onStop();
      } else if (call.method == 'command' && call.arguments is String) {
        onCommand?.call(call.arguments as String);
      }
    });
    supported = await _invoke<bool>('supported') ?? false;
    // A desktop window stays small across an Auto Next hand-off.
    if (supported) active = _desktop = await _invoke<bool>('active') ?? false;
    if (!_disposed) notifyListeners();
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Picture-in-picture: $e');
      return null;
    }
  }

  Future<void> playing(bool value) async => _invoke<void>('playing', value);

  /// Android only: whether its seek buttons can do anything.
  Future<void> seekable(bool value) async => _invoke<void>('seekable', value);
  Future<bool> enter({double? aspect}) async =>
      await _invoke<bool>('enter', aspect == null ? null : {'aspect': aspect}) ??
      false;

  /// Desktop only: back to the full window. False only when the native side
  /// answers that the window did not come back to a usable size.
  Future<bool> exit() async => await _invoke<bool>('exit') ?? true;

  /// Desktop only: moves the mini window with the pointer that is down.
  Future<void> drag() async => _invoke<void>('drag');

  /// Desktop only: resizes from [edge], a Win32 hit-test code (HTLEFT...).
  Future<void> resize(int edge) async => _invoke<void>('resize', edge);

  /// Leaves desktop picture-in-picture when the last player closes.
  static Future<void> leaveDesktop() async {
    _desktop = false;
    try {
      await _channel.invokeMethod<void>('exit');
    } on MissingPluginException {
      // Not a Windows build.
    } on PlatformException catch (e) {
      debugPrint('Picture-in-picture: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_owner == this) {
      _owner = null;
      _channel.setMethodCallHandler(null);
      playing(false);
    }
    super.dispose();
  }
}
