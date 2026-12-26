import 'package:flick/history.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/progress.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/history.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailingHistory extends ViewingHistory {
  bool fail = true;
  @override
  Future<void> remove(String type, String videoId, {ContentScope? scope}) async {
    await super.remove(type, videoId, scope: scope);
    if (fail) throw StateError('Storage unavailable');
  }
}

Future<void> seed(int count) async {
  for (var i = 0; i < count; i++) {
    await history.save(WatchProgress(type: 'series', videoId: 'tt123:1:$i',
      title: 'Title $i', subtitle: 'Episode $i', position: const Duration(seconds: 123),
      duration: const Duration(minutes: 20)));
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await history.load();
    await saved.load();
    await settings.load();
  });
  tearDown(() {
    device.tv = false;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  Future<void> pump(WidgetTester tester, {bool tv = false, bool settingsTab = false}) async {
    device.tv = tv;
    tester.view.physicalSize = tv ? const Size(1920, 1080) : const Size(1080, 1920);
    tester.view.devicePixelRatio = tv ? 2 : 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), shortcuts: tv ? tvShortcuts : null,
      home: settingsTab ? const Scaffold(body: SettingsScreen()) : HistoryScreen(history)));
    await tester.pumpAndSettle();
  }

  testWidgets('a next episode shows no time and can be removed', (tester) async {
    await history.save(const WatchProgress(type: 'series', videoId: 'tt123:1:1', title: 'Show', position: Duration(minutes: 20),
      duration: Duration(minutes: 20)), next: const WatchProgress(type: 'series', videoId: 'tt123:1:2', title: 'Show',
        subtitle: 'S1 E2', position: Duration.zero, duration: Duration.zero, isNext: true));
    await pump(tester);
    expect(find.text('Next episode'), findsOneWidget);
    expect(find.byType(FlickProgress), findsNothing);
    expect(find.textContaining('0:00:00'), findsNothing);
    await tester.tap(find.byTooltip('Remove Show from history'));
    await tester.pumpAndSettle();
    expect(history.entries, isEmpty);
    expect(history.isWatched('series', 'tt123:1:1'), isTrue, reason: 'removing one entry leaves the marks');
  });

  testWidgets('marks with no entries can still be cleared, and the confirmation names them', (tester) async {
    await history.setWatched('series', 'tt123:1:1', true);
    await pump(tester);
    expect(find.text('No unfinished videos'), findsOneWidget);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(find.textContaining('watched marks'), findsOneWidget);
    await tester.tap(find.text('Clear history'));
    await tester.pumpAndSettle();
    expect(history.isWatched('series', 'tt123:1:1'), isFalse);
    expect(find.text('Clear all'), findsNothing);
  });

  testWidgets('removes only the selected episode and persists the change', (tester) async {
    await seed(2);
    await pump(tester);
    expect(find.text('Title 1'), findsOneWidget);
    expect(find.text('0:02:03 / 0:20:00'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Remove Title 1 from history'));
    await tester.pumpAndSettle();
    expect(find.text('Title 1'), findsNothing);
    expect(find.text('Title 0'), findsOneWidget);
    final restored = ViewingHistory();
    await restored.load();
    expect(restored.entries.single.videoId, 'tt123:1:0');
    expect(tester.takeException(), isNull);
  });

  testWidgets('clear all requires confirmation, can cancel and persists an empty list', (tester) async {
    await seed(1);
    await pump(tester);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(history.entries.length, 1);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Clear history'), findsNothing);
    expect(history.entries.length, 1);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear history'));
    await tester.pumpAndSettle();
    expect(find.text('No unfinished videos'), findsOneWidget);
    expect(find.text('Clear all'), findsNothing);
    final restored = ViewingHistory();
    await restored.load();
    expect(restored.entries, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed change stays retryable even after its last row disappears', (tester) async {
    await seed(1);
    final store = _FailingHistory();
    await store.load();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: HistoryScreen(store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove Title 0 from history'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('No unfinished videos'), findsOneWidget);
    store.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    final restored = ViewingHistory();
    await restored.load();
    expect(restored.entries, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final tv in [false, true]) {
    testWidgets('Settings opens history and Back returns (${tv ? 'TV' : 'phone'})', (tester) async {
      await saved.load();
    await settings.load();
      await pump(tester, tv: tv, settingsTab: true);
      // Viewing history lives in the App stop. The phone turns the dial to it; TV has tabs.
      final dial = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(PageView));
      if (dial.evaluate().isEmpty) {
        await tester.tap(find.text('App'));
      } else {
        tester.widget<PageView>(dial).controller!.jumpToPage(3);
      }
      await tester.pumpAndSettle();
      expect(tester.getSize(find.ancestor(of: find.text('Viewing history'), matching: find.byType(FocusFrame))).height, greaterThanOrEqualTo(48));
      await tester.tap(find.text('Viewing history'));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);
      expect(find.text('No unfinished videos'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('TV remote reveals long history and keeps focus after removal at larger text', (tester) async {
    await seed(12);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    await pump(tester, tv: true);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'History Back');
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    final node = FocusManager.instance.primaryFocus!;
    expect(node.context!.findAncestorWidgetOfExactType<RevealArea>(), isNotNull);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(scroll.pixels, greaterThan(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(history.entries.length, 11);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'History Back');
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(320, 640), const Size(960, 540), const Size(1600, 900)]) {
    testWidgets('poster rows fit $size with large text and bounded content', (tester) async {
      await history.save(const WatchProgress(type: 'movie', videoId: 'tt123',
        title: 'A very long movie title that should wrap across multiple lines',
        position: Duration(minutes: 15), duration: Duration(hours: 1)));
      await history.save(const WatchProgress(type: 'series', videoId: 'tt456:1:1',
        title: 'A series with a long title', subtitle: 'Season 1, Episode 1: A long episode name',
        position: Duration(minutes: 2), duration: Duration.zero));
      await pump(tester, tv: size.width > 400);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey(history.entries.last.key));
      await tester.scrollUntilVisible(row, 150);
      await tester.pumpAndSettle();
      expect(tester.getSize(row).width, lessThanOrEqualTo(960));
      expect(tester.widget<FlickProgress>(find.byType(FlickProgress)).value, 0.25);
      final remove = find.byTooltip('Remove ${history.entries.last.title} from history');
      expect(tester.getSize(remove).shortestSide, greaterThanOrEqualTo(48));
      expect(find.byIcon(Icons.movie_outlined), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
