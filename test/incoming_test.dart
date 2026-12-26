import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flick/addons.dart';
import 'package:flick/incoming.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/screens/incoming.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';

const _hash = '0123456789abcdef0123456789abcdef01234567';
const _magnet = 'magnet:?xt=urn:btih:$_hash&dn=Some+Film';

class _Addons extends Addons {
  _Addons(this.failures);
  final List<AddonException> failures;
  final calls = <String>[];

  @override
  Future<Addon> add(String input) async {
    calls.add(input);
    if (failures.isNotEmpty) throw failures.removeAt(0);
    return Addon({'id': 'north', 'name': 'Northstar'}, 'https://h.example');
  }
}

void main() {
  group('classifyIncoming', () {
    test('magnets', () {
      final l = classifyIncoming(_magnet);
      expect((l.kind, l.value), (IncomingKind.torrent, _magnet));
      expect(classifyIncoming('magnet:?dn=x').kind, IncomingKind.unsupported);
    });

    test('shared text with words around a link', () {
      expect(classifyIncoming('Watch this (https://h.example/v.mp4). Great!').value, 'https://h.example/v.mp4');
      expect(classifyIncoming('grab $_magnet now').kind, IncomingKind.torrent);
      expect(classifyIncoming('see https://a.example/1 and https://b.example/2').value, 'https://a.example/1');
    });

    test('text with no link, and empty input', () {
      expect(classifyIncoming('hello there, no link').kind, IncomingKind.unsupported);
      expect(classifyIncoming('').kind, IncomingKind.unsupported);
      expect(classifyIncoming('   ').kind, IncomingKind.unsupported);
    });

    test('http and https are video links', () {
      expect(classifyIncoming('https://h.example/a/film.mkv').kind, IncomingKind.video);
      expect(classifyIncoming('http://h.example/film').kind, IncomingKind.video);
      expect(classifyIncoming('https://').kind, IncomingKind.unsupported);
    });

    test('other schemes are unsupported', () {
      for (final s in [
        'javascript:alert(1)',
        'intent://x#Intent;S.browser_fallback_url=https://evil.example;end',
        'file:///sdcard/a.mp4',
        'ftp://h.example/a.mp4',
        'content://media/1',
      ]) {
        expect(classifyIncoming(s).kind, IncomingKind.unsupported, reason: s);
      }
    });

    test('a .torrent URL is unsupported and says to open the file', () {
      final l = classifyIncoming('https://h.example/x.TORRENT');
      expect(l.kind, IncomingKind.unsupported);
      expect(l.message, contains('.torrent file'));
    });

    test('stremio:// is an addon at https', () {
      final l = classifyIncoming('stremio://h.example/path/manifest.json?a=1');
      expect((l.kind, l.value), (IncomingKind.addon, 'https://h.example/path/manifest.json?a=1'));
    });
  });

  group('stremioToHttps', () {
    test('maps host, path and query', () {
      expect(stremioToHttps('stremio://h.example'), 'https://h.example');
      expect(stremioToHttps('stremio://h.example/'), 'https://h.example/');
      expect(stremioToHttps('stremio://h.example/a/b?x=1&y=2'), 'https://h.example/a/b?x=1&y=2');
      expect(stremioToHttps('STREMIO://h.example/m.json'), 'https://h.example/m.json');
    });

    test('never anything but https', () {
      expect(stremioToHttps('stremio:///nohost'), isNull);
      expect(stremioToHttps('stremio://http://evil.example'), isNull);
      expect(stremioToHttps('http://h.example'), isNull);
      expect(stremioToHttps('https://h.example'), isNull);
      for (final s in ['stremio://h.example', 'stremio://h.example/p?q=1', 'stremio://h.example:8080/m.json']) {
        expect(stremioToHttps(s)!.startsWith('https://'), isTrue, reason: s);
      }
    });
  });

  group('sheet', () {
    late _Addons fake;
    late List<IncomingLink> opened;

    setUp(() {
      fake = _Addons([]);
      addons = fake;
      opened = [];
    });
    tearDown(() => device.tv = false);

    Future<void> pumpSheet(WidgetTester tester, IncomingLink link,
        {bool tv = false, double scale = 1, Size size = const Size(360, 640)}) async {
      device.tv = tv;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: flickTheme(tv: tv),
        shortcuts: tv ? tvShortcuts : null,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => showIncoming(context, link, open: (_, l) => opened.add(l)),
                child: const Text('go'))),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    final addon = IncomingLink(IncomingKind.addon, 'https://h.example/manifest.json');
    final torrent = IncomingLink(IncomingKind.torrent, _magnet);
    final video = IncomingLink(IncomingKind.video, 'https://h.example/film.mp4');

    testWidgets('nothing is called before a button press', (tester) async {
      for (final link in [addon, torrent, video]) {
        await pumpSheet(tester, link);
        expect(find.text(link.value), findsOneWidget);
        expect(fake.calls, isEmpty);
        expect(opened, isEmpty);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('Cancel calls nothing, and so does dismissing', (tester) async {
      await pumpSheet(tester, addon);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Add this source?'), findsNothing);
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      expect(opened, isEmpty);
    });

    testWidgets('Open and Play hand the link over after the press', (tester) async {
      await pumpSheet(tester, torrent);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(opened, [torrent]);
      await pumpSheet(tester, video);
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(opened, [torrent, video]);
    });

    testWidgets('Add failure stays inline with Retry, and Retry works', (tester) async {
      fake.failures.add(AddonException(AddonError.unreachable));
      await pumpSheet(tester, addon);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.textContaining("Couldn't reach it"), findsOneWidget);
      expect(find.text('Add this source?'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(fake.calls, [addon.value, addon.value]);
      expect(find.text('Source added'), findsOneWidget);
      expect(find.text('Northstar'), findsOneWidget);
    });

    testWidgets('unsupported shows its message and only Close', (tester) async {
      await pumpSheet(tester, const IncomingLink.unsupported('Nope.'));
      expect(find.text('Nope.'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is FlickButton && w.kind == FlickButtonKind.primary), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Nope.'), findsNothing);
    });

    testWidgets('TV starts focus on Cancel; Select there opens nothing', (tester) async {
      await pumpSheet(tester, torrent, tv: true);
      expect(Focus.of(tester.element(find.text('Cancel'))).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('Open this torrent?'), findsNothing);
    });

    testWidgets('a long URL wraps in full at 1.3x text on 640x360', (tester) async {
      final long = IncomingLink(IncomingKind.video, 'https://h.example/${'segment-of-a-long-path/' * 12}film.mp4?token=${'a1b2c3d4' * 20}');
      await pumpSheet(tester, long, scale: 1.3, size: const Size(640, 360));
      expect(tester.takeException(), isNull);
      expect(find.text(long.value), findsOneWidget);
      await tester.ensureVisible(find.text('Play'));
      expect(tester.takeException(), isNull);
    });
  });

  group('listener', () {
    const channel = MethodChannel('flick/incoming');
    late List<Map<String, String>> pending;
    late List<IncomingLink> opened;

    setUp(() {
      pending = [];
      opened = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'take' || pending.isEmpty) return null;
        return pending.removeAt(0);
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    Future<void> arrive(WidgetTester tester) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flick/incoming', const StandardMethodCodec().encodeMethodCall(const MethodCall('arrived')), (_) {});

    testWidgets('a cold-start link shows over home; a second waits and shows after the first closes', (tester) async {
      pending.add({'link': _magnet});
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: key,
        theme: flickTheme(tv: false),
        builder: (_, child) => IncomingListener(navigatorKey: key, open: (_, l) => opened.add(l), child: child!),
        home: const Scaffold(body: Text('home')),
      ));
      expect(find.text('Open this torrent?'), findsNothing);
      await tester.pump(FlickTokens.introDuration + const Duration(milliseconds: 100)); // the splash hands over first
      await tester.pumpAndSettle();
      expect(find.text('Open this torrent?'), findsOneWidget);
      expect(find.text('home'), findsOneWidget);

      pending.add({'link': 'https://h.example/a.mp4'});
      await arrive(tester);
      await tester.pumpAndSettle();
      expect(find.text('Open this torrent?'), findsOneWidget);
      expect(find.text('Play this link?'), findsNothing);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Play this link?'), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(opened.single.value, 'https://h.example/a.mp4');
    });
  });
}
