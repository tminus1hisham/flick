import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_windows/webview_windows.dart';

Future<void>? _environment;

/// Browser data belongs in writable app storage, also for installed copies under Program Files.
Future<void> ensureWindowsBrowser() => _environment ??= _initialize().catchError((Object error) {
  _environment = null;
  throw error;
});

Future<void> _initialize() async {
  if (await WebviewController.getWebViewVersion() == null) throw PlatformException(code: 'unsupported');
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/browser');
  await dir.create(recursive: true);
  await WebviewController.initializeEnvironment(userDataPath: dir.path);
}
