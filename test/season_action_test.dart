import 'dart:async';

import 'package:flick/kit/notice.dart';
import 'package:flick/addons.dart';
import 'package:flick/downloads.dart';
import 'package:flick/history.dart' show ContentScope;
import 'package:flick/kit/download_button.dart' show DownloadRing;
import 'package:flick/screens/season_action.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/season_download.dart';
import 'package:flick/state.dart';
import 'package:flick/stream_pick.dart' show StreamChoice;
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Video _ep(int season, int n) =>
    (id: 'tt1:$season:$n', title: 'Ep $n', season: season, episode: n, released: null, thumbnail: null, imdb: null);

Meta _meta() => (scope: null, id: 'tt1', type: 'series', name: 'Show', poster: null, background: null, logo: null,
    description: null, releaseInfo: null, runtime: null, imdbRating: null, credits: null, genres: const [], trailers: const [],
    videos: [_ep(1, 1), _ep(1, 2), _ep(2, 1), _ep(2, 2)]);

final _source = Addon({'id': 'org.test', 'name': 'Test', 'resources': const []}, 'https://example.invalid');

class _Addons extends Addons {
  @override
  Future<Meta> meta(String type, String id) async => _meta();
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async => _meta();
  @override
  List<Addon> streamSources(String type, String videoId) => [_source];
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async => const [];
}

class _NoSources extends _Addons {
  @override
  List<Addon> streamSources(String type, String videoId) => const [];
}

class _Downloads extends Downloads {
  @override
  Future<void> refreshEnvironment() async {}
}

SeasonView _view(SeasonPhase phase, {int season = 2, int eligible = 8, int found = 3, int total = 8, int queued = 6,
        int failed = 2, int? busySeason}) =>
    (phase: phase, season: season, eligible: eligible, found: found, total: total, queued: queued, failed: failed,
        busySeason: busySeason);

Future<void> _row(WidgetTester tester, SeasonView view, {bool tv = false, double text = 1}) async {
  device.tv = tv;
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: flickTheme(),
    builder: (context, child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
    home: Scaffold(body: Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
        child: SeasonAction(view, onAction: () {})))),
  ));
  await tester.pump();
  // Past the state cross-fade: a child fading in at opacity 0 has no semantics yet.
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  final originalAddons = addons;
  final originalDownloads = downloads;
  final originalFor = seasonDownloadFor;
  final originalOpen = openDownloads;
  late List<String> asked;
  late Map<String, Completer<List<StreamChoice>>> gates;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    addons = _Addons();
    downloads = _Downloads();
    asked = [];
    gates = {};
    seasonDownloadFor = (m, eps) => SeasonDownload(m, eps,
        online: () async => true,
        poll: const Duration(milliseconds: 1),
        lookup: (p) {
          asked.add(p.videoId);
          return gates[p.videoId]?.future ?? Future.value(const <StreamChoice>[]);
        });
    openDownloads = (_) async {};
  });
  tearDown(() {
    device.tv = false;
    addons = originalAddons;
    downloads = originalDownloads;
    seasonDownloadFor = originalFor;
    openDownloads = originalOpen;
  });

  group('every phase fits 360x640, also at 1.3x text, on phone and TV', () {
    for (final tv in [false, true]) {
      for (final text in [1.0, 1.3]) {
        for (final phase in SeasonPhase.values) {
          testWidgets('${phase.name} tv=$tv text=$text', (tester) async {
            await _row(tester, _view(phase, busySeason: 1), tv: tv, text: text);
            expect(tester.takeException(), isNull);
            expect(find.text(seasonStatus(_view(phase, busySeason: 1)), findRichText: true), findsOneWidget);
            final box = tester.getRect(find.byType(SeasonAction));
            expect(box.height, greaterThanOrEqualTo(56));
            expect(box.right, lessThanOrEqualTo(360));
          });
        }
      }
    }
  });

  testWidgets('announces the start and outcomes, without announcing count ticks', (tester) async {
    bool announced(SeasonView view) => tester.widget<Semantics>(find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == seasonStatus(view))).properties.liveRegion == true;
    for (final outcome in [SeasonPhase.done, SeasonPhase.partial]) {
      final idle = _view(SeasonPhase.idle);
      await _row(tester, idle);
      expect(announced(idle), isFalse);
      final start = _view(SeasonPhase.searching, found: 0);
      await _row(tester, start);
      expect(announced(start), isTrue);
      final tick = _view(SeasonPhase.searching, found: 1);
      await _row(tester, tick);
      expect(announced(tick), isFalse);
      final end = _view(outcome);
      await _row(tester, end);
      expect(announced(end), isTrue);
    }
  });

  testWidgets('search uses the shared download ring and its episode count', (tester) async {
    await _row(tester, _view(SeasonPhase.searching, found: 3, total: 8));
    final ring = tester.widget<CustomPaint>(find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is DownloadRing)).painter! as DownloadRing;
    expect(ring.progress, 3 / 8);
  });

  testWidgets('TV action stays in place across phases and count ticks', (tester) async {
    double? left;
    for (final view in [
      _view(SeasonPhase.idle, total: 10),
      _view(SeasonPhase.searching, found: 9, total: 10),
      _view(SeasonPhase.searching, found: 10, total: 10),
      _view(SeasonPhase.done, total: 10),
    ]) {
      await _row(tester, view, tv: true);
      final text = find.text(seasonActionLabel(view)!);
      left ??= tester.getRect(text).left;
      expect(tester.getRect(text).left, left);
      expect(tester.widget<Text>(text).style!.fontSize, FlickTv.body.fontSize);
      expect(tester.widget<Text>(text).style!.color, FlickTokens.textPrimary);
    }
  });

  testWidgets('each state speaks its one action in full', (tester) async {
    final semantics = tester.ensureSemantics();
    final spoken = {
      SeasonPhase.idle: 'Download season 2, 8 episodes',
      SeasonPhase.searching: 'Stop finding releases',
      SeasonPhase.waiting: 'Stop finding releases',
      SeasonPhase.done: 'Open Downloads',
      SeasonPhase.partial: 'Retry, 2 episodes',
      SeasonPhase.stopped: 'Continue, 8 episodes',
      SeasonPhase.storageFull: 'Open Downloads',
      SeasonPhase.downloading: 'Open Downloads',
    };
    for (final e in spoken.entries) {
      await _row(tester, _view(e.key));
      expect(find.bySemanticsLabel(e.value), findsOneWidget, reason: e.key.name);
    }
    for (final phase in [SeasonPhase.downloaded, SeasonPhase.busy]) {
      await _row(tester, _view(phase, busySeason: 1));
      expect(find.byType(InkWell), findsNothing, reason: '${phase.name} has no action');
    }
    semantics.dispose();
  });

  group('the sheet', () {
    Future<void> open(WidgetTester tester, {required int eligible, Completer<DownloadQuality?>? out,
        Future<void> Function(DownloadQuality)? save}) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Builder(builder: (context) => Scaffold(
          body: TextButton(
              onPressed: () => showSeasonSheet(context, season: 2, episodes: 10, eligible: eligible,
                  quality: DownloadQuality.balanced, save: save ?? (_) async {}).then((q) => out?.complete(q)),
              child: const Text('open'))))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('counts what is skipped and returns the chosen quality', (tester) async {
      final out = Completer<DownloadQuality?>();
      await open(tester, eligible: 8, out: out);
      expect(find.text('10 episodes · 2 already here or downloading'), findsOneWidget);
      await tester.tap(find.text('Download 8 episodes'));
      await tester.pumpAndSettle();
      expect(await out.future, DownloadQuality.balanced);
    });

    testWidgets('nothing left hides search controls and closes without starting a run', (tester) async {
      final out = Completer<DownloadQuality?>();
      await open(tester, eligible: 0, out: out);
      expect(find.text('Nothing left to download'), findsOneWidget);
      expect(find.text('Quality'), findsNothing);
      expect(find.text('Closing this page stops the search'), findsNothing);
      expect(find.text('Download 0 episodes'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(await out.future, isNull);
    });

    testWidgets('failed quality save restores the choice and speaks the inline error', (tester) async {
      final semantics = tester.ensureSemantics();
      final out = Completer<DownloadQuality?>();
      final save = Completer<void>();
      await open(tester, eligible: 8, out: out, save: (_) => save.future);
      await tester.tap(find.text('Best · up to 1080p', findRichText: true));
      await tester.pump();
      await tester.tap(find.text('Download 8 episodes'));
      expect(out.isCompleted, isFalse, reason: 'confirm waits for the quality save');
      save.completeError(StateError('storage unavailable'));
      await tester.pumpAndSettle();
      const error = "Couldn't save quality. Still Balanced.";
      expect(find.text(error), findsOneWidget);
      expect(tester.widget<FlickNotice>(find.byType(FlickNotice)).live, isTrue);
      expect(find.ancestor(of: find.text('Balanced · up to 720p', findRichText: true),
          matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected == true)), findsOneWidget);
      await tester.tap(find.text('Download 8 episodes'));
      await tester.pumpAndSettle();
      expect(await out.future, DownloadQuality.balanced);
      semantics.dispose();
    });
  });

  group('on the Title page', () {
    Future<void> page(WidgetTester tester, {bool tv = false, bool still = false}) async {
      device.tv = tv;
      tester.view.physicalSize = tv ? const Size(1920, 1080) : const Size(360, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: flickTheme(),
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: still), child: child!),
        home: const TitleScreen((id: 'tt1', type: 'series', name: 'Show', poster: null, scope: null, releaseInfo: null)),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download 2 episodes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('no automatic source, no row', (tester) async {
      addons = _NoSources();
      await page(tester);
      expect(find.textContaining('to download'), findsNothing);
    });

    testWidgets('confirm starts a search; another season shows it as busy and off; Stop ends it', (tester) async {
      gates['tt1:1:1'] = Completer();
      await page(tester);
      expect(find.text('2 episodes to download', findRichText: true), findsOneWidget);
      await confirm(tester);
      expect(find.text('Finding releases · 0 of 2', findRichText: true), findsOneWidget);
      expect(asked, ['tt1:1:1']);

      await tester.tap(find.text('S2'));
      await tester.pumpAndSettle();
      expect(find.text('Finishing season 1', findRichText: true), findsOneWidget);
      expect(find.text('Download'), findsNothing, reason: 'one season at a time');
      expect(find.text('Stop'), findsNothing);

      await tester.tap(find.text('S1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop'));
      gates['tt1:1:1']!.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('0 queued · stopped', findRichText: true), findsOneWidget);
      expect(asked, ['tt1:1:1'], reason: 'the second episode was never tried');
      expect(find.text('Continue'), findsOneWidget);
    });

    testWidgets('leaving the page mid-run stops the search', (tester) async {
      gates['tt1:1:1'] = Completer();
      await page(tester);
      await confirm(tester);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      gates['tt1:1:1']!.complete(const []);
      await tester.pump(const Duration(milliseconds: 50));
      expect(asked, ['tt1:1:1'], reason: 'the second episode is not searched after the page is gone');
    });

    testWidgets('a run that adds nothing offers Retry', (tester) async {
      await page(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(find.text("Couldn't add this season", findRichText: true), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a second confirm while running does nothing', (tester) async {
      gates['tt1:1:1'] = Completer();
      await page(tester);
      await confirm(tester);
      await tester.pump(const Duration(seconds: 1)); // the idle action fades out with its state
      expect(find.text('Download'), findsNothing);
      expect(find.text('Stop'), findsOneWidget);
      expect(asked, ['tt1:1:1']);
    });

    testWidgets('reduced motion swaps the state at once', (tester) async {
      gates['tt1:1:1'] = Completer();
      await page(tester, still: true);
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download 2 episodes'));
      await tester.pump();
      await tester.pump();
      expect(find.text('2 episodes to download', findRichText: true), findsNothing);
      expect(find.text('Finding releases · 0 of 2', findRichText: true), findsOneWidget);
    });

    testWidgets('TV: Select opens the sheet; focus is on the action after Back and after confirm', (tester) async {
      await page(tester, tv: true);
      bool onAction() =>
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<SeasonAction>() != null;
      // The page opens on Play; Right enters the episodes at the row straight across.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(onAction(), isTrue, reason: 'one stop between the chips and the first episode');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Download 2 episodes'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Download 2 episodes'), findsNothing);
      expect(onAction(), isTrue, reason: 'Back returns focus to the action');

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't add this season", findRichText: true), findsOneWidget);
      expect(onAction(), isTrue, reason: 'focus stays on the action after confirm');
    });
  });
}
