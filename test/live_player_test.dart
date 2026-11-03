import 'package:flick/live.dart';
import 'package:flick/screens/live_player.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
    var opened = 0;
    const title = 'A very long home team versus an equally long visiting team in the championship';
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
      data: const MediaQueryData(size: Size(360, 640), textScaler: TextScaler.linear(1.3),
        padding: EdgeInsets.only(top: 24, bottom: 24)),
      child: Scaffold(body: LivePlayerPage(
        video: const ColoredBox(key: videoKey, color: FlickTokens.surface1), title: title,
        event: game(title, 'A long league name that wraps across multiple lines'),
        channel: server('English commentary and international broadcast'), onQueue: () { opened++; },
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
    await tester.scrollUntilVisible(find.text('Queue / Server'), 100);
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(find.text('Queue / Server')), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Queue / Server'));
    expect(opened, 1);
    expect(tester.getSize(find.byType(TextButton).first).height, greaterThanOrEqualTo(48));
    await tester.scrollUntilVisible(find.text('Retry'), 100);
    await tester.pumpAndSettle();
    expect(find.text('Retry').hitTestable(), findsOneWidget);
    expect(tester.getRect(find.byKey(videoKey)), video);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching updates game, league and announced server without replacing video', (tester) async {
    Future<void> show(String title, String league, String channel) => tester.pumpWidget(
      MaterialApp(theme: flickTheme(), home: Scaffold(body: LivePlayerPage(
        video: const SizedBox(key: videoKey), title: title,
        event: game(title, league), channel: server(channel), onQueue: () {},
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
      video: const SizedBox(key: videoKey), title: 'Live game', onQueue: () {},
    ))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(videoKey)).height, lessThanOrEqualTo(140));
  });
}
