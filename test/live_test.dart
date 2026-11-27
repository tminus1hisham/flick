import 'dart:async';

import 'package:flick/kit/focus.dart';
import 'package:flick/live.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/live.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/kit/live_loading.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

LiveEvent event(String name, {int sport = 1, String league = 'Premier League'}) => (
  id: 41, sport: sport, name: name, league: league,
  start: DateTime(2026, 11, 1, 18), status: 100,
);

class _Client extends LiveClient {
  int stops = 0;
  List<LiveChannel>? channelRows;
  Completer<List<LiveChannel>>? pendingChannels;
  Object? channelsError;
  final resolved = <LiveChannel>[];
  Future<LiveSource> Function(LiveChannel)? resolver;
  @override
  Future<void> stop() async { stops++; }
  final requests = <int>[];
  final pending = <int, Completer<List<LiveEvent>>>{};
  @override
  Future<List<LiveEvent>> events(int sport) {
    requests.add(sport);
    return (pending[sport] = Completer<List<LiveEvent>>()).future;
  }
  @override
  Future<List<LiveChannel>> channels(LiveEvent event) async {
    if (channelsError != null) throw channelsError!;
    return pendingChannels != null ? await pendingChannels!.future : channelRows ?? [
    (id: 1, sport: event.sport, eventId: event.id, site: 2001, name: 'English', available: true),
    (id: 2, sport: event.sport, eventId: event.id, site: 2001, name: 'Backup', available: false),
  ];
  }
  @override
  Future<LiveSource> resolve(LiveChannel channel) async {
    resolved.add(channel);
    if (resolver != null) return resolver!(channel);
    throw PlatformException(code: 'unavailable', message: 'This channel is unavailable.');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() { device.tv = false; });

  test('native bridge preserves source identity and resolves each time', () async {
    const channel = MethodChannel('flick/live');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return {'url': 'https://media.example/${calls.length}.m3u8', 'headers': {'Referer': 'https://source.example/'}};
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final client = LiveClient();
    const source = (id: 3, eventId: 41, sport: 6, site: 2001, name: 'English', available: true);
    final first = await client.resolve(source), second = await client.resolve(source);
    expect(first.url, isNot(second.url));
    expect(second.headers['Referer'], 'https://source.example/');
    expect(calls.last.arguments, {'sport': 6, 'eventId': 41, 'id': 3, 'site': 2001});
    await client.stop();
    expect(calls.last.method, 'stop');
  });

  Future<void> pump(WidgetTester tester, _Client client, {bool active = true, bool tv = false,
      LivePlayerLauncher openPlayer = playLive}) async {
    device.tv = tv;
    tester.view.physicalSize = tv ? const Size(1920, 1080) : const Size(360, 640);
    tester.view.devicePixelRatio = tv ? 2 : 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), shortcuts: tv ? tvShortcuts : null,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
      home: LiveTab(client: client, active: active, openPlayer: openPlayer)));
    await tester.pump();
  }

  testWidgets('inactive tab is lazy; first visit loads once', (tester) async {
    final client = _Client();
    await pump(tester, client, active: false);
    expect(client.requests, isEmpty);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: LiveTab(client: client)));
    await tester.pump();
    expect(client.requests, [1]);
    client.pending[1]!.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('No events for Football.'), findsOneWidget);
  });

  testWidgets('empty live events can be pulled and refresh keeps the sport and search', (tester) async {
    final client = _Client();
    await pump(tester, client);
    client.pending[1]!.complete([]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basketball'));
    await tester.pump();
    client.pending[2]!.complete([]);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Lakers');
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(client.requests, [1, 2, 2]);
    client.pending[2]!.complete([event('Lakers game', sport: 2)]);
    await tester.pumpAndSettle();
    expect(find.text('Lakers game'), findsOneWidget);
    expect(find.text('Lakers'), findsOneWidget);
  });

  testWidgets('refresh retains events while a sport change clears them', (tester) async {
    final client = _Client();
    await pump(tester, client);
    client.pending[1]!.complete([event('Football game')]);
    await tester.pumpAndSettle();
    final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pump();
    expect(find.text('Football game'), findsOneWidget);
    client.pending[1]!.complete([event('New football game')]);
    await refresh; await tester.pumpAndSettle();
    expect(find.text('New football game'), findsOneWidget);
    await tester.tap(find.text('Basketball')); await tester.pump();
    expect(find.text('New football game'), findsNothing);
    client.pending[2]!.complete([event('Basketball game', sport: 2)]);
    await tester.pumpAndSettle();
    expect(find.text('Basketball game'), findsOneWidget);
  });

  testWidgets('refreshing channels does not launch playback again', (tester) async {
    final client = _Client();
    await pump(tester, client);
    client.pending[1]!.complete([event('Game')]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Game'));
    await tester.pumpAndSettle();
    expect(client.resolved.length, 1);
    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pumpAndSettle();
    expect(client.resolved.length, 1);
    expect(find.text('English'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sport switches ignore late results and show channel failure inline', (tester) async {
    final client = _Client();
    await pump(tester, client);
    expect(find.byType(LiveLoading), findsWidgets);
    await tester.tap(find.text('Basketball'));
    await tester.pump();
    client.pending[2]!.complete([event('Basketball game', sport: 2)]);
    await tester.pumpAndSettle();
    client.pending[1]!.complete([event('Late football')]);
    await tester.pumpAndSettle();
    expect(find.text('Late football'), findsNothing);
    await tester.tap(find.text('Basketball game'));
    await tester.pumpAndSettle();
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);
    expect(client.resolved.map((channel) => channel.id), [1]);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('This channel is unavailable.'), findsOneWidget);
    expect(client.stops, 2);
    expect(find.text('Watch live'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden Live tab stops its pending animation and resumes on return', (tester) async {
    final client = _Client();
    Future<void> show(bool active) => tester.pumpWidget(MaterialApp(theme: flickTheme(),
      home: LiveTab(client: client, active: active)));
    AnimationController motion() => tester.widget<AnimatedBuilder>(find.descendant(
      of: find.byType(LiveLoading), matching: find.byType(AnimatedBuilder)).first).animation as AnimationController;
    await show(true);
    await tester.pump(const Duration(milliseconds: 350));
    expect(motion().isAnimating, isTrue);
    await show(false);
    expect(motion().isAnimating, isFalse);
    final still = motion().value;
    await tester.pump(const Duration(seconds: 2));
    expect(motion().value, still);
    await show(true);
    await tester.pump(const Duration(milliseconds: 350));
    expect(motion().isAnimating, isTrue);
    expect(client.requests, [1]);
    client.pending[1]!.complete([]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('connection failure offers retry and empty state', (tester) async {
    final client = _Client();
    await pump(tester, client);
    client.pending[1]!.completeError(PlatformException(code: 'unreachable', message: 'Check your connection.'));
    await tester.pumpAndSettle();
    expect(find.text('Check your connection.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    client.pending[1]!.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('No events for Football.'), findsOneWidget);
  });

  LiveChannel server(int id, {bool available = true, int site = 2001}) =>
    (id: id, sport: 1, eventId: 41, site: site, name: 'Server $id', available: available);

  Future<void> selectGame(WidgetTester tester, _Client client) async {
    client.pending[1]!.complete([event('Selected game')]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selected game'));
    await tester.pumpAndSettle();
  }

  for (final tv in [false, true]) {
    testWidgets('first available server starts once on ${tv ? 'TV' : 'phone'} and Back returns to events', (tester) async {
      final client = _Client()..channelRows = [server(1, available: false), server(3), server(2)];
      client.resolver = (_) async => (url: 'https://example.test/live.m3u8', headers: {'Referer': 'https://example.test/'});
      var launches = 0;
      await pump(tester, client, tv: tv, openPlayer: (context, title, source, resolve, {event, channel, client}) async {
        launches++;
        expect(channel!.id, 3);
        expect(event!.name, 'Selected game');
        expect(source.headers['Referer'], 'https://example.test/');
        await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const Scaffold(
          appBar: null, body: BackButton())));
      });
      await selectGame(tester, client);
      expect(launches, 1);
      expect(client.resolved.map((channel) => channel.id), [3]);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Selected game'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(client.stops, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('failed first server offers Retry and manual selection without automatic failover', (tester) async {
    final client = _Client()..channelRows = [server(1), server(2)];
    await pump(tester, client);
    await selectGame(tester, client);
    expect(client.resolved.map((channel) => channel.id), [1]);
    expect(find.text('This channel is unavailable.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(client.resolved.map((channel) => channel.id), [1, 1]);
    await tester.tap(find.text('Server 2'));
    await tester.pumpAndSettle();
    expect(client.resolved.map((channel) => channel.id), [1, 1, 2]);
    expect(client.stops, 3);
  });

  testWidgets('channel loading failure retries before selecting the first server', (tester) async {
    final client = _Client()..channelsError = PlatformException(code: 'unreachable', message: 'Could not load servers.');
    await pump(tester, client);
    await selectGame(tester, client);
    expect(find.text('Could not load servers.'), findsOneWidget);
    expect(client.resolved, isEmpty);
    client.channelsError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(client.resolved.map((channel) => channel.id), [1]);
  });

  for (final empty in [false, true]) {
    testWidgets('${empty ? 'empty' : 'all unavailable'} servers do not resolve and can refresh', (tester) async {
      final client = _Client()..channelRows = empty ? [] : [server(1, available: false)];
      await pump(tester, client);
      await selectGame(tester, client);
      expect(find.text(empty ? 'No channels are available for this event yet.'
        : 'No servers are available for this event yet.'), findsOneWidget);
      expect(client.resolved, isEmpty);
      client.channelRows = [server(2)];
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(client.resolved.map((channel) => channel.id), [2]);
    });
  }

  for (final resolving in [false, true]) {
    testWidgets('leaving during ${resolving ? 'resolution' : 'channel loading'} ignores late success', (tester) async {
      final pendingSource = Completer<LiveSource>();
      final client = _Client();
      if (resolving) {
        client.resolver = (_) => pendingSource.future;
      } else {
        client.pendingChannels = Completer<List<LiveChannel>>();
      }
      var launches = 0;
      await pump(tester, client, openPlayer: (context, title, source, resolve, {event, channel, client}) async { launches++; });
      client.pending[1]!.complete([event('Selected game')]);
      await tester.pumpAndSettle();
      final activate = tester.widget<FocusFrame>(find.ancestor(
        of: find.text('Selected game'), matching: find.byType(FocusFrame)).first).onActivate!;
      activate();
      activate();
      await tester.pumpAndSettle();
      expect(find.byType(LiveLoading), findsOneWidget);
      await tester.pageBack();
      // Complete before the outgoing route is disposed to cover the Back animation race.
      if (resolving) {
        pendingSource.complete((url: 'https://example.test/live.m3u8', headers: <String, String>{}));
      } else {
        client.pendingChannels!.complete([server(1)]);
      }
      await tester.pumpAndSettle();
      expect(launches, 0);
      expect(client.resolved.length, resolving ? 1 : 0);
      expect(client.stops, resolving ? 1 : 0);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final tv in [false, true]) {
    testWidgets('search filters games and leagues and clears on ${tv ? 'TV' : 'phone'}', (tester) async {
      final client = _Client();
      await pump(tester, client, tv: tv);
      client.pending[1]!.complete([
        event('Arsenal vs Chelsea'),
        event('Barcelona vs Madrid', league: 'La Liga'),
      ]);
      await tester.pumpAndSettle();
      final search = find.byType(TextField);
      await tester.enterText(search, '  mAdRiD  ');
      await tester.pumpAndSettle();
      expect(find.text('Arsenal vs Chelsea'), findsNothing);
      expect(find.text('Barcelona vs Madrid'), findsOneWidget);
      if (tv) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
      } else {
        await tester.tap(find.text('Barcelona vs Madrid'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Barcelona vs Madrid'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.enterText(search, 'PREMIER');
      await tester.pumpAndSettle();
      expect(find.text('Arsenal vs Chelsea'), findsOneWidget);
      expect(find.text('Barcelona vs Madrid'), findsNothing);
      await tester.enterText(search, 'missing');
      await tester.pumpAndSettle();
      expect(find.text('No games match your search.'), findsOneWidget);
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(find.text('Arsenal vs Chelsea'), findsOneWidget);
      expect(find.text('Barcelona vs Madrid'), findsOneWidget);
      await tester.enterText(search, 'Arsenal');
      await tester.pumpAndSettle();
      await tester.tap(byFlick('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('Barcelona vs Madrid'), findsOneWidget);
      expect(client.requests, [1]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('phone events fit at 1.3x text with long names', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final client = _Client();
    await pump(tester, client);
    client.pending[1]!.complete([event('A very long home team name against another very long away team name')]);
    await tester.pumpAndSettle();
    expect(find.textContaining('A very long home team'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV remote selects event and Back returns focus to the event', (tester) async {
    final client = _Client();
    await pump(tester, client, tv: true);
    client.pending[1]!.complete([event('Match on TV')]);
    await tester.pumpAndSettle();
    final row = find.ancestor(of: find.text('Match on TV'), matching: find.byType(FocusFrame)).first;
    tester.widget<FocusableActionDetector>(find.descendant(of: row, matching: find.byType(FocusableActionDetector)).first).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('English'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(tester.widget<FocusableActionDetector>(find.descendant(of: row, matching: find.byType(FocusableActionDetector)).first).focusNode!.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });
}

/// A FlickButton by its label; the kit adds a Tooltip only on desktop.
Finder byFlick(String label) => find.byWidgetPredicate((w) => w is FlickButton && w.label == label);
