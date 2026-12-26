import 'package:flick/addons.dart';
import 'package:flick/data_saver.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/torrent_notice.dart';
import 'package:flick/state.dart';
import 'package:flick/stream_pick.dart';
import 'package:flick/stream_start.dart';
import 'package:flick/torrent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('flick/torrent');

void _metered(bool value) => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    .setMockMethodCallHandler(_channel, (call) async => call.method == 'metered' ? value : null);

AddonStream _direct(String url, String quality) => (
  name: 'Source\n$quality', title: 'Film', infoHash: null, fileIdx: null, url: url, externalUrl: null,
  trackers: const [], filename: 'film.mp4', headers: const {}, subtitles: const [], videoSize: 99, videoHash: 'h', bingeGroup: null,
);

final _addon = Addon({'id': 'org.test', 'name': 'Test', 'resources': const []}, 'https://example.invalid');

class _Addons extends Addons {
  _Addons(this.found);
  final List<AddonStream> found;
  @override
  List<Addon> streamSources(String type, String videoId) => [_addon];
  @override
  Future<List<AddonStream>> streams(Addon a, String type, String videoId) async => found;
}

StreamStarter _starter({AddonStream? first}) => StreamStarter(
  (title: 'Film', subtitle: null, logo: null, poster: null, type: 'movie', videoId: 'tt1', season: null, episode: null, scope: null, meta: null),
  first: first,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    dataSession.answered = false;
  });
  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));

  group('the setting', () {
    test('defaults to asking, and a bad saved value reads as the default', () async {
      expect(settings.meteredPlayback, MeteredPlayback.ask);
      SharedPreferences.setMockInitialValues({'meteredPlayback': 'nonsense'});
      await settings.load();
      expect(settings.meteredPlayback, MeteredPlayback.ask);
    });

    test('persists and reloads', () async {
      await settings.saveMeteredPlayback(MeteredPlayback.block);
      await settings.load();
      expect(settings.meteredPlayback, MeteredPlayback.block);
    });
  });

  group('dataPrompt', () {
    test('asks once, limits silently, and always stops at block', () {
      expect(dataPrompt(MeteredPlayback.ask, answered: false), DataPrompt.ask);
      expect(dataPrompt(MeteredPlayback.ask, answered: true), isNull);
      expect(dataPrompt(MeteredPlayback.limit, answered: false), isNull);
      expect(dataPrompt(MeteredPlayback.block, answered: true), DataPrompt.blocked);
    });

    test('only an unmetered network clears the answer', () {
      final session = DataSession()..answered = true;
      session.note(metered: true);
      expect(session.answered, isTrue);
      session.note(metered: false);
      expect(session.answered, isFalse);
    });
  });

  group('notices', () {
    test('a dismissed sheet never spends data, whichever button spends', () {
      for (final notice in [startNotice(DataPrompt.ask), startNotice(DataPrompt.blocked), handoffNotice, overLimitNotice('1080p')]) {
        expect(noticeGoes(notice, null), isFalse, reason: notice.title);
      }
    });

    test('the spending button is the right one in each', () {
      expect(noticeGoes(startNotice(DataPrompt.ask), true), isTrue);
      expect(noticeGoes(startNotice(DataPrompt.ask), false), isFalse);
      expect(noticeGoes(startNotice(DataPrompt.blocked), true), isFalse);
      expect(noticeGoes(startNotice(DataPrompt.blocked), false), isTrue);
      expect(noticeGoes(handoffNotice, true), isFalse);
      expect(noticeGoes(handoffNotice, false), isTrue);
    });

    test('a size appears only when known', () {
      expect(startNotice(DataPrompt.ask, size: '1.4 GB').body, 'This video is 1.4 GB.');
      expect(startNotice(DataPrompt.ask).body, 'Streaming can use several GB.');
      expect(overLimitNotice('1080p', size: '2.1 GB').body, 'The smallest one is 1080p, 2.1 GB.');
      expect(overLimitNotice('1080p').body, 'The smallest one is 1080p.');
    });
  });

  group('the counter', () {
    test('says what it measures', () {
      expect(dataUsedText(0), 'None yet');
      expect(dataUsedText((1 << 20) - 1), 'None yet');
      expect(dataUsedText(312 << 20), 'About 312 MB, all apps');
      expect(dataUsedText((3 << 30) ~/ 2), 'About 1.5 GB, all apps');
      expect(dataUsedSpoken(312 << 20), 'Mobile data this session, about 312 megabytes, all apps');
      expect(dataUsedSpoken(0), 'Mobile data this session, none yet');
    });
  });

  group('DataHandoff', () {
    DataHandoff handoff(List<bool> networks, void Function() fired, {MeteredPlayback mode = MeteredPlayback.ask}) {
      var i = 0;
      return DataHandoff(
        mode: () => mode,
        metered: () async => networks[i < networks.length ? i++ : networks.length - 1],
        onHandoff: () async => fired(),
      );
    }

    test('only the change from unmetered to metered counts', () async {
      var fired = 0;
      final watch = handoff([false, false, true, true, false, true], () => fired++);
      for (var i = 0; i < 2; i++) { await watch.check(); }
      expect(fired, 0);
      await watch.check();
      expect(fired, 1);
      await watch.check();
      expect(fired, 1);
      await watch.check();
      await watch.check();
      expect(fired, 2);
    });

    test('starting on metered passed the gate, so it says nothing', () async {
      var fired = 0;
      final watch = handoff([true, true], () => fired++);
      await watch.check();
      await watch.check();
      expect(fired, 0);
    });

    test('Ask first answered stays quiet until Wi-Fi clears the answer', () async {
      var fired = 0;
      final answered = handoff([true, false, true], () => fired++);
      dataSession.answered = true;
      await answered.check();
      expect(dataSession.answered, isTrue, reason: 'still on metered');
      await answered.check();
      expect(dataSession.answered, isFalse);
      await answered.check();
      expect(fired, 1);
    });

    test('720p or lower never interrupts; block always does', () async {
      var quiet = 0, loud = 0;
      final limit = handoff([false, true], () => quiet++, mode: MeteredPlayback.limit);
      final block = handoff([false, true], () => loud++, mode: MeteredPlayback.block);
      for (final w in [limit, block]) {
        await w.check();
        await w.check();
      }
      expect(quiet, 0);
      expect(loud, 1);
    });

    testWidgets('checks on its clock and stops when told', (tester) async {
      var checks = 0;
      final watch = DataHandoff(mode: () => MeteredPlayback.ask, onHandoff: () async {},
          metered: () async { checks++; return false; })..start();
      await tester.pump(const Duration(seconds: 11));
      expect(checks, 3);
      watch.stop();
      await tester.pump(const Duration(minutes: 1));
      expect(checks, 3);
    });

    test('a sheet still open is not stacked on', () async {
      var fired = 0;
      var i = 0;
      const nets = [false, true, false, true];
      late final DataHandoff watch;
      watch = DataHandoff(mode: () => MeteredPlayback.block, metered: () async => nets[i++], onHandoff: () async {
        fired++;
        await watch.check(); // Wi-Fi comes back while the sheet is up.
        await watch.check(); // And drops again.
      });
      await watch.check();
      await watch.check();
      expect(fired, 1);
    });
  });

  group('720p or lower in the starter', () {
    setUp(() async {
      await settings.saveMeteredPlayback(MeteredPlayback.limit);
    });

    test('automatic choice stays within the limit on metered', () async {
      _metered(true);
      addons = _Addons([_direct('https://x/big', '1080p'), _direct('https://x/small', '720p')]);
      final started = await _starter().start();
      expect(started?.url, 'https://x/small');
    });

    test('off metered the limit does not apply', () async {
      _metered(false);
      addons = _Addons([_direct('https://x/big', '1080p'), _direct('https://x/small', '720p')]);
      final started = await _starter().start();
      expect(started?.url, 'https://x/big');
    });

    test('a release the viewer tapped still wins', () async {
      _metered(true);
      addons = _Addons([_direct('https://x/small', '720p')]);
      final started = await _starter(first: _direct('https://x/big', '1080p')).start();
      expect(started?.url, 'https://x/big');
    });

    test('nothing within the limit asks, naming the smallest, and declining stops', () async {
      _metered(true);
      addons = _Addons([_direct('https://x/4k', '4K'), _direct('https://x/big', '1080p')]);
      final starter = _starter();
      AddonStream? asked;
      starter.confirmOverLimit = (s) async { asked = s; return false; };
      expect(await starter.start(), isNull);
      expect(starter.declined, isTrue);
      expect(asked?.url, 'https://x/big');
    });

    test('accepting plays the smallest, and the question is not asked again', () async {
      _metered(true);
      addons = _Addons([_direct('https://x/4k', '4K'), _direct('https://x/big', '1080p')]);
      final starter = _starter();
      var asks = 0;
      starter.confirmOverLimit = (_) async { asks++; return true; };
      expect((await starter.start())?.url, 'https://x/big');
      expect((await starter.start())?.url, 'https://x/4k');
      expect(asks, 1);
    });

    test('a switch after Wi-Fi drops honours the limit', () async {
      _metered(false);
      addons = _Addons([_direct('https://x/big', '1080p'), _direct('https://x/other', '1080p'), _direct('https://x/small', '720p')]);
      final starter = _starter();
      expect((await starter.start())?.url, 'https://x/big');
      _metered(true);
      expect((await starter.start())?.url, 'https://x/small');
    });

    test('an unknown quality counts as within the limit', () async {
      _metered(true);
      expect(dataCap(MeteredPlayback.limit)! >= qualityRank('Unknown'), isTrue);
    });
  });

  group('allowStreaming', () {
    Future<bool> run(WidgetTester tester, Future<void> Function() answer, {String? size}) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) { context = c; return const SizedBox(); })));
      final result = allowStreaming(context, size: size);
      await tester.pumpAndSettle();
      await answer();
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('unmetered goes straight on with no sheet', (tester) async {
      _metered(false);
      expect(await run(tester, () async => expect(find.text('Continue'), findsNothing)), isTrue);
    });

    testWidgets('a channel failure reads as unmetered', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (_) async => throw PlatformException(code: 'failed'));
      expect(await run(tester, () async => expect(find.text('Continue'), findsNothing)), isTrue);
    });

    testWidgets('Ask first shows the size, and Continue holds until an unmetered network', (tester) async {
      _metered(true);
      expect(await run(tester, () async {
        expect(find.text('This video is 1.4 GB.'), findsOneWidget);
        await tester.tap(find.text('Continue'));
      }, size: '1.4 GB'), isTrue);
      expect(dataSession.answered, isTrue);
      expect(await run(tester, () async => expect(find.text('Continue'), findsNothing)), isTrue);

      _metered(false);
      await networkMetered();
      expect(await run(tester, () async {}), isTrue);
      expect(dataSession.answered, isFalse);
    });

    testWidgets('Not now stops without remembering anything', (tester) async {
      _metered(true);
      expect(await run(tester, () => tester.tap(find.text('Not now'))), isFalse);
      expect(dataSession.answered, isFalse);
    });

    testWidgets('dismissing the sheet stops', (tester) async {
      _metered(true);
      expect(await run(tester, () async {
        await tester.tapAt(const Offset(10, 10));
      }), isFalse);
    });

    testWidgets("Don't stream's override covers one video", (tester) async {
      _metered(true);
      await settings.saveMeteredPlayback(MeteredPlayback.block);
      expect(await run(tester, () => tester.tap(find.text('Play this one'))), isTrue);
      expect(dataSession.answered, isFalse);
      expect(await run(tester, () async {
        expect(find.text('Streaming is off on mobile data'), findsOneWidget);
        await tester.tap(find.text('Not now'));
      }), isFalse);
    });

    testWidgets('720p or lower never asks', (tester) async {
      _metered(true);
      await settings.saveMeteredPlayback(MeteredPlayback.limit);
      expect(await run(tester, () async => expect(find.byType(NoticeSheet), findsNothing)), isTrue);
    });
  });

  group('NoticeSheet', () {
    for (final (name, size, tv) in [('phone', const Size(360, 640), false), ('landscape', const Size(640, 360), false), ('tv', const Size(960, 540), true)]) {
      testWidgets('fits at 1.3x text, with 48 dp targets, on $name', (tester) async {
        device.tv = tv;
        addTearDown(() => device.tv = false);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: const TextScaler.linear(1.3)),
          child: Scaffold(body: NoticeSheet.of(startNotice(DataPrompt.blocked))),
        )));
        await tester.pump();
        expect(tester.takeException(), isNull);
        for (final label in ['Not now', 'Play this one']) {
          final target = find.ancestor(of: find.text(label), matching: tv ? find.byType(TvActionButton) : find.byWidgetPredicate((w) => w is ButtonStyleButton));
          expect(tester.getSize(target.first).height, greaterThanOrEqualTo(48), reason: label);
        }
      });
    }

    testWidgets('the heading is announced only when the sheet asks for it', (tester) async {
      Semantics heading() => tester.widget<Semantics>(find.ancestor(of: find.text('Wi-Fi dropped'), matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.header == true)));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NoticeSheet.of(handoffNotice, announce: true))));
      expect(heading().properties.liveRegion, isTrue);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NoticeSheet.of(handoffNotice))));
      expect(heading().properties.liveRegion, isFalse);
    });
  });

  group('MobileDataRow', () {
    testWidgets('shows the amount, speaks a whole phrase, and refreshes', (tester) async {
      final handle = tester.ensureSemantics();
      var used = 312 << 20;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: MobileDataRow(read: () async => used))));
      await tester.pump();
      expect(find.text('About 312 MB, all apps'), findsOneWidget);
      expect(find.bySemanticsLabel('Mobile data this session, about 312 megabytes, all apps'), findsOneWidget);
      used = 400 << 20;
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('About 400 MB, all apps'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('hidden when Android cannot say', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: MobileDataRow(read: () async => null))));
      await tester.pump();
      expect(find.text('Mobile data this session'), findsNothing);
    });
  });
}
