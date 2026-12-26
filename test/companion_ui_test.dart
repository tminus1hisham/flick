import 'dart:io';
import 'dart:ui' as ui;
import 'package:flick/kit/notice.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/companion.dart';
import 'package:flick/addons.dart';
import 'package:flick/history.dart';
import 'package:flick/playback.dart';
import 'package:flick/screens/companion.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Companion extends Companion {
  final commands = <String>[];
  final arguments = <Map<String, dynamic>>[];
  final sessions = <String?>[];
  bool fail = false, receiving = false;
  final confirmations = <bool>[];
  @override
  bool get ready => true;
  @override
  bool get enabled => receiving;
  @override
  String get deviceName => 'Living Room TV';
  @override
  Future<void> discover() async {}
  @override
  Future<void> stopDiscovery() async {}
  @override
  Future<void> enable(bool value) async { receiving = value; notifyListeners(); }
  @override
  Future<void> confirmPairing(bool accept) async { confirmations.add(accept); pairing = null; notifyListeners(); }
  @override
  Future<Map<String, dynamic>> send(String action, {Map<String, dynamic> args = const {}, String? session}) async {
    commands.add(action);
    arguments.add(args);
    sessions.add(session);
    if (fail) throw const CompanionException('Screen unavailable.');
    return {'request': 'request-1'};
  }
  void state(Map<String, dynamic> value) { current = value; notifyListeners(); }
}

const Playback film = (scope: null, title: 'The Kid', subtitle: null, logo: null, poster: null,
  type: 'movie', videoId: 'tt0012349', season: null, episode: null, meta: null);

class _TitleAddons extends Addons {
  _TitleAddons(this.type);
  final String type;
  @override
  Future<Meta> meta(String type, String id) async => (id: id, type: type, name: 'The Kid', poster: null,
    background: null, logo: null, scope: null, description: null, releaseInfo: null, runtime: null,
    imdbRating: null, credits: null, genres: <String>[], trailers: <Trailer>[], videos: type == 'series' ? <Video>[
      (id: '$id:1:1', title: 'First episode', season: 1, episode: 1, released: null, thumbnail: null, imdb: null),
    ] : <Video>[]);
  @override
  List<Addon> streamSources(String type, String videoId) => [];
}


/// FlickButton shows its Tooltip only on desktop; elsewhere the tooltip text is a property.
Finder _tip(String tip) => find.byWidgetPredicate((w) => w is FlickButton && w.tooltip == tip);

void main() {
  late Companion original;
  late ViewingHistory originalHistory;
  late _Companion fake;
  setUp(() async {
    original = companion; companion = fake = _Companion();
    originalHistory = history; history = ViewingHistory();
    SharedPreferences.setMockInitialValues({}); await history.load();
  });
  tearDown(() async { await fake.close(); companion = original; history = originalHistory; device.tv = false; });

  Future<GlobalKey> app(WidgetTester tester, {double scale = 1, bool tv = false, Widget? home}) async {
    device.tv = tv;
    tester.view.physicalSize = tv ? const Size(960, 540) : const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final boundary = GlobalKey();
    final navigator = GlobalKey<NavigatorState>();
    if (const bool.fromEnvironment('EXPORT_COMPANION')) {
      await tester.runAsync(() async {
        final loader = FontLoader('Manrope');
        for (final weight in [400, 500, 600, 700, 800]) { loader.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf')); }
        await loader.load();
        await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
        final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter';
        await (FontLoader('MaterialIcons')..addFont(File('$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
          .readAsBytes().then((bytes) => ByteData.sublistView(bytes)))).load();
      });
    }
    await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(theme: flickTheme(tv: tv),
      navigatorKey: navigator,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: CompanionReceiverPrompts(navigatorKey: navigator, child: child!)),
      home: home ?? const Scaffold(body: CompanionButton(), bottomNavigationBar: CompanionStrip()))));
    return boundary;
  }

  Future<void> export(WidgetTester tester, GlobalKey key, String name) async {
    if (!const bool.fromEnvironment('EXPORT_COMPANION')) return;
    await tester.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/companion-visual/$name.png'); await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List()); image.dispose();
    });
  }

  testWidgets('small phone sheet has an empty state, labelled address and inline validation', (tester) async {
    final key = await app(tester, scale: 1.3);
    await tester.tap(_tip('Play on a screen')); await tester.pumpAndSettle();
    expect(find.textContaining('No screens found.'), findsOneWidget);
    await export(tester, key, 'phone-empty-1.3x');
    await tester.tap(find.text('Enter local address')); await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'invalid');
    await tester.ensureVisible(find.text('Connect'));
    await tester.tap(find.text('Connect')); await tester.pumpAndSettle();
    expect(find.textContaining('Enter the local address and port'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expanded controls separate pause, stop and disconnect at larger text', (tester) async {
    fake.connected = true;
    fake.state({'session': 's1', 'title': 'The Kid', 'canControl': true, 'playing': true,
      'canSeek': true, 'position': 20000, 'duration': 3600000, 'volume': 50,
      'audio': [{'id': 'a0', 'label': 'Hindi', 'selected': true}, {'id': 'a1', 'label': 'English', 'selected': false}],
      'captions': [{'id': 'off', 'label': 'Off', 'selected': true},
        for (var i = 0; i < 80; i++) {'id': '$i', 'label': 'English · File $i', 'selected': false}]});
    final key = await app(tester, scale: 1.3);
    await tester.tap(find.textContaining('Living Room TV ·')); await tester.pumpAndSettle();
    await export(tester, key, 'phone-controls-1.3x');
    await tester.tap(_tip('Pause on screen').last); await tester.pumpAndSettle();
    expect(fake.commands, ['pause']);
    expect(find.text('Stop playback').hitTestable(), findsOneWidget);
    expect(find.text('English · File 0'), findsNothing);
    await tester.ensureVisible(find.text('Subtitles · Off'));
    await tester.tap(find.text('Subtitles · Off')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('English · File 79'));
    await tester.tap(find.text('English · File 79')); await tester.pumpAndSettle();
    expect(fake.commands.last, 'subtitle');
    expect(fake.arguments.last, {'id': '79'});
    expect(fake.sessions.last, 's1');
    await tester.ensureVisible(find.text('Audio · Hindi'));
    await tester.tap(find.text('Audio · Hindi')); await tester.pumpAndSettle();
    await tester.tap(find.text('English')); await tester.pumpAndSettle();
    expect(fake.commands.last, 'audio');
    expect(fake.arguments.last, {'id': 'a1'});
    expect(find.text('English · File 0'), findsNothing);
    await tester.tap(find.text('Stop playback')); await tester.pumpAndSettle();
    expect(fake.commands.last, 'stop');
    await tester.tap(find.text('Disconnect')); await tester.pumpAndSettle();
    expect(fake.connected, isFalse);
    expect(fake.commands.where((c) => c == 'stop').length, 1);
    expect(tester.takeException(), isNull);
  });

  for (final inSheet in [false, true]) {
    testWidgets('a failed remote command shows one notice without overflow at 360 dp (${inSheet ? 'sheet' : 'strip'})', (tester) async {
      fake.connected = true;
      fake.state({'session': 's1', 'title': 'The Kid', 'canControl': true, 'playing': true,
        'canSeek': true, 'canNext': true, 'position': 20000, 'duration': 3600000, 'volume': 50});
      await app(tester);
      if (inSheet) { await tester.tap(find.textContaining('Living Room TV ·')); await tester.pumpAndSettle(); }
      fake.fail = true;
      await tester.tap(_tip('Pause on screen').last); await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(FlickNotice), findsOneWidget);
      expect(find.text('Could not pause on screen.'), findsOneWidget);
      fake.fail = false;
      await tester.tap(_tip('Pause on screen').last); await tester.pumpAndSettle();
      expect(find.byType(FlickNotice), findsNothing);
    });
  }

  testWidgets('handoff pauses only after matching receiver progress; failure leaves phone playing', (tester) async {
    fake.connected = true;
    var paused = false;
    Object? failure;
    await app(tester, home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () { sendCompanionPlayback(context, film, const Duration(seconds: 20), pause: () async { paused = true; })
        .catchError((Object e) { failure = e; }); }, child: const Text('Move')))));
    await tester.tap(find.text('Move')); await tester.pump();
    expect(paused, isFalse);
    fake.state({'startRequest': 'another-request', 'advancing': true}); await tester.pump();
    expect(paused, isFalse);
    fake.state({'startRequest': 'request-1', 'advancing': true}); await tester.pump();
    expect(paused, isTrue);
    expect(failure, isNull);
    fake.state({}); paused = false; fake.fail = true;
    await tester.tap(find.text('Move')); await tester.pump();
    expect(paused, isFalse);
    expect(failure, isA<CompanionException>());
  });

  for (final type in ['movie', 'series']) {
    testWidgets('$type title casts directly to the paired screen without phone sources', (tester) async {
      final originalAddons = addons;
      addons = _TitleAddons(type);
      addTearDown(() => addons = originalAddons);
      fake.connected = true;
      final id = type == 'movie' ? 'tt0012349' : 'tt0012349:1:1';
      await history.save(WatchProgress(type: type, videoId: id, title: 'The Kid',
        position: const Duration(seconds: 42), duration: const Duration(hours: 1)));
      final key = await app(tester, scale: 1.3, home: TitleScreen((id: 'tt0012349', type: type,
        name: 'The Kid', poster: null, releaseInfo: null, scope: null)));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.cast_connected).hitTestable(), findsOneWidget);
      await export(tester, key, 'title-$type-cast-1.3x');
      await tester.tap(find.byIcon(Icons.cast_connected)); await tester.pumpAndSettle();
      await export(tester, key, 'title-$type-send-1.3x');
      await tester.tap(find.text('Play on Living Room TV')); await tester.pumpAndSettle();
      expect(fake.commands, ['start']);
      expect(fake.arguments.single['type'], type);
      expect(fake.arguments.single['videoId'], type == 'movie' ? 'tt0012349' : 'tt0012349:1:1');
      expect(fake.arguments.single['position'], 42000);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('receiver defaults off and uses the house focus controls', (tester) async {
    final key = await app(tester, tv: true, scale: 1.3, home: const CompanionSettingsScreen());
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    await tester.tap(find.text('Allow phone control')); await tester.pumpAndSettle();
    expect(fake.enabled, isTrue);
    expect(find.text('Pair a phone'), findsOneWidget);
    await export(tester, key, 'receiver-settings-1.3x');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an incoming pairing opens a receiver prompt and Cancel never approves', (tester) async {
    await app(tester, tv: true, home: const Scaffold(body: Text('Receiver')));
    await tester.pumpAndSettle();
    fake.pairing = (code: '1234 ABCD 5678', name: 'Phone', approved: false);
    fake.state({});
    await tester.pumpAndSettle();
    expect(find.text('Pair Phone?'), findsOneWidget);
    expect(find.textContaining('1234 ABCD 5678'), findsOneWidget);
    expect(fake.confirmations, isEmpty);
    await tester.tap(find.text('Cancel')); await tester.pumpAndSettle();
    expect(fake.confirmations, [false]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an explicit external-service link retains local behavior while connected', (tester) async {
    fake.connected = true;
    String? opened;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flick/torrent'), (call) async {
        if (call.method == 'openExternal') opened = (call.arguments as Map)['url'] as String;
        return null;
      });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('flick/torrent'), null));
    final stream = (name: null, title: null, infoHash: null, fileIdx: null, url: null,
      externalUrl: 'https://example.test/watch', trackers: <String>[], filename: null,
      headers: <String, String>{}, subtitles: const <Never>[], videoSize: null, videoHash: null, bingeGroup: null);
    await app(tester, home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => play(context, stream, film), child: const Text('External service')))));
    await tester.tap(find.text('External service')); await tester.pump();
    expect(opened, 'https://example.test/watch');
    expect(fake.commands, isEmpty);
  });
}
