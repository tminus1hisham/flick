import 'package:flick/kit/focus.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/player_toast.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/torrent.dart';
import 'package:flick/screens/torrent_notice.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/stall.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _size(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Widget _app(Widget child, Size size, {double text = 1, bool reduce = false}) => MaterialApp(
  theme: flickTheme(),
  builder: (context, navigator) => MediaQuery(
    data: MediaQuery.of(context).copyWith(size: size, textScaler: TextScaler.linear(text), disableAnimations: reduce),
    child: navigator!),
  home: Scaffold(body: child));

void main() {
  const phone = Size(360, 640), landscape = Size(640, 360), tv = Size(960, 540);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    device.tv = false;
  });
  tearDown(() => device.tv = false);

  group('PlayerToast', () {
    Widget layer({VoidCallback? onUnder, VoidCallback? onAction, String message = 'Skipped intro', String? action}) => Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onUnder)),
      Positioned.fill(child: PlayerToast(message: message, actionLabel: action, onAction: onAction)),
    ]);

    testWidgets('fits and keeps a 48 dp Undo at 1.3x on phone and landscape', (tester) async {
      for (final size in [phone, landscape]) {
        await _size(tester, size);
        var undos = 0;
        await tester.pumpWidget(_app(layer(action: 'Undo', onAction: () => undos++), size, text: 1.3));
        await tester.pumpAndSettle();
        final undo = find.widgetWithText(TextButton, 'Undo');
        expect(tester.getSize(undo).height, greaterThanOrEqualTo(FlickTokens.minTouchTarget));
        await tester.tap(undo);
        expect(undos, 1);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Undo is a 32 dp pill in a 48 dp target, so it barely changes the card', (tester) async {
      await _size(tester, phone);
      double card() => tester.getSize(find.descendant(of: find.byType(PlayerToast), matching: find.byType(DecoratedBox)).first).height;
      await tester.pumpWidget(_app(layer(), phone));
      await tester.pumpAndSettle();
      final plain = card();
      await tester.pumpWidget(_app(layer(action: 'Undo', onAction: () {}), phone));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.descendant(of: find.widgetWithText(TextButton, 'Undo'), matching: find.byType(Material))).height, 32);
      expect(card(), FlickTokens.minTouchTarget);
      expect(card() - plain, lessThanOrEqualTo(FlickTokens.grid * 3));
    });

    testWidgets('touches on the message reach the player controls', (tester) async {
      await _size(tester, phone);
      var under = 0;
      await tester.pumpWidget(_app(layer(onUnder: () => under++, action: 'Undo', onAction: () {}), phone));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.text('Skipped intro')));
      expect(under, 1);
    });

    testWidgets('never takes focus, on phone or TV', (tester) async {
      for (final isTv in [false, true]) {
        device.tv = isTv;
        final size = isTv ? tv : phone;
        await _size(tester, size);
        final before = FocusNode();
        addTearDown(before.dispose);
        await tester.pumpWidget(_app(Focus(focusNode: before, child: const SizedBox.expand()), size));
        before.requestFocus();
        await tester.pump();
        expect(before.hasFocus, isTrue);
        await tester.pumpWidget(_app(Stack(children: [
          Focus(focusNode: before, child: const SizedBox.expand()),
          Positioned.fill(child: layer(action: 'Undo', onAction: () {})),
        ]), size));
        before.requestFocus();
        await tester.pumpAndSettle();
        expect(before.hasFocus, isTrue);
        expect(find.byType(PlayerToast).evaluate().single.findAncestorWidgetOfExactType<Focus>(), isNotNull);
        expect(find.descendant(of: find.byType(PlayerToast), matching: find.byWidgetPredicate((w) => w is Focus && w.focusNode?.hasFocus == true)), findsNothing);
      }
    });

    testWidgets('TV shows the remote hint instead of a button', (tester) async {
      device.tv = true;
      await _size(tester, tv);
      await tester.pumpWidget(_app(layer(action: 'Undo', onAction: () {}), tv, text: 1.3));
      await tester.pumpAndSettle();
      expect(find.text('Press Up to undo'), findsOneWidget);
      expect(find.bySemanticsLabel('Skipped intro. Press Up to undo'), findsOneWidget);
      expect(find.bySemanticsLabel('Press Up to undo'), findsNothing, reason: 'said once, as part of the message');
      expect(find.byType(TextButton), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the loading panel never covers the toast on a landscape phone', (tester) async {
      for (final text in [1.0, 1.3]) {
        await _size(tester, landscape);
        await tester.pumpWidget(_app(Stack(children: [
          Positioned.fill(child: layer(action: 'Undo', onAction: () {})),
          const Positioned.fill(child: BufferingPanel(view: (phase: BufferPhase.stalled, progress: null), title: 'The Kid', waiting: true)),
        ]), landscape, text: text));
        await tester.pump(const Duration(seconds: 1));
        final panel = tester.getRect(find.ancestor(of: find.byType(ArtworkProgress), matching: find.byType(AnimatedOpacity)).first);
        expect(tester.getBottomLeft(find.widgetWithText(TextButton, 'Undo')).dy, lessThanOrEqualTo(panel.top), reason: 'text $text');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('the marker grows with the text it marks', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(), phone, text: 1.3));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SlashMarker)).height, closeTo(FlickTv.slashHeight * 1.3, 0.01));
    });

    testWidgets('a new message replaces the old one at once; clearing fades it out', (tester) async {
      await _size(tester, phone);
      Widget toast(String? message) => _app(PlayerToastLayer(message: message), phone);
      await tester.pumpWidget(toast('Skipped intro'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(toast('Switched to 720p'));
      await tester.pump();
      expect(find.text('Skipped intro'), findsNothing);
      expect(find.text('Switched to 720p'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pumpWidget(toast(null));
      await tester.pump();
      expect(find.text('Switched to 720p'), findsOneWidget, reason: 'fading out');
      await tester.pumpAndSettle();
      expect(find.text('Switched to 720p'), findsNothing);
    });

    test('the TV hint is only offered when Up would undo', () {
      expect(tvUndoOpen(panel: false, modal: false, upNext: false, failed: false), isTrue);
      expect(tvUndoOpen(panel: true, modal: false, upNext: false, failed: false), isFalse);
      expect(tvUndoOpen(panel: false, modal: true, upNext: false, failed: false), isFalse);
      expect(tvUndoOpen(panel: false, modal: false, upNext: true, failed: false), isFalse);
      expect(tvUndoOpen(panel: false, modal: false, upNext: false, failed: true), isFalse);
    });

    testWidgets('a plain message has no action or hint', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(message: 'Switched to 720p'), phone));
      await tester.pumpAndSettle();
      expect(find.text('Switched to 720p'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
      expect(find.text('Press Up to undo'), findsNothing);
    });

    testWidgets('announced through a live region, with a labelled action', (tester) async {
      final semantics = tester.ensureSemantics();
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(action: 'Undo', onAction: () {}), phone));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.bySemanticsLabel('Skipped intro')).flagsCollection.isLiveRegion, isTrue);
      expect(find.bySemanticsLabel('Undo'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('reduced motion has no offset and no delay', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(), phone, reduce: true));
      await tester.pump();
      final opacity = tester.widget<Opacity>(find.ancestor(of: find.text('Skipped intro'), matching: find.byType(Opacity)).first);
      expect(opacity.opacity, 1);
      final transform = tester.widget<Transform>(find.ancestor(of: find.text('Skipped intro'), matching: find.byType(Transform)).first);
      expect(transform.transform.getTranslation().y, 0);
    });

    testWidgets('a long message wraps to two lines without overflowing', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(message: 'A very long message ' * 8, action: 'Undo', onAction: () {}), phone, text: 1.3));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('torrent notice', () {
    Future<List<bool>> open(WidgetTester tester, {Size size = phone, double text = 1}) async {
      await _size(tester, size);
      final answers = <bool>[];
      await tester.pumpWidget(_app(Builder(builder: (context) => TextButton(
        onPressed: () async => answers.add(await confirmTorrents(context)), child: const Text('play'))), size, text: text));
      await tester.tap(find.text('play'));
      await tester.pump();
      await tester.pumpAndSettle();
      return answers;
    }

    const heading = 'Before your first torrent';

    testWidgets('says plainly what happens, at 1.3x on phone, landscape and TV', (tester) async {
      for (final (size, isTv) in [(phone, false), (landscape, false), (tv, true)]) {
        device.tv = isTv;
        final answers = await open(tester, size: size, text: 1.3);
        expect(find.text(heading), findsOneWidget);
        expect(find.textContaining('share your IP address'), findsOneWidget);
        expect(find.textContaining('upload parts of the video'), findsOneWidget);
        expect(find.textContaining('A VPN hides your IP'), findsOneWidget);
        expect(find.text('Shown once.'), findsNothing, reason: 'Cancel asks again, so it would be untrue');
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(answers, [false]);
      }
    });

    testWidgets('on a landscape phone both buttons fit without scrolling', (tester) async {
      await open(tester, size: landscape);
      for (final label in ['Continue', 'Cancel']) {
        expect(tester.getBottomRight(find.text(label)).dy, lessThan(landscape.height));
      }
    });

    testWidgets('Continue is remembered: it shows once', (tester) async {
      final answers = await open(tester);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(answers, [true]);
      expect(settings.torrentNoticeSeen, isTrue);
      await tester.tap(find.text('play'));
      await tester.pumpAndSettle();
      expect(find.text(heading), findsNothing);
      expect(answers, [true, true]);
    });

    testWidgets('Cancel and dismissal do not count as accepting', (tester) async {
      final answers = await open(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(settings.torrentNoticeSeen, isFalse);
      await tester.tap(find.text('play'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text(heading), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(answers, [false, false]);
      expect(settings.torrentNoticeSeen, isFalse);
    });

    testWidgets('on TV, Continue takes focus and Select accepts', (tester) async {
      device.tv = true;
      final answers = await open(tester, size: tv);
      for (final button in tester.widgetList<TvActionButton>(find.byType(TvActionButton))) {
        expect(tester.getSize(find.byWidget(button)).height, greaterThanOrEqualTo(FlickTokens.minTouchTarget));
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(answers, [true]);
    });

    testWidgets('a magnet or download never connects before the notice is accepted', (tester) async {
      const channel = MethodChannel('flick/torrent');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await _size(tester, phone);
      await tester.pumpWidget(_app(Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TorrentScreen('magnet:?xt=urn:btih:abc'))),
        child: const Text('open'))), phone));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text(heading), findsOneWidget);
      expect(calls, isNot(contains('add')));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('add')));
      expect(find.text('open'), findsOneWidget, reason: 'Cancel leaves the start page');
    });
  });

  group('Settings', () {
    testWidgets('Skip intros and recaps is on by default and saves, with attribution', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(const SettingsScreen(), phone, text: 1.3));
      await tester.pumpAndSettle();
      expect(settings.skipSegments, isTrue);
      expect(find.textContaining('Skip intros and recaps: On'), findsOneWidget);
      expect(find.textContaining('IntroDB'), findsOneWidget);
      await tester.ensureVisible(find.textContaining('Skip intros and recaps: On'));
      await tester.tap(find.textContaining('Skip intros and recaps: On'));
      await tester.pumpAndSettle();
      expect(settings.skipSegments, isFalse);
      expect(find.textContaining('Skip intros and recaps: Off'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
