import 'package:flick/pip.dart';
import 'package:flick/screens/desktop_pip.dart';
import 'package:flick/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flick/pip');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'supported' || 'enter' => true,
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> native(String method, [Object? arguments]) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );
  }

  test(
    'PiP callbacks hide controls, restore them, and pause on stop',
    () async {
      var stops = 0, updates = 0;
      final pip = PictureInPicture(onStop: () => stops++);
      pip.addListener(() => updates++);
      await pip.init();
      expect(pip.supported, isTrue);
      await pip.playing(true);
      expect(calls.last.arguments, isTrue);
      expect(await pip.enter(), isTrue);
      await native('changed', true);
      expect(pip.active, isTrue);
      await native('changed', false);
      expect(pip.active, isFalse);
      await native('stopped');
      expect(stops, 1);
      expect(updates, 3);
      pip.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(calls.last.method, 'playing');
      expect(calls.last.arguments, isFalse);
    },
  );

  test('the mini window buttons reach the player, and seek availability reaches Android', () async {
    final commands = <String>[];
    final pip = PictureInPicture(onStop: () {}, onCommand: commands.add);
    await pip.init();
    await native('command', 'seekBackward');
    await native('command', 'pause');
    await native('command', 'seekForward');
    expect(commands, ['seekBackward', 'pause', 'seekForward']);
    await pip.seekable(false);
    expect((calls.last.method, calls.last.arguments), ('seekable', false));
    pip.dispose();
  });

  test('unsupported platforms and denied entry fail gracefully', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    final pip = PictureInPicture(onStop: () {});
    await pip.init();
    expect(pip.supported, isFalse);
    expect(await pip.enter(), isFalse);
    pip.dispose();
  });

  test('disposing an old player leaves the next player connected', () async {
    final old = PictureInPicture(onStop: () {});
    final next = PictureInPicture(onStop: () {});
    await old.init();
    await next.init();
    calls.clear();
    old.dispose();
    await native('changed', true);
    expect(next.active, isTrue);
    expect(calls, isEmpty);
    next.dispose();
  });

  test('desktop calls: aspect on entry, inherited mini window, exit, move and resize', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) { 'supported' || 'enter' || 'active' => true, _ => null };
    });
    final pip = PictureInPicture(onStop: () {});
    await pip.init();
    expect(pip.active, isTrue, reason: 'the next episode opens inside the mini window');
    expect(await pip.enter(aspect: 2.4), isTrue);
    expect(calls.last.arguments, {'aspect': 2.4});
    await pip.drag();
    await pip.resize(PipEdge.bottomRight);
    await pip.exit();
    expect(calls.skip(3).map((c) => '${c.method}:${c.arguments}'),
      ['drag:null', 'resize:17', 'exit:null']);
    calls.clear();
    await PictureInPicture.leaveDesktop();
    expect(calls.single.method, 'exit');
    pip.dispose();
  });

  test('leaving desktop picture-in-picture without a native side is quiet', () async {
    messenger.setMockMethodCallHandler(channel, null);
    await PictureInPicture.leaveDesktop();
  });

  group('DesktopPipControls', () {
    late List<String> actions;

    Future<void> pump(WidgetTester tester, {bool playing = false, bool failed = false,
        bool seek = true, bool timeline = true, int pending = 0, Size size = const Size(400, 225)}) async {
      actions = [];
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(
        body: DesktopPipControls(
          playing: playing, failed: failed,
          position: const Duration(minutes: 30), duration: const Duration(hours: 1),
          onToggle: () => actions.add('toggle'), onExpand: () => actions.add('expand'),
          onClose: () => actions.add('close'), onDrag: () => actions.add('drag'),
          onResize: (edge) => actions.add('resize $edge'),
          pending: pending,
          onNudge: seek ? (seconds) => actions.add('nudge $seconds') : null,
          onSeek: timeline ? (target) => actions.add('seek ${target.inMinutes}') : null,
        ))));
    }

    testWidgets('paused shows its controls, which act', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Play'));
      await tester.tap(find.byTooltip('Back to full window'));
      await tester.tap(find.byTooltip('Close player'));
      expect(actions, ['toggle', 'expand', 'close']);
    });

    testWidgets('playing keeps the picture clean until the pointer is over it', (tester) async {
      await pump(tester, playing: true);
      final opacity = find.ancestor(of: find.byTooltip('Pause'), matching: find.byType(AnimatedOpacity));
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 0);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(200, 112));
      await mouse.moveTo(const Offset(210, 112));
      await tester.pump();
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 1);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 0);
    });

    testWidgets('Space plays or pauses, Esc and a double-click return to the full window', (tester) async {
      await pump(tester, playing: true);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tapAt(const Offset(120, 112));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(120, 112));
      await tester.pump(const Duration(milliseconds: 400));
      expect(actions, ['toggle', 'expand', 'expand']);
    });

    testWidgets('dragging the picture moves the window and its edges resize it', (tester) async {
      await pump(tester, playing: true);
      await tester.dragFrom(const Offset(120, 112), const Offset(40, 0));
      await tester.dragFrom(const Offset(398, 112), const Offset(40, 0));
      await tester.dragFrom(const Offset(398, 223), const Offset(40, 40));
      await tester.dragFrom(const Offset(2, 2), const Offset(-40, -40));
      await tester.pump(const Duration(milliseconds: 400));
      expect(actions, ['drag', 'resize ${PipEdge.right}', 'resize ${PipEdge.bottomRight}', 'resize ${PipEdge.topLeft}']);
    });

    testWidgets('the 10 second buttons and the arrow keys seek', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Back 10 seconds'));
      await tester.tap(find.byTooltip('Forward 10 seconds'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(actions, ['nudge -10', 'nudge 10', 'nudge -10', 'nudge 10']);
    });

    testWidgets('the seek bar seeks on a click and a drag without moving the window', (tester) async {
      await pump(tester);
      final bar = tester.getRect(find.byKey(const ValueKey('pip-timeline')));
      await tester.tapAt(Offset(bar.left + bar.width / 4, bar.center.dy));
      await tester.dragFrom(bar.center, Offset(bar.width / 4, 0));
      await tester.pump(const Duration(milliseconds: 400));
      expect(actions, ['seek 14', 'seek 44']);
    });

    testWidgets('a pending seek shows how far it will go', (tester) async {
      await pump(tester, pending: -20);
      expect(find.text('-20 s'), findsOneWidget);
    });

    testWidgets('without a seekable range there is nothing to seek with', (tester) async {
      await pump(tester, seek: false, timeline: false);
      expect(find.byTooltip('Back 10 seconds'), findsNothing);
      expect(find.byTooltip('Forward 10 seconds'), findsNothing);
      expect(find.byKey(const ValueKey('pip-timeline')), findsNothing);
      expect(find.byTooltip('Play'), findsOneWidget);
    });

    testWidgets('the smallest wide-film mini window keeps every control apart', (tester) async {
      await pump(tester, size: const Size(320, 133));
      expect(tester.takeException(), isNull);
      final rects = [
        for (final label in ['Back to full window', 'Close player', 'Back 10 seconds', 'Play', 'Forward 10 seconds'])
          tester.getRect(find.byTooltip(label)),
        tester.getRect(find.byKey(const ValueKey('pip-timeline'))),
      ];
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i ${rects[i]} / $j ${rects[j]}');
        }
      }
    });

    testWidgets('a failure points back to the full window', (tester) async {
      await pump(tester, playing: false, failed: true);
      expect(find.text('Playback stopped. Open the full window to retry.'), findsOneWidget);
      expect(find.byTooltip('Play'), findsNothing);
    });
  });
}
