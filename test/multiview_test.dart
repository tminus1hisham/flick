import 'dart:ui' show SemanticsAction;
import 'dart:async';

import 'package:flick/kit/focus.dart';
import 'package:flick/live.dart';
import 'package:flick/multiview.dart';
import 'package:flick/player_keys.dart';
import 'package:flick/screens/live_multiview.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

LiveEvent event(int id) => (id: id, sport: 1, name: 'Game $id', league: 'League', start: DateTime(2026), status: 100);
LiveChannel channel(int id, {bool available = true}) => (id: id, sport: 1, eventId: id, site: 1, name: 'Server $id', available: available);

class Client extends LiveClient {
  Client(this.id);
  final String id;
  int stops = 0, prepares = 0, commits = 0;
  bool fail = false;
  Completer<LiveSource>? pending;
  @override
  Future<List<LiveEvent>> events(int sport) async => [for (var i = 1; i <= 7; i++) event(i)];
  @override
  Future<List<LiveChannel>> channels(LiveEvent event) async => [channel(99, available: false), channel(event.id), channel(event.id + 10)];
  @override
  Future<LiveSource> prepare(LiveChannel channel) async {
    prepares++;
    if (fail) throw PlatformException(code: 'unavailable', message: 'Server failed');
    return pending?.future ?? Future.value((url: 'https://example.com/${channel.id}', headers: <String, String>{}));
  }
  @override
  Future<void> commit(LiveSource source) async { commits++; }
  @override
  Future<void> stop() async { stops++; }
}

class FakePlayer implements MultiviewPlayer {
  FakePlayer(this.id, this.log);
  final int id;
  final List<String> log;
  final errorController = StreamController<String>.broadcast(sync: true);
  final bufferController = StreamController<bool>.broadcast(sync: true);
  final completeController = StreamController<bool>.broadcast(sync: true);
  int opens = 0, closes = 0;
  double level = 0;
  final seeks = <Duration>[];
  @override
  final ValueNotifier<LiveSeekRange?> range = ValueNotifier(null);
  @override
  Duration position = Duration.zero;
  @override
  Future<void> seek(Duration to) async { seeks.add(to); }
  @override
  bool playing = false;
  @override
  Widget get video => SizedBox(key: ValueKey('video-$id'));
  @override
  Stream<String> get errors => errorController.stream;
  @override
  Stream<bool> get buffering => bufferController.stream;
  @override
  Stream<bool> get completed => completeController.stream;
  @override
  Future<void> open(LiveSource source, {required bool play}) async { opens++; playing = play; }
  @override
  Future<void> volume(double value) async { level = value; log.add('$id:$value'); }
  @override
  Future<void> play() async { playing = true; }
  @override
  Future<void> pause() async { playing = false; }
  @override
  Future<void> dispose() async {
    closes++;
    playing = false;
    await errorController.close(); await bufferController.close(); await completeController.close();
  }
}

class Fixture {
  final clients = <Client>[];
  final players = <FakePlayer>[];
  final log = <String>[];
  late final view = LiveMultiview(client: (id) { final c = Client(id); clients.add(c); return c; },
    player: () { final p = FakePlayer(players.length, log); players.add(p); return p; });
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  Future<void> activate(WidgetTester tester, Finder target) async {
    final hidden = tester.widgetList<AnimatedOpacity>(find.ancestor(of: target, matching: find.byType(AnimatedOpacity)))
      .any((widget) => widget.opacity == 0);
    if (hidden) {
      final cell = find.ancestor(of: target, matching: find.byWidgetPredicate((w) => w.key is ObjectKey && (w.key as ObjectKey).value is LiveTile)).first;
      await tester.tapAt(tester.getCenter(cell));
      await tester.pump();
    }
    await tester.ensureVisible(target);
    await tester.tap(target);
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    device.tv = false;
    debugDefaultTargetPlatformOverride = null;
    TestWidgetsFlutterBinding.ensureInitialized().handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  for (final desktop in [true, false]) {
    testWidgets('${desktop ? 'desktop keeps playing' : 'phone pauses'} when focus leaves Multiview', (tester) async {
      debugDefaultTargetPlatformOverride = desktop ? TargetPlatform.windows : TargetPlatform.android;
      final f = Fixture();
      f.view.add(event(1), 2); f.view.add(event(2), 2);
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: LiveMultiviewScreen(controller: f.view, managePriority: false)));
      await tester.pumpAndSettle();
      await f.view.tiles.last.toggle();
      final selected = f.view.selected;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(f.players.map((p) => p.playing), [desktop, false]);
      expect(f.view.selected, same(selected));
      expect(f.players.map((p) => p.level), [100, 0]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(f.players.map((p) => p.playing), [true, false]);
      expect(f.players.map((p) => p.opens), [1, 1]);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });
  }

  test('limits and grids follow available size and TV detection', () {
    expect(multiviewLimit(const Size(360, 640), tv: false), 2);
    expect(multiviewLimit(const Size(900, 500), tv: false), 2);
    expect(multiviewLimit(const Size(600, 960), tv: false), 4);
    expect(multiviewLimit(const Size(960, 540), tv: true), 6);
    expect(multiviewColumns(2, const Size(360, 560)), 1);
    expect(multiviewColumns(2, const Size(640, 300)), 2);
    expect(multiviewColumns(4, const Size(800, 600)), 2);
    expect(multiviewColumns(6, const Size(960, 480)), 3);
    expect(multiviewColumns(6, const Size(600, 960)), 2);
  });

  test('native bridge scopes ownership while default callers remain compatible', () async {
    const bridge = MethodChannel('flick/live');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call);
      if (call.method == 'prepare' || call.method == 'resolve') return {'url': 'https://example.com/live', 'headers': {}};
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(bridge, null));
    final scoped = LiveClient(session: 'multiview-1');
    final source = await scoped.prepare(channel(1));
    await scoped.commit(source); await scoped.cancelPrepared(); await scoped.stop();
    for (final call in calls) { expect((call.arguments as Map)['session'], 'multiview-1'); }
    await LiveClient().resolve(channel(1));
    expect((calls.last.arguments as Map).containsKey('session'), false);
  });

  test('deduplicates, respects capacity, and mutes before selecting audio', () async {
    final f = Fixture();
    f.view.add(event(1), 2); f.view.add(event(1), 2); f.view.add(event(2), 2); f.view.add(event(3), 2);
    await flush();
    expect(f.view.tiles.length, 2);
    expect(f.clients.map((c) => c.id).toSet().length, 2);
    expect(f.players.map((p) => p.opens), [1, 1]);
    f.log.clear();
    await f.view.select(f.view.tiles.last);
    expect(f.log, ['0:0.0', '1:100.0']);
    expect(f.players.map((p) => p.level), [0, 100]);
    await f.view.remove(f.view.tiles.last);
    expect(f.players.last.closes, 1);
    expect(f.players.first.level, 100);
    await f.view.close();
    expect(f.clients.map((c) => c.stops), [1, 1]);
  });

  test('resize retains audio selection then oldest streams without reopening', () async {
    final f = Fixture();
    for (var i = 1; i <= 6; i++) { f.view.add(event(i), 6); }
    await flush();
    await f.view.select(f.view.tiles[4]);
    f.view.resize(2);
    await flush();
    expect(f.view.tiles.map((t) => t.event.id), [1, 5]);
    expect(f.view.selected!.event.id, 5);
    expect(f.players.map((p) => p.opens), everyElement(1));
    expect(f.players.where((p) => p.closes == 1).length, 4);
    await f.view.close();
  });

  test('late resolution cannot commit or open after a tile is removed', () async {
    final f = Fixture();
    f.view.add(event(1), 2);
    f.clients.first.pending = Completer<LiveSource>();
    await flush();
    final removed = f.view.remove(f.view.tiles.first);
    f.clients.first.pending!.complete((url: 'https://example.com/late', headers: <String, String>{}));
    await removed;
    await flush();
    expect(f.clients.first.commits, 0);
    expect(f.players.first.opens, 0);
    expect(f.clients.first.stops, 1);
    await f.view.close();
  });

  test('failures, retry, server changes and lifecycle stay local to each tile', () async {
    final f = Fixture();
    f.view.add(event(1), 2); f.view.add(event(2), 2);
    await flush();
    final first = f.view.tiles.first, second = f.view.tiles.last;
    f.clients.first.fail = true;
    await first.start(first.channels.last);
    expect(first.error, 'Server failed');
    expect(second.error, null);
    expect(f.players.last.opens, 1);
    f.clients.first.fail = false;
    await first.start();
    expect(first.channel!.id, 11);
    await first.toggle();
    f.view.background(true); await flush();
    expect(f.players.every((p) => !p.playing), true);
    f.view.background(false); await flush();
    expect(f.players.first.playing, false);
    expect(f.players.last.playing, true);
    await first.live();
    expect(first.paused, false);
    expect(f.players.first.playing, true);
    f.players.first.completeController.add(true);
    expect(first.error, contains('stopped'));
    expect(second.error, null);
    await f.view.close();
  });

  test('resolution finishing in background stays paused until foreground', () async {
    final f = Fixture();
    f.view.add(event(1), 2);
    final pending = Completer<LiveSource>();
    f.clients.first.pending = pending;
    await flush();
    f.view.background(true);
    pending.complete((url: 'https://example.com/live', headers: <String, String>{}));
    await flush();
    expect(f.players.first.opens, 1);
    expect(f.players.first.playing, false);
    f.view.background(false);
    await flush();
    expect(f.players.first.playing, true);
    await f.view.close();
  });

  test('each tile seeks alone within its cached range and quick presses add up', () async {
    final f = Fixture();
    f.view.add(event(1), 2); f.view.add(event(2), 2);
    await flush();
    final first = f.view.tiles.first, second = f.view.tiles.last;
    await first.nudge(-10);
    expect(f.players.first.seeks, isEmpty, reason: 'no cached range yet');
    var rebuilds = 0;
    first.addListener(() => rebuilds++);
    f.players.first..position = const Duration(seconds: 100)
      ..range.value = (start: const Duration(seconds: 85), end: const Duration(seconds: 130));
    expect(first.seekable, true);
    expect(rebuilds, 1);
    f.players.first.range.value = (start: const Duration(seconds: 85), end: const Duration(seconds: 131));
    expect(rebuilds, 1, reason: 'cache growth alone does not rebuild the tile');
    await first.nudge(-10); await first.nudge(-10);
    await first.nudge(10); await first.nudge(10); await first.nudge(10); await first.nudge(10); await first.nudge(10);
    expect(f.players.first.seeks.map((d) => d.inSeconds), [90, 85, 95, 105, 115, 125, 131]);
    expect(f.players.last.seeks, isEmpty);
    expect(second.seekable, false);
    await f.view.close();
  });

  testWidgets('tile ±10 buttons enable with a cached range and seek only that tile', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final f = Fixture();
    f.view.add(event(1), 4); f.view.add(event(2), 4);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: LiveMultiviewScreen(controller: f.view, managePriority: false)));
    await tester.pumpAndSettle();
    final back = byFlick('Back 10 seconds in Game 2');
    expect(tester.widget<FlickButton>(back).onPressed, isNull);
    f.players.last..position = const Duration(seconds: 60)
      ..range.value = (start: Duration.zero, end: const Duration(seconds: 70));
    await tester.pump();
    await activate(tester, back); await tester.pump();
    await activate(tester, byFlick('Forward 10 seconds in Game 2')); await tester.pump();
    expect(f.players.last.seeks.map((d) => d.inSeconds), [50, 60]);
    expect(f.players.first.seeks, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('choose two games, watch, remove all and return to selection', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final f = Fixture();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: LiveMultiviewScreen(
      controller: f.view, client: Client('browse'), managePriority: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Game 1')); await tester.pump();
    await tester.tap(find.text('EPL')); await tester.pumpAndSettle();
    expect(find.text('No games match your filters.'), findsOneWidget);
    expect(find.text('Watch 1'), findsOneWidget);
    await tester.tap(find.text('All')); await tester.pumpAndSettle();
    expect(find.text('✓ Game 1'), findsOneWidget);
    await tester.tap(find.text('Game 2')); await tester.pump();
    expect(f.players, isEmpty);
    await tester.tap(find.text('Watch 2')); await tester.pumpAndSettle();
    expect(f.view.tiles.length, 2);
    expect(f.players.map((p) => p.opens), [1, 1]);
    await activate(tester, byFlick('Remove Game 1')); await tester.pumpAndSettle();
    await activate(tester, byFlick('Remove Game 2')); await tester.pumpAndSettle();
    expect(find.text('Choose 2–2 games'), findsOneWidget);
    expect(f.view.tiles, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('first touch reveals a tile without changing audio; accessibility focus reveals its controls', (tester) async {
    tester.view.physicalSize = const Size(800, 600); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = Fixture(); f.view.add(event(1), 4); f.view.add(event(2), 4);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: LiveMultiviewScreen(controller: f.view, managePriority: false)));
    await tester.pumpAndSettle();
    final second = find.byKey(ObjectKey(f.view.tiles.last));
    await tester.tapAt(tester.getCenter(second)); await tester.pump();
    expect(f.view.selected!.event.id, 1);
    await tester.tapAt(tester.getCenter(second)); await tester.pump();
    expect(f.view.selected!.event.id, 2);
    await tester.pump(const Duration(seconds: 4)); await tester.pumpAndSettle();
    final handle = tester.ensureSemantics();
    final servers = byFlick('Servers for Game 1');
    final node = tester.getSemantics(find.bySemanticsLabel('Servers for Game 1'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.didGainAccessibilityFocus), isTrue);
    node.owner!.performAction(node.id, SemanticsAction.didGainAccessibilityFocus);
    await tester.pumpAndSettle();
    final opacity = find.ancestor(of: servers, matching: find.byType(AnimatedOpacity)).first;
    expect(tester.widget<AnimatedOpacity>(opacity).opacity, 1);
    expect(f.view.selected!.event.id, 2);
    handle.dispose();
    await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
  });

  testWidgets('TV focus preserves audio until remote activation', (tester) async {
    device.tv = true;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final f = Fixture();
    f.view.add(event(1), 6); f.view.add(event(2), 6);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), shortcuts: tvShortcuts,
      home: LiveMultiviewScreen(controller: f.view, managePriority: false)));
    await tester.pumpAndSettle();
    final node = Focus.of(tester.element(find.byIcon(Icons.volume_off)));
    node.requestFocus(); await tester.pump();
    expect(f.view.selected!.event.id, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.select); await tester.pumpAndSettle();
    expect(f.view.selected!.event.id, 2);
    expect(f.players.map((p) => p.level), [0, 100]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final sample in [(const Size(360, 640), false, 2), (const Size(800, 1000), false, 4), (const Size(960, 540), true, 6)]) {
    testWidgets('servers cover only their tile with ${sample.$3} streams', (tester) async {
      device.tv = sample.$2;
      tester.view.physicalSize = sample.$1;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = Fixture();
      for (var i = 1; i <= sample.$3; i++) { f.view.add(event(i), sample.$3); }
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: sample.$2), shortcuts: sample.$2 ? tvShortcuts : null,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.3)), child: child!),
        home: LiveMultiviewScreen(controller: f.view, managePriority: false)));
      await tester.pumpAndSettle();
      final video = tester.element(find.byKey(const ValueKey('video-0')));
      final otherVideo = tester.getRect(find.byKey(const ValueKey('video-1')));
      final cell = tester.getRect(find.byKey(ObjectKey(f.view.tiles.first)));
      final serverFocus = Focus.of(tester.element(find.byIcon(Icons.dns_outlined).first));
      await activate(tester, byFlick('Servers for Game 1')); await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('servers-1-1'));
      final bounds = tester.getRect(panel);
      expect(cell.contains(bounds.topLeft), true);
      expect(cell.contains(bounds.bottomRight), true);
      expect(bounds.overlaps(otherVideo), false);
      expect(find.text('Multiview · ${sample.$3}/${sample.$3}'), findsOneWidget);
      expect(tester.element(find.byKey(const ValueKey('video-0'))), same(video));
      await activate(tester, byFlick('Listen to Game 2')); await tester.pumpAndSettle();
      expect(f.view.selected!.event.id, 2);
      expect(panel, findsOneWidget);
      await tester.ensureVisible(find.text('Server 11')); await tester.pump();
      await tester.tap(find.text('Server 11')); await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(f.view.tiles.first.channel!.id, 11);
      expect(f.players.first.opens, 2);
      expect(f.players.skip(1).map((p) => p.opens), everyElement(1));
      expect(serverFocus.hasFocus, true);
      await activate(tester, byFlick('Servers for Game 1')); await tester.pumpAndSettle();
      await tester.binding.handlePopRoute(); await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(f.view.tiles.length, sample.$3);
      expect(serverFocus.hasFocus, true);
      await activate(tester, byFlick('Servers for Game 1')); await tester.pumpAndSettle();
      await activate(tester, byFlick('Close servers for Game 1')); await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
    });
  }

  testWidgets('resizing away an open server tile removes its Back history', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final f = Fixture();
    for (var i = 1; i <= 4; i++) { f.view.add(event(i), 4); }
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: LiveMultiviewScreen(controller: f.view, managePriority: false)));
    await tester.pumpAndSettle();
    await activate(tester, byFlick('Servers for Game 4')); await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('servers-1-4')), findsOneWidget);
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    expect(f.view.tiles.length, 2);
    expect(find.text('Servers'), findsNothing);
    expect(ModalRoute.of(tester.element(find.byType(LiveMultiviewScreen)))!.willHandlePopInternally, false);
    expect(tester.takeException(), null);
    await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
  });

  for (final sample in [(const Size(360, 640), false, 2), (const Size(800, 1000), false, 4), (const Size(960, 540), true, 6)]) {
    testWidgets('${sample.$3} tiles fit with large text and survive rotation', (tester) async {
      device.tv = sample.$2;
      tester.view.physicalSize = sample.$1;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = Fixture();
      for (var i = 1; i <= sample.$3; i++) { f.view.add(event(i), sample.$3); }
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: sample.$2), shortcuts: sample.$2 ? tvShortcuts : null,
        builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
        home: LiveMultiviewScreen(controller: f.view, client: Client('browse'), managePriority: false)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-0')), findsOneWidget);
      expect(tester.takeException(), null);
      final firstVideo = tester.element(find.byKey(const ValueKey('video-0')));
      if (sample.$2) {
        final bounds = tester.getRect(find.byKey(ObjectKey(f.view.tiles.first)));
        expect(bounds.left, greaterThanOrEqualTo(FlickTv.insetH));
        expect(bounds.top, greaterThanOrEqualTo(FlickTv.insetV));
      }
      tester.view.physicalSize = Size(sample.$1.height, sample.$1.width);
      await tester.pumpAndSettle();
      expect(tester.element(find.byKey(const ValueKey('video-0'))), same(firstVideo));
      expect(f.players.map((p) => p.opens), everyElement(1));
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
}

/// A FlickButton by its label; the kit adds a Tooltip only on desktop.
Finder byFlick(String label) => find.byWidgetPredicate((w) => w is FlickButton && w.label == label);
