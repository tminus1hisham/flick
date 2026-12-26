import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/screens/watched.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Video _v(int season, int episode) => (id: 'tt1:$season:$episode', title: 'S$season episode $episode', season: season,
    episode: episode, released: null, thumbnail: null, imdb: null);

const MetaPreview _show = (id: 'tt1', type: 'series', name: 'Show', poster: null, releaseInfo: null, scope: null);

class _Addons extends Addons {
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async => (id: id, type: type, name: 'Show', poster: null,
    background: null, logo: null, description: null, scope: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null,
    genres: const <String>[], trailers: const <Trailer>[], videos: [_v(1, 1), _v(1, 2), _v(2, 1), _v(2, 2)]);
  @override
  Future<Meta> meta(String type, String id) => scopedMeta(type, id, null);
  @override
  List<Addon> streamSources(String type, String videoId) => const [];
}

class _Failing extends ViewingHistory {
  @override
  Future<bool> store(String key, String value) async => false;
}

void main() {
  final original = addons;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await history.load();
    await saved.load();
    await settings.load();
    addons = _Addons();
  });
  tearDown(() {
    addons = original;
    device.tv = false;
  });

  Future<void> pump(WidgetTester tester, {required bool tv}) async {
    device.tv = tv;
    tester.view.physicalSize = tv ? const Size(960, 540) : const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), shortcuts: tv ? tvShortcuts : null,
      home: const TitleScreen(_show)));
    await tester.pumpAndSettle();
  }

  Future<void> finish(String id, {String? next}) => history.save(
    WatchProgress(type: 'series', videoId: id, title: 'Show', position: const Duration(minutes: 20),
      duration: const Duration(minutes: 20)),
    next: next == null ? null : WatchProgress(type: 'series', videoId: next, title: 'Show', position: Duration.zero,
      duration: Duration.zero, isNext: true));

  SemanticsNode row(WidgetTester tester, String start) =>
      tester.getSemantics(find.bySemanticsLabel(RegExp('^${RegExp.escape(start)}')).first);

  testWidgets('each row says where the viewer is: watched, next, in progress or untouched', (tester) async {
    final semantics = tester.ensureSemantics();
    await finish('tt1:1:1', next: 'tt1:1:2');
    await pump(tester, tv: false);
    expect(row(tester, 'E1 · S1 episode 1').label, endsWith(', watched'));
    expect(find.text('Watched'), findsOneWidget);
    expect(row(tester, 'E2 · S1 episode 2').label, endsWith(', next episode'));
    expect(find.text('Next'), findsOneWidget);
    await history.save(const WatchProgress(type: 'series', videoId: 'tt1:1:2', title: 'Show',
      position: Duration(minutes: 10), duration: Duration(minutes: 40)));
    await tester.pumpAndSettle();
    expect(row(tester, 'E2 · S1 episode 2').label, endsWith(', in progress, 10:00 of 40:00'));
    expect(find.text('30:00 left'), findsOneWidget);
    expect(find.text('Next'), findsNothing, reason: 'progress outranks Next on the same row');
    semantics.dispose();
  });

  testWidgets('a show nobody has started marks no row as next', (tester) async {
    await pump(tester, tv: false);
    expect(find.text('Next'), findsNothing);
    expect(find.text('Watched'), findsNothing);
  });

  testWidgets('the eye marks and unmarks, says so, and keeps its 48 dp target at 1.3x', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, tv: false);
    final eye = find.bySemanticsLabel('Mark S1 E1 watched');
    expect(tester.getSize(eye).shortestSide, greaterThanOrEqualTo(48));
    expect(tester.getSemantics(eye), isSemantics(hasToggledState: true, isToggled: false, isButton: true));
    await tester.tap(eye);
    await tester.pumpAndSettle();
    expect(history.isWatched('series', 'tt1:1:1'), isTrue);
    final unmark = find.bySemanticsLabel('Mark S1 E1 unwatched');
    expect(tester.getSemantics(unmark), isSemantics(hasToggledState: true, isToggled: true, isButton: true));
    await tester.tap(unmark);
    await tester.pumpAndSettle();
    expect(history.isWatched('series', 'tt1:1:1'), isFalse);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('a failed save says so on the row and leaves the mark as it was', (tester) async {
    final original = history;
    history = _Failing();
    addTearDown(() => history = original);
    await history.load();
    await pump(tester, tv: false);
    await tester.tap(find.byType(WatchedToggle).first);
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't save"), findsOneWidget);
    expect(history.isWatched('series', 'tt1:1:1'), isFalse);
    expect(find.text('Watched'), findsNothing);
  });

  testWidgets('on TV, Right from an episode reaches its eye and Select marks it', (tester) async {
    await pump(tester, tv: true);
    final rowFrame = find.descendant(of: find.byKey(const ValueKey('tt1:1:1')), matching: find.byType(FocusableActionDetector)).first;
    tester.widget<FocusableActionDetector>(rowFrame).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    final eye = find.descendant(of: find.byKey(const ValueKey('tt1:1:1')), matching: find.byType(WatchedToggle));
    final eyeNode = tester.widget<FocusableActionDetector>(
      find.descendant(of: eye, matching: find.byType(FocusableActionDetector))).focusNode!;
    expect(eyeNode.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(history.isWatched('series', 'tt1:1:1'), isTrue);
    expect(eyeNode.hasFocus, isTrue, reason: 'marking keeps the remote where it was');
  });

  for (final tv in [false, true]) {
    final name = tv ? 'TV' : 'phone';

    testWidgets('a show opens on the season the viewer is in ($name)', (tester) async {
      await history.save(const WatchProgress(type: 'series', videoId: 'tt1:1:2', title: 'Show',
        position: Duration(minutes: 20), duration: Duration(minutes: 20)), next: const WatchProgress(type: 'series',
        videoId: 'tt1:2:1', title: 'Show', position: Duration.zero, duration: Duration.zero, isNext: true));
      await pump(tester, tv: tv);
      expect(find.textContaining('S2 episode 1'), findsOneWidget);
      expect(find.textContaining('S1 episode 1'), findsNothing);
    });

    testWidgets('a new show opens on its first season, and a chosen season stays ($name)', (tester) async {
      await pump(tester, tv: tv);
      expect(find.textContaining('S1 episode 1'), findsOneWidget);
      await tester.tap(find.text('S2'));
      await tester.pumpAndSettle();
      expect(find.textContaining('S2 episode 1'), findsOneWidget);
      await history.setWatched('series', 'tt1:1:1', true);
      await tester.pumpAndSettle();
      expect(find.textContaining('S2 episode 1'), findsOneWidget);
    });
  }
}
