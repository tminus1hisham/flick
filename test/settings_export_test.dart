import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Layout evidence for design review: flutter test --dart-define=EXPORT_SETTINGS=true test/settings_export_test.dart
void main() {
  if (!const bool.fromEnvironment('EXPORT_SETTINGS')) return;

  testWidgets('export every stop on phone and TV', (tester) async {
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
    addons = Addons();
    addTearDown(tester.view.reset);
    addTearDown(() => device.tv = false);

    Future<void> export(String name, {Size size = const Size(360, 640), double scale = 1, bool tv = false, bool talkBack = false,
        Map<String, Object> prefs = const {'autoplayNext': true}, Future<void> Function()? then}) async {
      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues(prefs);
      await tester.runAsync(settings.load);
      device.tv = tv;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = tv ? FakeViewPadding.zero : const FakeViewPadding(top: 24);
      final boundary = GlobalKey();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: tv), debugShowCheckedModeBanner: false,
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), accessibleNavigation: talkBack), child: navigator!),
        // The shell's bar, so the dial is judged beside what it really sits on.
        home: Scaffold(body: const SettingsScreen(), bottomNavigationBar: tv ? null : NavigationBar(selectedIndex: 4, destinations: const [
          NavigationDestination(icon: Icon(Icons.explore_outlined), label: 'Discover'),
          NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), label: 'Anime'),
          NavigationDestination(icon: Icon(Icons.live_tv_outlined), label: 'Live'),
          NavigationDestination(icon: Icon(Icons.download_outlined), label: 'Downloads'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ])),
      )));
      await tester.pump(const Duration(milliseconds: 400));
      await then?.call();
      // Two: the first frame only starts anything a key press set going, at its first value.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() async {
        final image = await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 2);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/settings-dial').create(recursive: true);
          await File('build/settings-dial/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        } finally { image.dispose(); }
      });
      expect(tester.takeException(), isNull, reason: name);
    }

    PageController pages() => tester.widget<PageView>(find.byType(PageView)).controller!;
    Future<void> Function() stop(int index) => () async {
      pages().jumpToPage(index);
      await tester.pump(const Duration(milliseconds: 400));
    };

    for (final (scale, tag) in [(1.0, '1.0'), (1.3, '1.3')]) {
      await export('phone-playback-$tag', scale: scale);
      await export('phone-language-$tag', scale: scale, then: stop(1));
      await export('phone-sources-$tag', scale: scale, then: stop(2));
      await export('phone-app-$tag', scale: scale, then: stop(3));
    }
    await export('phone-393-language', size: const Size(393, 851), then: stop(1));
    // Held there: anything let go snaps to a stop before it can be captured.
    late TestGesture held;
    await export('phone-mid-turn', then: () async {
      held = await tester.startGesture(const Offset(300, 200));
      await held.moveBy(const Offset(-40, 0));
      await tester.pump();
      await held.moveBy(const Offset(-150, 0));
      await tester.pump();
    });
    await held.up();
    await tester.pumpAndSettle();
    await export('phone-language-200', prefs: {'subtitleAppearance': '{"size":200,"background":true}'}, then: stop(1));
    await export('phone-language-75-outline', prefs: {'subtitleAppearance': '{"size":75,"background":false}'}, then: stop(1));
    await export('phone-sources-form', then: () async {
      await stop(2)();
      await tester.tap(find.text('Add a source'));
      await tester.pump(const Duration(milliseconds: 400));
    });
    await export('phone-talkback-tabs', talkBack: true, then: stop(1));
    await export('phone-sources-tail', then: () async {
      await stop(2)();
      final list = find.ancestor(of: find.text('Add a source'), matching: find.byType(Scrollable)).first;
      // The real end: a larger jump overscrolls and captures blank stretch.
      final position = tester.state<ScrollableState>(list).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 400));
    });
    await export('phone-landscape', size: const Size(640, 360));

    for (final (scale, tag) in [(1.0, '1.0'), (1.3, '1.3')]) {
      await export('tv-playback-$tag', tv: true, size: const Size(816, 540), scale: scale, then: () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      });
      await export('tv-language-$tag', tv: true, size: const Size(816, 540), scale: scale, then: () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      });
    }
  });
}
