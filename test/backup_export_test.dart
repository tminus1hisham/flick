import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/kit/sheet.dart';
import 'package:flick/screens/backup.dart';
import 'package:flick/screens/backup_sheet.dart';
import 'package:flick/backup.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Layout evidence for design review: flutter test --dart-define=EXPORT_BACKUP=true test/backup_export_test.dart
void main() {
  if (!const bool.fromEnvironment('EXPORT_BACKUP')) return;

  testWidgets('export the backup rows and sheets on phone and TV', (tester) async {
    await tester.runAsync(() async {
      final text = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) {
        text.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
      }
      await text.load();
      await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
      final icons = FontLoader('MaterialIcons')..addFont(File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      await icons.load();
    });
    addTearDown(tester.view.reset);
    addTearDown(() => device.tv = false);
    String? picked;
    const channel = MethodChannel('flick/backup');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async =>
        call.method == 'open' ? Uint8List.fromList(utf8.encode(picked!)) : (call.arguments as Map)['name']);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final summary = BackupSummary(created: DateTime(2026, 11, 6), myList: 24, favourites: 7, likes: 31, history: 12, queue: 3,
      sources: const ['Torrentio (Real-Debrid)', 'Comet']);

    Future<void> export(String name, {double scale = 1, bool tv = false, Future<void> Function(BuildContext)? then}) async {
      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() async { await settings.load(); addons = Addons(); await addons.load(); });
      device.tv = tv;
      // A remote is a keyboard: the ring shows, as on a real TV.
      FocusManager.instance.highlightStrategy = tv ? FocusHighlightStrategy.alwaysTraditional : FocusHighlightStrategy.automatic;
      tester.view.physicalSize = tv ? const Size(960, 540) : const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = tv ? FakeViewPadding.zero : const FakeViewPadding(top: 24);
      final boundary = GlobalKey();
      late BuildContext page;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: tv), debugShowCheckedModeBanner: false,
        shortcuts: tv ? tvShortcuts : null,
        builder: (context, navigator) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: navigator!),
        home: Scaffold(appBar: tv ? null : AppBar(title: const Text('Settings'), toolbarHeight: 48),
          body: Builder(builder: (context) {
            page = context;
            return ListView(children: [BackupRows(now: () => DateTime(2026, 11, 7))]);
          })),
      )));
      await tester.pump(const Duration(milliseconds: 400));
      await then?.call(page);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() async {
        final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 2);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/backup').create(recursive: true);
          await File('build/backup/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        } finally { image.dispose(); }
      });
      expect(tester.takeException(), isNull, reason: name);
    }

    Future<void> Function(BuildContext) sheet(Widget child) => (context) async {
      showFlickSheet<void>(context, (_) => child);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    };
    Future<void> restoreFile(BuildContext _, String file, {bool commit = false}) async {
      picked = file;
      await tester.tap(find.widgetWithText(FlickButton, 'Restore'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      if (!commit) return;
      await tester.tap(find.widgetWithText(FlickButton, 'Restore').last);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }
    final file = jsonEncode({'app': 'flick', 'version': 1, 'created': '2026-11-06T09:30:00.000Z', 'data': {'autoplayNext': false}});

    for (final (scale, tag) in [(1.0, '1.0'), (1.3, '1.3')]) {
      await export('phone-rows-$tag', scale: scale);
      await export('phone-restore-sheet-$tag', scale: scale, then: sheet(BackupSheet(summary: summary, onRestore: () {})));
      await export('phone-sources-sheet-$tag', scale: scale, then: sheet(BackupSourcesSheet(sources: const [('Torrentio (Real-Debrid)', 'https://torrentio.strem.fun/realdebrid=KEY'), ('Comet', 'https://comet.example')])));
    }
    await export('phone-settings-only-sheet', then: sheet(BackupSheet(onRestore: () {}, summary: BackupSummary(created: DateTime(2026, 11, 6)))));
    await export('phone-left-out-sheet', then: sheet(BackupSheet(onRestore: () {},
      summary: BackupSummary(created: DateTime(2026, 11, 6), myList: 3, sourcesLeftOut: true))));
    await export('phone-restored', then: (c) => restoreFile(c, file, commit: true));
    await export('phone-wrong-file', then: (c) => restoreFile(c, '{"hello": 1}'));
    await export('tv-rows', tv: true);
    await export('tv-restore-sheet', tv: true, then: sheet(BackupSheet(summary: summary, onRestore: () {})));
    await export('tv-sources-sheet', tv: true, then: sheet(BackupSourcesSheet(sources: const [('Torrentio (Real-Debrid)', 'https://torrentio.strem.fun/realdebrid=KEY'), ('Comet', 'https://comet.example')])));
  });
}
