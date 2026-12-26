import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Video _v(int episode) => (id: 'tt1:1:$episode', title: 'Episode $episode', season: 1, episode: episode,
    released: null, thumbnail: null, imdb: null);

const MetaPreview _show = (id: 'tt1', type: 'series', name: 'Show', poster: null, releaseInfo: null, scope: null);

class _Addons extends Addons {
  @override
  Future<Meta> scopedMeta(String type, String id, ContentScope? scope) async => (id: id, type: type, name: 'Show',
    poster: null, background: null, logo: null, description: null, scope: null, releaseInfo: null, runtime: null,
    imdbRating: null, credits: null, genres: const <String>[], trailers: const <Trailer>[], videos: [_v(1), _v(2), _v(3), _v(4)]);
  @override
  Future<Meta> meta(String type, String id) => scopedMeta(type, id, null);
  @override
  List<Addon> streamSources(String type, String videoId) => const [];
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
  tearDown(() => addons = original);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const TitleScreen(_show)));
    await tester.pumpAndSettle();
  }

  // E1 watched, E2 in progress, E3 next, E4 untouched.
  Future<void> watch() async {
    await history.save(
      const WatchProgress(type: 'series', videoId: 'tt1:1:1', title: 'Show', position: Duration(minutes: 20),
        duration: Duration(minutes: 20)),
      next: const WatchProgress(type: 'series', videoId: 'tt1:1:3', title: 'Show', position: Duration.zero,
        duration: Duration.zero, isNext: true));
    await history.save(const WatchProgress(type: 'series', videoId: 'tt1:1:2', title: 'Show',
      position: Duration(minutes: 5), duration: Duration(minutes: 40)));
  }

  Finder hint(int e) => find.bySemanticsLabel(RegExp('^E$e · .*Hidden to avoid spoilers'));

  testWidgets('on: unwatched and next episodes are blurred and say so; watched and in-progress ones are not',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await settings.saveHideSpoilers(true);
    await watch();
    await pump(tester);
    expect(find.byType(ImageFiltered), findsNWidgets(2));
    expect(hint(3), findsOneWidget);
    expect(hint(4), findsOneWidget);
    expect(hint(1), findsNothing);
    expect(hint(2), findsNothing);
    expect(find.textContaining('Episode 4'), findsOneWidget, reason: 'the title stays');
    semantics.dispose();
  });

  testWidgets('marking an episode watched from its row un-blurs it at once', (tester) async {
    await settings.saveHideSpoilers(true);
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(find.byType(ImageFiltered), findsNWidgets(4));
    await tester.tap(find.bySemanticsLabel('Mark S1 E1 watched'));
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNWidgets(3));
    semantics.dispose();
  });

  testWidgets('the Hide spoilers button beside Episodes turns the blur on and off, and saves it', (tester) async {
    await pump(tester);
    expect(find.byType(ImageFiltered), findsNothing);
    await tester.tap(find.byTooltip('Hide spoilers'));
    await tester.pumpAndSettle();
    expect(settings.hideSpoilers, isTrue);
    expect(find.byType(ImageFiltered), findsNWidgets(4));
    await tester.tap(find.byTooltip('Hide spoilers'));
    await tester.pumpAndSettle();
    expect(settings.hideSpoilers, isFalse);
    expect(find.byType(ImageFiltered), findsNothing);
  });

  testWidgets('off: nothing is blurred', (tester) async {
    await watch();
    await pump(tester);
    expect(find.byType(ImageFiltered), findsNothing);
  });
}
