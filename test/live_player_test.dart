import 'package:flick/live.dart';
import 'package:flick/screens/live_player.dart';
import 'package:flick/screens/live_queue.dart';
import 'package:flick/theme.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Client extends LiveClient {
  @override
  Future<List<LiveEvent>> events(int sport) async => [];
  @override
  Future<List<LiveChannel>> channels(LiveEvent event) async => [
    (id: 2, sport: event.sport, eventId: event.id, site: 2001, name: 'Backup server', available: true),
  ];
  @override
  Future<void> cancelPrepared() async {}
}

void main() {
  const videoKey = ValueKey('video');
  LiveEvent game(String name, String league) => (id: 41, sport: 1, name: name,
    league: league, start: DateTime(2026, 11, 3), status: 100);
  LiveChannel server(String name) => (id: 1, sport: 1, eventId: 41, site: 2001,
    name: name, available: true);

  testWidgets('portrait video stays 16:9 above scrollable details and recovery at large text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var returnedLive = 0;
    const title = 'A very long home team versus an equally long visiting team in the championship';
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
      data: const MediaQueryData(size: Size(360, 640), textScaler: TextScaler.linear(1.3),
        padding: EdgeInsets.only(top: 24, bottom: 24)),
      child: Scaffold(body: LivePlayerPage(
        video: const ColoredBox(key: videoKey, color: FlickTokens.surface1), title: title,
        event: game(title, 'A long league name that wraps across multiple lines'),
        channel: server('English commentary and international broadcast'), onLive: () { returnedLive++; },
        queue: LiveQueuePanel(client: _Client(), event: game(title, 'League'), channel: server('English'),
          embedded: true, onSwitch: (_, _) async => true),
        feedback: Column(children: [
          const Text('Could not play this source.'),
          TextButton(onPressed: () {}, child: const Text('Retry')),
        ]),
      )),
    )));
    await tester.pumpAndSettle();
    final video = tester.getRect(find.byKey(videoKey));
    expect(video.width, 360);
    expect(video.height, closeTo(202.5, .01));
    expect(tester.getTopLeft(find.text(title)).dy, greaterThanOrEqualTo(video.bottom));
    expect(byFlick('Close live queue'), findsNothing);
    await tester.tap(find.byTooltip('Go live'));
    expect(returnedLive, 1);
    final outer = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Retry'), 100, scrollable: outer);
    await tester.pumpAndSettle();
    expect(find.text('Retry').hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Server'), 100, scrollable: outer);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Server'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Backup server'), 100, scrollable: find.descendant(of: find.byKey(const ValueKey('live-queue-list')), matching: find.byType(Scrollable)));
    expect(find.text('Backup server'), findsOneWidget);
    expect(tester.getSize(find.byType(FlickButton).first).height, greaterThanOrEqualTo(48));
    expect(tester.getRect(find.byKey(videoKey)), video);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching updates game, league and announced server without replacing video', (tester) async {
    Future<void> show(String title, String league, String channel) => tester.pumpWidget(
      MaterialApp(theme: flickTheme(), home: Scaffold(body: LivePlayerPage(
        video: const SizedBox(key: videoKey), title: title,
        event: game(title, league), channel: server(channel), onLive: () {}, queue: const SizedBox(),
      ))));
    await show('First game', 'First league', 'English');
    final element = tester.element(find.byKey(videoKey));
    await show('Second game', 'Second league', 'Backup');
    expect(find.text('First game'), findsNothing);
    expect(find.text('Second game'), findsOneWidget);
    expect(find.text('Second league'), findsOneWidget);
    expect(find.text('Server · Backup'), findsOneWidget);
    final announcement = tester.widget<Semantics>(find.ancestor(of: find.text('Server · Backup'),
      matching: find.byType(Semantics)).first);
    expect(announcement.properties.liveRegion, isTrue);
    expect(tester.element(find.byKey(videoKey)), same(element));
    expect(tester.takeException(), isNull);
  });

  testWidgets('short landscape viewport during fullscreen rotation keeps the page bounded', (tester) async {
    tester.view.physicalSize = const Size(640, 280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(body: LivePlayerPage(
      video: const SizedBox(key: videoKey), title: 'Live game', onLive: () {}, queue: const SizedBox(),
    ))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(videoKey)).height, lessThanOrEqualTo(140));
  });

  testWidgets('embedded server switching and keyboard leave portrait video mounted', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var switched = 0;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(body: LivePlayerPage(
      video: const SizedBox(key: videoKey), title: 'Game', onLive: () {},
      queue: LiveQueuePanel(client: _Client(), event: game('Game', 'League'), channel: server('English'),
        embedded: true, onSwitch: (_, _) async { switched++; return true; }),
    ))));
    await tester.pumpAndSettle();
    final element = tester.element(find.byKey(videoKey));
    final video = tester.getRect(find.byKey(videoKey));
    expect(tester.getTopLeft(find.text('Queue')).dy, greaterThanOrEqualTo(video.bottom));
    await tester.tap(find.text('Server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup server'));
    await tester.pumpAndSettle();
    expect(switched, 1);
    await tester.tap(find.text('Queue'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byType(TextField), 200,
      scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tester.enterText(find.byType(TextField), 'Chelsea');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(tester.element(find.byKey(videoKey)), same(element));
    expect(find.text('Queue / Server'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Go live exposes an accessible tap action', (tester) async {
    final semantics = tester.ensureSemantics();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(
      body: GoLiveButton(onPressed: () { calls++; }))));
    expect(tester.getSemantics(find.bySemanticsLabel('Go live')), matchesSemantics(
      label: 'Go live', isButton: true, hasTapAction: true));
    await tester.tap(find.text('Live'));
    expect(calls, 1);
    semantics.dispose();
  });
}

/// A FlickButton by its label; the kit adds a Tooltip only on desktop.
Finder byFlick(String label) => find.byWidgetPredicate((w) => w is FlickButton && w.label == label);
