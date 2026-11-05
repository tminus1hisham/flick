import 'package:flick/kit/focus.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/player_toast.dart';
import 'package:flick/screens/settings.dart';
import 'package:flick/screens/skip_button.dart';
import 'package:flick/screens/torrent.dart';
import 'package:flick/screens/torrent_notice.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/stall.dart';
import 'package:flick/skip.dart';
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
    Widget layer({VoidCallback? onUnder, String message = 'Switched to 720p'}) => Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onUnder)),
      Positioned.fill(child: PlayerToast(message: message)),
    ]);

    testWidgets('touches on the message reach the player controls', (tester) async {
      await _size(tester, phone);
      var under = 0;
      await tester.pumpWidget(_app(layer(onUnder: () => under++), phone));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.text('Switched to 720p')));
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
          Positioned.fill(child: layer()),
        ]), size));
        before.requestFocus();
        await tester.pumpAndSettle();
        expect(before.hasFocus, isTrue);
        expect(find.byType(PlayerToast).evaluate().single.findAncestorWidgetOfExactType<Focus>(), isNotNull);
        expect(find.descendant(of: find.byType(PlayerToast), matching: find.byWidgetPredicate((w) => w is Focus && w.focusNode?.hasFocus == true)), findsNothing);
      }
    });

    testWidgets('the loading panel never covers the toast on a landscape phone', (tester) async {
      for (final text in [1.0, 1.3]) {
        await _size(tester, landscape);
        await tester.pumpWidget(_app(Stack(children: [
          Positioned.fill(child: layer()),
          const Positioned.fill(child: BufferingPanel(view: (phase: BufferPhase.stalled, progress: null), title: 'The Kid', waiting: true)),
        ]), landscape, text: text));
        await tester.pump(const Duration(seconds: 1));
        final panel = tester.getRect(find.ancestor(of: find.byType(ArtworkProgress), matching: find.byType(AnimatedOpacity)).first);
        expect(tester.getBottomLeft(find.text('Switched to 720p')).dy, lessThanOrEqualTo(panel.top), reason: 'text $text');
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
      await tester.pumpWidget(toast('Switched to another stream'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(toast('Switched to 720p'));
      await tester.pump();
      expect(find.text('Switched to another stream'), findsNothing);
      expect(find.text('Switched to 720p'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pumpWidget(toast(null));
      await tester.pump();
      expect(find.text('Switched to 720p'), findsOneWidget, reason: 'fading out');
      await tester.pumpAndSettle();
      expect(find.text('Switched to 720p'), findsNothing);
    });

    test('Up takes the Skip button only with nothing over the video', () {
      expect(tvSkipOpen(panel: false, modal: false, upNext: false, failed: false), isTrue);
      expect(tvSkipOpen(panel: true, modal: false, upNext: false, failed: false), isFalse);
      expect(tvSkipOpen(panel: false, modal: true, upNext: false, failed: false), isFalse);
      expect(tvSkipOpen(panel: false, modal: false, upNext: true, failed: false), isFalse);
      expect(tvSkipOpen(panel: false, modal: false, upNext: false, failed: true), isFalse);
    });

    testWidgets('announced through a live region', (tester) async {
      final semantics = tester.ensureSemantics();
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(), phone));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.bySemanticsLabel('Switched to 720p')).flagsCollection.isLiveRegion, isTrue);
      semantics.dispose();
    });

    testWidgets('reduced motion has no offset and no delay', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(), phone, reduce: true));
      await tester.pump();
      final opacity = tester.widget<Opacity>(find.ancestor(of: find.text('Switched to 720p'), matching: find.byType(Opacity)).first);
      expect(opacity.opacity, 1);
      final transform = tester.widget<Transform>(find.ancestor(of: find.text('Switched to 720p'), matching: find.byType(Transform)).first);
      expect(transform.transform.getTranslation().y, 0);
    });

    testWidgets('a long message wraps to two lines without overflowing', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(message: 'A very long message ' * 8), phone, text: 1.3));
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
    testWidgets('the Skip intro button is on by default and saves, with attribution', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(const SettingsScreen(), phone, text: 1.3));
      await tester.pumpAndSettle();
      expect(settings.skipSegments, isTrue);
      expect(find.textContaining('Skip intro button: On'), findsOneWidget);
      expect(find.textContaining('IntroDB'), findsOneWidget);
      await tester.ensureVisible(find.textContaining('Skip intro button: On'));
      await tester.tap(find.textContaining('Skip intro button: On'));
      await tester.pumpAndSettle();
      expect(settings.skipSegments, isFalse);
      expect(find.textContaining('Skip intro button: Off'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('auto-skip is off by default, saves, and goes away with the button', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(const SettingsScreen(), phone, text: 1.3));
      await tester.pumpAndSettle();
      expect(settings.autoSkip, isFalse);
      final off = find.textContaining('Auto-skip intros and recaps: Off');
      await tester.ensureVisible(off);
      await tester.pumpAndSettle();
      await tester.tap(off);
      await tester.pumpAndSettle();
      expect(settings.autoSkip, isTrue);
      expect(find.textContaining('Auto-skip intros and recaps: On'), findsOneWidget);

      final button = find.textContaining('Skip intro button: On');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('Auto-skip intros and recaps'), findsNothing);
      expect(settings.autoSkip, isTrue, reason: 'kept for when the button comes back');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the auto-skip row opens and closes instead of jumping the page', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(const SettingsScreen(), phone));
      await tester.pumpAndSettle();
      double below() => tester.getTopLeft(find.textContaining('Audio language')).dy;
      final open = below();
      // Indented under the row it depends on.
      expect(tester.getTopLeft(find.textContaining('Auto-skip')).dx, greaterThan(tester.getTopLeft(find.textContaining('Skip intro button')).dx));
      await tester.tap(find.textContaining('Skip intro button: On'));
      // The row fades as the space closes, together.
      await tester.pump();
      await tester.pump();
      await tester.pump(FlickTokens.stateDuration ~/ 3);
      final between = below();
      await tester.pump(FlickTokens.stateDuration);
      await tester.pump();
      final closed = below();
      await tester.pumpAndSettle();
      expect(below(), closed, reason: 'closed by the end of stateDuration');
      expect(between, inExclusiveRange(closed, open));
    });

    testWidgets('with reduced motion the auto-skip row changes without error', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(const SettingsScreen(), phone, reduce: true));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Skip intro button: On'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Auto-skip intros and recaps'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a saved Skip off stays off, with no migration', (tester) async {
      SharedPreferences.setMockInitialValues({'skipSegments': false});
      await settings.load();
      await _size(tester, phone);
      await tester.pumpWidget(_app(const SettingsScreen(), phone));
      await tester.pumpAndSettle();
      expect(find.textContaining('Skip intro button: Off'), findsOneWidget);
    });
  });

  group('SkipButton', () {
    Widget layer({SkipKind? kind, VoidCallback? onUnder, VoidCallback? onPressed}) => Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onUnder)),
      Align(alignment: Alignment.bottomRight, child: SkipButton(kind: kind, onPressed: onPressed)),
    ]);

    testWidgets('names what it skips, at 48 dp and 1.3x, on phone and landscape', (tester) async {
      for (final size in [phone, landscape]) {
        await _size(tester, size);
        for (final (kind, label) in [(SkipKind.intro, 'Skip intro'), (SkipKind.recap, 'Skip recap')]) {
          await tester.pumpWidget(_app(layer(kind: kind, onPressed: () {}), size, text: 1.3));
          await tester.pumpAndSettle();
          expect(find.text(label), findsOneWidget);
          expect(tester.getSize(find.byType(SkipButton)).height, greaterThanOrEqualTo(FlickTokens.minTouchTarget));
          expect(find.text('Press Up'), findsNothing, reason: 'phones have no remote');
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('a tap gives a haptic and acts once; beside it reaches the player', (tester) async {
      await _size(tester, phone);
      final haptics = <String?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments as String?);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      var presses = 0, under = 0;
      await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () => presses++, onUnder: () => under++), phone));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip intro'));
      expect((presses, under), (1, 0));
      expect(haptics, ['HapticFeedbackType.lightImpact']);
      await tester.tapAt(const Offset(50, 50));
      expect((presses, under), (1, 1));
    });

    testWidgets('hidden is out of input and semantics at once, keeping its label through the exit', (tester) async {
      await _size(tester, phone);
      final semantics = tester.ensureSemantics();
      var presses = 0, under = 0;
      await tester.pumpWidget(_app(layer(kind: SkipKind.recap, onPressed: () => presses++, onUnder: () => under++), phone));
      await tester.pumpAndSettle();
      final centre = tester.getCenter(find.text('Skip recap'));
      expect(find.bySemanticsLabel('Skip recap'), findsOneWidget);

      await tester.pumpWidget(_app(layer(onPressed: () => presses++, onUnder: () => under++), phone));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('Skip recap'), findsOneWidget, reason: 'the label stays through the exit');
      expect(find.semantics.byLabel('Skip recap'), findsNothing);
      await tester.tapAt(centre);
      expect((presses, under), (0, 1), reason: 'taps pass straight through');

      await tester.pumpAndSettle();
      expect(find.text('Skip recap'), findsNothing);
      semantics.dispose();
    });

    testWidgets('a screen reader hears a button, and can press it', (tester) async {
      await _size(tester, phone);
      final semantics = tester.ensureSemantics();
      var presses = 0;
      await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () => presses++), phone));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.bySemanticsLabel('Skip intro')),
        isSemantics(isButton: true, isLiveRegion: true, hasTapAction: true));
      tester.semantics.tap(find.semantics.byLabel('Skip intro'));
      expect(presses, 1);
      semantics.dispose();
    });

    testWidgets('reduced motion fades without moving or pressing in', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(onPressed: () {}), phone, reduce: true));
      await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () {}), phone, reduce: true));
      await tester.pump(const Duration(milliseconds: 40));
      final transform = tester.widget<Transform>(find.descendant(of: find.byType(SkipButton), matching: find.byType(Transform)).first);
      expect(transform.transform.getTranslation().y, 0);
      final fade = tester.widget<Opacity>(find.descendant(of: find.byType(SkipButton), matching: find.byType(Opacity)));
      expect(fade.opacity, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(find.text('Skip intro')));
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
      await gesture.up();
    });

    testWidgets('video shows through it', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () {}), phone));
      await tester.pumpAndSettle();
      final box = tester.widget<DecoratedBox>(find.descendant(of: find.byType(SkipButton),
        matching: find.byWidgetPredicate((w) => w is DecoratedBox && (w.decoration as BoxDecoration).color != null)));
      final fill = (box.decoration as BoxDecoration).color!;
      expect(fill.a, inExclusiveRange(0.5, 1));
      // Light text over this fill on a white frame, the worst case.
      final worst = Color.alphaBlend(fill, const Color(0xFFFFFFFF));
      final contrast = (FlickTokens.textPrimary.computeLuminance() + 0.05) / (worst.computeLuminance() + 0.05);
      expect(contrast, greaterThanOrEqualTo(4.5));
    });

    testWidgets('the slash keeps its own opaque cell, so it reads on any frame', (tester) async {
      await _size(tester, phone);
      for (final text in [1.0, 1.3]) {
        await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () {}), phone, text: text));
        await tester.pumpAndSettle();
        final cell = find.descendant(of: find.byType(SkipButton), matching: find.byWidgetPredicate((w) => w is ColoredBox));
        final colour = tester.widget<ColoredBox>(cell).color;
        expect(colour.a, 1);
        final contrast = (FlickTokens.accent.computeLuminance() + 0.05) / (colour.computeLuminance() + 0.05);
        expect(contrast, greaterThanOrEqualTo(3));
        final off = tester.getCenter(find.byType(SlashMarker)).dx - tester.getCenter(cell).dx;
        expect(off.abs(), lessThanOrEqualTo(1), reason: 'centred at text $text');
      }
    });

    testWidgets('a change of segment crossfades the label; reduced motion has no size animation', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () {}), phone));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(SkipButton), matching: find.byType(AnimatedSize)), findsOneWidget);
      await tester.pumpWidget(_app(layer(kind: SkipKind.recap, onPressed: () {}), phone));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('Skip recap'), findsOneWidget);
      expect(find.text('Skip intro'), findsOneWidget, reason: 'still fading out');
      await tester.pumpAndSettle();
      expect(find.text('Skip intro'), findsNothing);
      await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () {}), phone, reduce: true));
      await tester.pump();
      expect(find.descendant(of: find.byType(SkipButton), matching: find.byType(AnimatedSize)), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.text('Skip intro'), findsOneWidget);
    });

    testWidgets('a finger down presses it in', (tester) async {
      await _size(tester, phone);
      await tester.pumpWidget(_app(layer(kind: SkipKind.intro, onPressed: () {}), phone));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(find.text('Skip intro')));
      await tester.pump();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0.97);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });
}
