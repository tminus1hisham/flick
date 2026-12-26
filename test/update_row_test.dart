import 'dart:async';

import 'package:flick/kit/notice.dart';
import 'package:flick/screens/sources.dart';
import 'package:flick/state.dart' show device;
import 'package:flick/theme.dart';
import 'package:flick/widgets.dart' show Skeleton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ota_update/flutter_ota_update.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers each check when the test completes [check]; the installed version is [version], or unknown when null.
class _Ota extends FlutterOtaUpdate {
  _Ota({this.version}) : super(owner: 'test', repo: 'test');
  final String? version;
  Completer<OtaRelease?> check = Completer();
  int checks = 0;

  @override
  Future<String> getAppVersion() async => version ?? (throw UnsupportedError('no version'));

  @override
  Future<OtaRelease?> checkForUpdate({String? currentVersion}) {
    checks++;
    return check.future;
  }

  int installs = 0;

  @override
  Future<void> downloadAndInstall(OtaRelease release, {void Function(int, int)? onProgress, bool allowUnverified = false}) async {
    installs++;
  }
}

const _release = OtaRelease(version: 'v1.5.0', notes: '', htmlUrl: '', assetName: 'flick-1.5.0.apk', downloadUrl: '', assetApiUrl: '', size: 1, sha256: 'aa');

Future<void> _pump(WidgetTester tester, _Ota ota) async {
  await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: false), home: Scaffold(body: UpdateRow(ota: ota))));
  await tester.pump();
}

void main() {
  testWidgets('says which version is installed', (tester) async {
    await _pump(tester, _Ota(version: '1.4.0'));
    expect(find.text('You have 1.4.0'), findsOneWidget);
  });

  testWidgets('without a version it keeps the plain line', (tester) async {
    await _pump(tester, _Ota());
    expect(find.text('Get new versions from GitHub'), findsOneWidget);
  });

  testWidgets('a check waits as a skeleton, which TalkBack names', (tester) async {
    final semantics = tester.ensureSemantics();
    final ota = _Ota(version: '1.4.0');
    await _pump(tester, ota);
    await tester.tap(find.text('Check'));
    await tester.pump();
    expect(find.byType(Skeleton), findsOneWidget);
    expect(find.text('You have 1.4.0'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Checking for updates')), findsOneWidget);
    ota.check.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(Skeleton), findsNothing);
    expect(find.text("You're on the latest version."), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a failed check is an inline failure with Retry, which checks again', (tester) async {
    final ota = _Ota(version: '1.4.0');
    await _pump(tester, ota);
    await tester.tap(find.text('Check'));
    await tester.pump();
    ota.check.completeError(OtaException('HTTP_ERROR', 'down'));
    await tester.pumpAndSettle();
    expect(find.byType(FlickNotice), findsOneWidget);
    expect(find.text("Couldn't reach GitHub, or there is no release yet."), findsOneWidget);
    expect(find.text('You have 1.4.0'), findsOneWidget, reason: 'the row keeps its own line');

    ota.check = Completer()..complete(null);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(ota.checks, 2);
    expect(find.byType(FlickNotice), findsNothing);
    expect(find.text("You're on the latest version."), findsOneWidget);
  });

  testWidgets('the remote keeps its place from Check to Install', (tester) async {
    device.tv = true;
    addTearDown(() => device.tv = false);
    final ota = _Ota(version: '1.4.0');
    await _pump(tester, ota);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(ota.checks, 1, reason: 'a second press while checking does nothing');
    ota.check.complete(_release);
    await tester.pumpAndSettle();
    expect(find.text('Install'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(ota.installs, 1);
  });

  testWidgets('Retry hands the remote back to the row', (tester) async {
    device.tv = true;
    addTearDown(() => device.tv = false);
    final ota = _Ota(version: '1.4.0');
    await _pump(tester, ota);
    await tester.tap(find.text('Check'));
    await tester.pump();
    ota.check.completeError(const OtaException('HTTP_ERROR', 'down'));
    await tester.pumpAndSettle();
    ota.check = Completer();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    ota.check.complete(_release);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(ota.installs, 1);
  });
}
