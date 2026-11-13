import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/kit/focus.dart';
import 'package:flick/theme.dart';
import 'package:flick/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('flick/intro');
final _intro = find.byKey(const ValueKey('flick-intro'));

class _Probe extends StatefulWidget {
  const _Probe({super.key});
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  final focus = FocusNode();
  int activations = 0;

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(child: FocusFrame.button(
          focusNode: focus,
          autofocus: true,
          onActivate: () => setState(() => activations++),
          child: const Padding(padding: EdgeInsets.all(24), child: Text('Home')),
        )),
      );
}

Widget _app({bool reduceMotion = false, Key? probe, Widget? home}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: flickTheme(),
      shortcuts: tvShortcuts,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: SplashHandoff(child: child!),
      ),
      home: home ?? _Probe(key: probe),
    );

/// A stand-in home for the renders: a lit hero and two rows, so the reveal shows.
class _MockHome extends StatelessWidget {
  const _MockHome();
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: FlickTokens.background,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Expanded(flex: 5, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topRight, end: Alignment.bottomLeft,
            colors: [FlickTokens.warning, FlickTokens.accent, FlickTokens.background],
          )))),
          for (var row = 0; row < 2; row++)
            Expanded(flex: 2, child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 0, 0),
              child: Row(children: [
                for (var i = 0; i < 6; i++)
                  const Expanded(child: Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: ColoredBox(color: FlickTokens.surface1, child: SizedBox.expand()),
                  )),
              ]),
            )),
          const SizedBox(height: 16),
        ]),
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  testWidgets('full timeline retains home state and focus and plays once', (tester) async {
    final probe = GlobalKey<_ProbeState>();
    await tester.pumpWidget(_app(probe: probe));
    await tester.pump();
    final before = probe.currentState!;
    expect(before.focus.hasFocus, isTrue);
    expect(_intro, findsOneWidget);
    expect(calls, ['play']);
    await tester.pump(const Duration(milliseconds: 1350));
    expect(_intro, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 451));
    expect(_intro, findsNothing);
    expect(probe.currentState, same(before));
    expect(before.focus.hasFocus, isTrue);
    expect(calls, ['play', 'stop']);
    await tester.pumpWidget(_app(probe: probe));
    await tester.pump();
    expect(_intro, findsNothing);
    expect(calls.where((call) => call == 'play'), hasLength(1));
  });

  testWidgets('touch skips without activating home and restores interaction', (tester) async {
    final probe = GlobalKey<_ProbeState>();
    await tester.pumpWidget(_app(probe: probe));
    await tester.tap(find.text('Home'), warnIfMissed: false);
    await tester.pump();
    expect(_intro, findsNothing);
    expect(probe.currentState!.activations, 0);
    expect(calls, ['play', 'stop']);
    await tester.tap(find.text('Home'));
    await tester.pump();
    expect(probe.currentState!.activations, 1);
  });

  for (final key in [LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.gameButtonA]) {
    testWidgets('${key.keyLabel} skips and consumes its release before home activation', (tester) async {
      final probe = GlobalKey<_ProbeState>();
      await tester.pumpWidget(_app(probe: probe));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(probe.currentState!.focus.hasFocus, isTrue);
      await tester.sendKeyDownEvent(key);
      await tester.pump();
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyUpEvent(key);
      expect(_intro, findsNothing);
      expect(probe.currentState!.activations, 0);
      expect(probe.currentState!.focus.hasFocus, isTrue);
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(probe.currentState!.activations, 1);
    });
  }

  testWidgets('reduced motion bypasses both visual intro and sound', (tester) async {
    await tester.pumpWidget(_app(reduceMotion: true));
    await tester.pump();
    expect(_intro, findsNothing);
    expect(calls, isNot(contains('play')));
  });

  testWidgets('enabling reduced motion ends an active intro without replay', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(_app(reduceMotion: true));
    await tester.pump();
    expect(_intro, findsNothing);
    expect(calls, ['play', 'stop']);
    await tester.pumpWidget(_app());
    expect(_intro, findsNothing);
    expect(calls.where((call) => call == 'play'), hasLength(1));
  });

  testWidgets('backgrounding stops sound and returning does not replay', (tester) async {
    await tester.pumpWidget(_app());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(_intro, findsNothing);
    expect(calls, ['play', 'stop']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(_intro, findsNothing);
    expect(calls.where((call) => call == 'play'), hasLength(1));
  });

  testWidgets('home semantics are hidden until the accessible skip action', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app());
    expect(find.bySemanticsLabel('Home'), findsNothing);
    final skip = tester.getSemantics(_intro);
    expect(skip.label, 'Flick. Skip intro');
    tester.binding.performSemanticsAction(ui.SemanticsActionEvent(
      type: ui.SemanticsAction.tap, viewId: tester.view.viewId, nodeId: skip.id,
    ));
    await tester.pump();
    expect(_intro, findsNothing);
    expect(find.bySemanticsLabel('Home'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('optional native audio errors do not affect the reveal', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(_intro, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size) in [
    ('phone', const Size(360, 640)),
    ('landscape', const Size(640, 360)),
    ('tv', const Size(1280, 720)),
  ]) {
    testWidgets('Through the Cut renders its phases on $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final capture = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: capture, child: _app(home: const _MockHome())));
      await tester.pump();
      var elapsed = 0;
      for (final ms in [0, 660, 950, 1100, 1250, 1380]) {
        await tester.pump(Duration(milliseconds: ms - elapsed));
        elapsed = ms;
        expect(_intro, findsOneWidget);
        expect(tester.takeException(), isNull);
        final boundary = capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            expect(Size(image.width.toDouble(), image.height.toDouble()), size);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            final file = File('build/intro/$name-$ms.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(png!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      await tester.pumpAndSettle();
      expect(_intro, findsNothing);
    });
  }
}
