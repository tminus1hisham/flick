import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flick/kit/focus.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/kit/sidebar.dart';
import 'package:flick/desktop_fullscreen.dart';
import 'package:flick/kit/sheet.dart';
import 'package:flick/player_keys.dart';
import 'package:flick/screens/buffering.dart';
import 'package:flick/screens/player_toast.dart';
import 'package:flick/screens/playback_failure.dart';
import 'package:flick/screens/skip_button.dart';
import 'package:flick/screens/tv_player.dart';
import 'package:flick/screens/volume.dart';
import 'package:flick/screens/upnext.dart';
import 'package:flick/skip.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/stall.dart';

class _Harness extends StatefulWidget {
  const _Harness({super.key, this.duration = const Duration(minutes: 10), this.waiting = false, this.live = false, this.liveRange});
  final Duration duration;
  final bool waiting;
  final bool live;
  final LiveSeekRange? liveRange;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  bool playing = true, panel = false, next = false, languages = false;
  double volume = 100, unmutedVolume = 100;
  bool speed = false;
  int speedCalls = 0;
  void enableSpeed() => setState(() => speed = true);
  bool tools = false;
  bool extras = false;
  int queueCalls = 0, fullscreenCalls = 0, episodeCalls = 0;
  int captionCalls = 0;
  int toolCalls = 0;
  void enableTools() => setState(() => tools = true);
  void enableAll() => setState(() { tools = speed = extras = true; });
  bool get muted => volume == 0;
  final volumeChanges = StreamController<double>.broadcast();
  void setVolume(double value) {
    if (value == 0 && volume > 0) unmutedVolume = volume;
    setState(() => volume = value);
    volumeChanges.add(value);
  }
  @override
  void dispose() {
    volumeChanges.close();
    super.dispose();
  }
  late bool waiting = widget.waiting;
  String? error;
  int toggles = 0, exits = 0, retry = 0, nextCalls = 0, closes = 0;
  int liveCalls = 0;
  int skips = 0;
  SkipKind? skipKind;
  void offerSkip(SkipKind? kind) => setState(() => skipKind = kind);
  final seeks = <Duration>[];
  void showNext(bool value) => setState(() => next = value);
  void wait() => setState(() => waiting = true);
  void fail() => setState(() => error = 'Failed');
  void pause() => setState(() => playing = false);
  @override
  Widget build(BuildContext context) => Scaffold(body: TvPlayerControls(
    live: widget.live,
    onLive: () { liveCalls++; },
    onSpeed: speed ? (_) async { speedCalls++; } : null,
    onTools: tools ? (_) async { toolCalls++; } : null,
    onQueue: extras ? () => queueCalls++ : null,
    onEpisodes: extras ? () => episodeCalls++ : null,
    onFullscreen: extras ? () => fullscreenCalls++ : null,
    onToggleCaptions: () => captionCalls++,
    onVolumeStep: (delta) => setVolume((volume + delta).clamp(0.0, 100.0)),
    liveRange: widget.liveRange,
    title: 'Flash Gordon', subtitle: 'S1 E2 · The Tunnel of Terror',
    position: const Duration(minutes: 2), duration: widget.duration, buffer: const Duration(minutes: 3),
    playing: playing, panel: panel, error: error,
    muted: muted, onVolume: (_) async {
      await showFlickSheet<void>(context, (_) => VolumePanel(
        stream: volumeChanges.stream, readVolume: () => volume, onChanged: setVolume,
        onMute: () {
          setVolume(muted ? unmutedVolume : 0);
        },
      ));
    },
    buffering: (phase: waiting ? BufferPhase.offline : BufferPhase.hidden, progress: null),
    onSkip: skipKind == null ? null : () => skips++,
    skip: SkipButton(kind: skipKind, onPressed: () => skips++),
    onToggle: () => setState(() { playing = !playing; toggles++; }),
    onSeek: seeks.add, onExit: () => exits++, onRetry: () => retry++,
    onTracks: () => setState(() => panel = true), onCloseTracks: () => setState(() { closes++; if (languages) { languages = false; } else { panel = false; } }),
    onNext: () => nextCalls++, upNextVisible: next,
    upNext: UpNextCard(view: (visible: next, countdown: null, secondsLeft: 10, resolving: false),
      episode: (label: 'S1 E3', title: 'Captured by Shark Men', thumbnail: null),
      autoplay: false, onNext: () => nextCalls++, onDismiss: () => showNext(false), onAutoplay: (_) {}),
    tracks: ListView(padding: const EdgeInsets.all(10), children: [
      Text('Subtitles & audio', style: FlickTv.railHeading),
      InitialFocus(child: FocusFrame.button(semanticLabel: 'Off', onActivate: () {},
        child: const Padding(padding: EdgeInsets.all(12), child: Text('Off')))),
      const SizedBox(height: 16),
      FocusFrame.button(semanticLabel: 'English', onActivate: () {},
        child: const Padding(padding: EdgeInsets.all(12), child: Text('English'))),
    ]),
  ));
}

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    device.tv = false;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  test('key map separates hidden keys, bar traversal, panel keys and repeat activation', () {
    TvPlayerCommand command(LogicalKeyboardKey key, {bool bar = false, bool panel = false, bool repeat = false}) =>
      tvPlayerKey(key, bar: bar, panel: panel, repeat: repeat);
    expect(command(LogicalKeyboardKey.select), TvPlayerCommand.toggle);
    expect(command(LogicalKeyboardKey.select, repeat: true), TvPlayerCommand.none);
    expect(command(LogicalKeyboardKey.arrowUp), TvPlayerCommand.show);
    expect(command(LogicalKeyboardKey.arrowUp, repeat: true), TvPlayerCommand.none);
    expect(command(LogicalKeyboardKey.arrowDown, repeat: true), TvPlayerCommand.none);
    expect(command(LogicalKeyboardKey.arrowRight), TvPlayerCommand.forward);
    expect(command(LogicalKeyboardKey.arrowRight, bar: true), TvPlayerCommand.none);
    expect(command(LogicalKeyboardKey.arrowRight, panel: true), TvPlayerCommand.none);
    expect(command(LogicalKeyboardKey.arrowDown, bar: true), TvPlayerCommand.hide);
    expect(command(LogicalKeyboardKey.escape), TvPlayerCommand.exit);
    expect(command(LogicalKeyboardKey.escape, bar: true), TvPlayerCommand.hide);
    expect(command(LogicalKeyboardKey.escape, panel: true), TvPlayerCommand.closeTracks);
    expect(command(LogicalKeyboardKey.mediaPlayPause, panel: true), TvPlayerCommand.toggle);
  });
  test('seek clamps before EOF, accelerates after one second, and refuses unknown duration', () {
    const position = Duration(seconds: 45), duration = Duration(seconds: 60);
    expect(tvSeek(position, duration, forward: true), const Duration(seconds: 55));
    expect(tvSeek(position, duration, forward: true, held: const Duration(seconds: 1)), const Duration(seconds: 59));
    expect(tvSeek(Duration.zero, duration, forward: false), Duration.zero);
    expect(tvSeek(position, const Duration(milliseconds: 500), forward: true), Duration.zero);
    expect(tvSeek(position, Duration.zero, forward: true), isNull);
    expect(playerTime(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(playerTime(const Duration(seconds: -1)), '0:00');
  });

  Future<GlobalKey<_HarnessState>> pump(WidgetTester tester, {Duration duration = const Duration(minutes: 10),
      Size size = const Size(960, 540), double scale = 1, bool waiting = false, bool live = false, LiveSeekRange? liveRange, Widget? overlay, bool reducedMotion = false}) async {
    device.tv = true;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final harness = GlobalKey<_HarnessState>();
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), shortcuts: tvShortcuts,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion), child: child!),
      home: Stack(children: [
        Positioned.fill(child: _Harness(key: harness, duration: duration, waiting: waiting, live: live, liveRange: liveRange)),
        ?overlay == null ? null : Positioned.fill(child: overlay),
      ])));
    await tester.pumpAndSettle();
    return harness;
  }
  String? focused() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<FocusFrame>()?.semanticLabel ??
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<FlickButton>()?.label;
  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key); await tester.pumpAndSettle();
  }
  Future<void> back(WidgetTester tester) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation',
      const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute')), (_) {});
    await tester.pumpAndSettle();
  }

  for (final scale in [1.0, 1.3]) {
    testWidgets('desktop skip and Up Next follow toolbar visibility at $scale text', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final h = await pump(tester, scale: scale);
      h.currentState!.offerSkip(SkipKind.recap);
      await tester.pumpAndSettle();
      final skip = find.byType(SkipButton);
      final hiddenBottom = tester.getBottomRight(skip).dy;
      expect(hiddenBottom, 540 - FlickTv.insetV - FlickTv.gridPad);
      expect(find.text('Press Up'), findsNothing);
      await tester.tap(find.text('Skip recap'));
      await tester.pumpAndSettle();
      expect(h.currentState!.skips, 1);
      await key(tester, LogicalKeyboardKey.tab);
      expect(tester.getBottomRight(skip).dy, 540 - FlickTv.insetV - 108);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.getBottomRight(skip).dy, hiddenBottom);
      h.currentState!.offerSkip(null);
      h.currentState!.showNext(true);
      await tester.pumpAndSettle();
      final card = find.byType(UpNextCard);
      expect(tester.getBottomRight(card).dy, hiddenBottom);
      await key(tester, LogicalKeyboardKey.tab);
      expect(tester.getBottomRight(card).dy, 540 - FlickTv.insetV - 136);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('desktop shortcuts precede toolbar focus, repeat only continuous actions and leave panels alone', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester);
    h.currentState!.enableAll();
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(h.currentState!.volume, 95);
    await key(tester, LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('Player keys'));
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(h.currentState!.seeks, [const Duration(seconds: 130), const Duration(seconds: 120)]);
    for (final k in [LogicalKeyboardKey.keyC, LogicalKeyboardKey.keyF]) {
      await tester.sendKeyDownEvent(k);
      await tester.sendKeyRepeatEvent(k);
      await tester.sendKeyUpEvent(k);
    }
    expect(h.currentState!.captionCalls, 1);
    expect(h.currentState!.fullscreenCalls, 1);
    h.currentState!.setVolume(98);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(h.currentState!.volume, 100);
    h.currentState!.setVolume(2);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(h.currentState!.volume, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await key(tester, LogicalKeyboardKey.keyC);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(h.currentState!.captionCalls, 1);
    expect(h.currentState!.seeks, hasLength(2));
    await tester.tap(find.byTooltip('Subtitles'));
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.keyC);
    await key(tester, LogicalKeyboardKey.keyF);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.captionCalls, 1);
    expect(h.currentState!.fullscreenCalls, 1);
    expect(h.currentState!.seeks, hasLength(2));
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('side panels share one frame: 440 wide, a left edge, stopping above the bar', (tester) async {
    await pump(tester, size: const Size(1280, 800));
    await key(tester, LogicalKeyboardKey.arrowUp);
    await tester.tap(find.byTooltip('Subtitles'));
    await tester.pumpAndSettle();
    final panel = find.ancestor(of: find.byType(ListView).first, matching: find.byType(Positioned)).first;
    expect(tester.getRect(panel), const Rect.fromLTRB(1280 - 440, 0, 1280, 800 - FlickTv.barClearance));
    expect(FlickTv.sidePanel(400), 352);
    final context = tester.element(find.byType(ListView).first);
    final shown = showPlaybackSidebar<void>(context, (_) => const SizedBox.expand(key: ValueKey('episodes')),
      mobileSheet: false, aboveBar: true);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const ValueKey('episodes'))), const Rect.fromLTRB(1280 - 440, 0, 1280, 800 - FlickTv.barClearance));
    Navigator.of(context).pop();
    await shown;
  });

  testWidgets('desktop shortcuts act without revealing, Tab reveals and activity restarts 1 second', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester);
    h.currentState!.enableAll();
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.keyC);
    expect(h.currentState!.volume, 95);
    expect(h.currentState!.seeks, hasLength(1));
    expect(h.currentState!.captionCalls, 1);
    expect(find.byIcon(Icons.pause), findsNothing);
    await key(tester, LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byIcon(Icons.pause).hitTestable(), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Player keys');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsNothing);
    await key(tester, LogicalKeyboardKey.space);
    await tester.pump(const Duration(seconds: 6));
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop shortcuts respect live cache bounds with controls visible', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester, live: true,
      liveRange: (start: const Duration(seconds: 115), end: const Duration(seconds: 125)));
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(h.currentState!.seeks.last, const Duration(seconds: 115));
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.seeks.last, const Duration(seconds: 124));
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop shortcuts also work when the native video sibling owns focus', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final videoFocus = FocusNode();
    final editFocus = FocusNode();
    final h = await pump(tester, overlay: Column(children: [
      Focus(focusNode: videoFocus, child: const SizedBox(height: 10)),
      Material(child: TextField(focusNode: editFocus)),
    ]));
    videoFocus.requestFocus();
    await tester.pump();
    expect(videoFocus.hasPrimaryFocus, isTrue);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.seeks, [const Duration(seconds: 130)]);
    await key(tester, LogicalKeyboardKey.keyC);
    expect(h.currentState!.captionCalls, 1);
    editFocus.requestFocus();
    await tester.pump();
    await key(tester, LogicalKeyboardKey.keyC);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.captionCalls, 1);
    expect(h.currentState!.seeks, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    videoFocus.dispose();
    editFocus.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('revealing halfway through a fade keeps one toolbar and its focus nodes', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await pump(tester);
    await key(tester, LogicalKeyboardKey.tab);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('Player keys'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop reduced motion hides immediately and an unrelated editable route owns its keys', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester, reducedMotion: true);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byIcon(Icons.pause), findsNothing);
    final playerContext = tester.element(find.byType(TvPlayerControls));
    unawaited(Navigator.of(playerContext).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(
      body: TextField(autofocus: true)))));
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.keyC);
    await key(tester, LogicalKeyboardKey.keyF);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.captionCalls, 0);
    expect(h.currentState!.fullscreenCalls, 0);
    expect(h.currentState!.volume, 95);
    expect(h.currentState!.seeks, isEmpty);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('fullscreen toolbar icon and tooltip react without rebuilding the player', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    desktopFullscreen.value = false;
    addTearDown(() => desktopFullscreen.value = false);
    final h = await pump(tester);
    h.currentState!.enableAll();
    await key(tester, LogicalKeyboardKey.tab);
    expect(find.byTooltip('Enter fullscreen'), findsOneWidget);
    desktopFullscreen.value = true;
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
    expect(find.byTooltip('Exit fullscreen'), findsOneWidget);
    await tester.tap(find.byTooltip('Exit fullscreen'));
    expect(h.currentState!.fullscreenCalls, 1);
    desktopFullscreen.value = false;
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Windows mouse reveals controls, scrubs once and keeps buttons reachable', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester);
    expect(find.byIcon(Icons.pause), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 250));
    await mouse.moveTo(const Offset(401, 250));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    final timeline = find.byKey(const ValueKey('player-timeline'));
    final rect = tester.getRect(timeline);
    await tester.tapAt(Offset(rect.center.dx, rect.center.dy));
    await tester.pump();
    expect(h.currentState!.seeks.single.inSeconds, closeTo(299, 1));
    h.currentState!.seeks.clear();
    await tester.dragFrom(Offset(rect.left + 5, rect.center.dy), Offset(rect.width * .75, 0));
    await tester.pump();
    expect(h.currentState!.seeks, hasLength(1));
    expect(h.currentState!.seeks.single.inSeconds, closeTo(450, 5));
    await mouse.moveTo(tester.getCenter(find.byIcon(Icons.skip_next).last));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.skip_next), findsWidgets);
    await tester.tap(find.byIcon(Icons.skip_next).last);
    await tester.pump();
    expect(h.currentState!.nextCalls, 1);
    expect(h.currentState!.toggles, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(h.currentState!.toggles, 1, reason: 'Space still works after revealing controls with a mouse');
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets('desktop video clicks toggle playback and seek buttons do not toggle it', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester);
    await tester.tapAt(const Offset(400, 250));
    await tester.pumpAndSettle();
    expect(h.currentState!.toggles, 1);
    expect(h.currentState!.playing, isFalse);
    await tester.tapAt(const Offset(400, 250));
    await tester.pumpAndSettle();
    expect(h.currentState!.playing, isTrue);
    await tester.tap(find.byTooltip('Back 10 seconds'));
    await tester.pump();
    await tester.tap(find.byTooltip('Forward 10 seconds'));
    await tester.pump();
    expect(h.currentState!.seeks, [const Duration(seconds: 110), const Duration(seconds: 120)]);
    expect(h.currentState!.toggles, 2);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsNothing);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop Back and the cursor fade after 1 second even while hovered and reveals on motion', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 250));
    await mouse.moveTo(const Offset(401, 250));
    await tester.pumpAndSettle();
    final button = find.byTooltip('Back');
    expect(tester.getSize(button), const Size(48, 48));
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 900));
    expect(button.hitTestable(), findsOneWidget);
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), isNot(SystemMouseCursors.none));
    await tester.pump(const Duration(milliseconds: 100));
    expect(button.hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.none);
    await mouse.moveTo(const Offset(401, 250));
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), isNot(SystemMouseCursors.none));
    await tester.tap(button);
    await tester.pump();
    expect(h.currentState!.exits, 1);
    expect(h.currentState!.toggles, 0);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('clicking a desktop action releases the hover hold without needing Escape', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester);
    h.currentState!.enableAll();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 250));
    await mouse.moveTo(const Offset(401, 250));
    await tester.pumpAndSettle();
    final point = tester.getCenter(find.byTooltip('Enter fullscreen'));
    await mouse.moveTo(point);
    await mouse.down(point);
    await mouse.up();
    await tester.pump();
    expect(h.currentState!.fullscreenCalls, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsNothing);
    expect(h.currentState!.toggles, 0);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop seek buttons without a duration cannot seek or pause through the bar', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester, duration: Duration.zero);
    await key(tester, LogicalKeyboardKey.tab);
    await tester.tap(find.byTooltip('Back 10 seconds'));
    await tester.tap(find.byTooltip('Forward 10 seconds'));
    await tester.pump();
    expect(h.currentState!.seeks, isEmpty);
    expect(h.currentState!.toggles, 0);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('remote Up reaches Back and Select exits once', (tester) async {
    final h = await pump(tester);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), 'Pause');
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), 'Back');
    await key(tester, LogicalKeyboardKey.select);
    expect(h.currentState!.exits, 1);
    expect(h.currentState!.toggles, 0);
  });

  testWidgets('live controls refuse seeking without a cache range even when duration is known', (tester) async {
    final h = await pump(tester, live: true);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.seeks, isEmpty);
    expect(find.text('Live'), findsOneWidget);
    expect(find.text('2:00 / 10:00'), findsNothing);
  });

  testWidgets('Live is remote accessible without a seekable cache or while paused', (tester) async {
    final h = await pump(tester, live: true);
    h.currentState!.pause();
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Live');
    await key(tester, LogicalKeyboardKey.select);
    expect(h.currentState!.liveCalls, 1);
    expect(h.currentState!.seeks, isEmpty);
  });

  testWidgets('live Left/Right seeks with unknown duration and stays within the cached range', (tester) async {
    final h = await pump(tester, live: true, duration: Duration.zero,
      liveRange: (start: const Duration(seconds: 115), end: const Duration(seconds: 125)));
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(h.currentState!.seeks.last, const Duration(seconds: 115));
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.seeks.last, const Duration(seconds: 124));
    expect(find.text('Seeking 2:04'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(find.text('Live'), findsOneWidget);
  });

  test('cache ranges use real timestamps and reject missing, malformed or disconnected regions', () {
    const cache = '{"seekable-ranges":[{"start":10.5,"end":30.25},{"start":100,"end":200}]}';
    expect(liveSeekRange(cache, const Duration(seconds: 20)),
      (start: const Duration(milliseconds: 10500), end: const Duration(milliseconds: 30250)));
    expect(liveSeekRange(cache, const Duration(seconds: 50)), isNull);
    for (final invalid in ['', 'null', '{}', '{"seekable-ranges":[]}',
      '{"seekable-ranges":[{"start":"0","end":200}]}',
      '{"seekable-ranges":[{"start":30,"end":10}]}']) {
      expect(liveSeekRange(invalid, const Duration(seconds: 20)), isNull);
    }
  });

  testWidgets('hidden Select toggles once and focuses Play; bar arrows traverse without seeking', (tester) async {
    final h = await pump(tester);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Player keys');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(h.currentState!.toggles, 1);
    expect(focused(), 'Play');
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(h.currentState!.toggles, 1);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Subtitles');
    expect(h.currentState!.seeks, isEmpty);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Player keys');
  });

  for (final live in [false, true]) {
    testWidgets('remote activates volume without pausing (live: $live)', (tester) async {
      final h = await pump(tester, live: live);
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      if (live) await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), 'Volume');
      await key(tester, LogicalKeyboardKey.select);
      expect(find.byType(VolumePanel), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.byTooltip('Mute'));
      await tester.pumpAndSettle();
      expect(h.currentState!.muted, isTrue);
      expect(find.byTooltip('Unmute'), findsOneWidget);
      await tester.tap(find.byTooltip('Close volume'));
      await tester.pumpAndSettle();
      expect(focused(), 'Volume (muted)');
      await key(tester, LogicalKeyboardKey.select);
      expect(find.byTooltip('Unmute'), findsOneWidget);
      await tester.tap(find.byTooltip('Unmute'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close volume'));
      await tester.pumpAndSettle();
      expect(h.currentState!.muted, isFalse);
      expect(focused(), 'Volume');
      expect(find.byIcon(Icons.volume_up), findsOneWidget);
      expect(h.currentState!.toggles, 0);
      expect(h.currentState!.playing, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('hidden Left/Right seeks with immediate position feedback, unknown duration shows bar', (tester) async {
    final h = await pump(tester);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.currentState!.seeks, [const Duration(minutes: 2, seconds: 10)]);
    expect(find.text('Seeking 2:10'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(h.currentState!.seeks.last, const Duration(minutes: 2));
    await tester.pumpWidget(const SizedBox());
    final unknown = await pump(tester, duration: Duration.zero);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(unknown.currentState!.seeks, isEmpty);
    expect(focused(), 'Pause');
  });

  testWidgets('bar auto-hides after four seconds playing, and stays while paused', (tester) async {
    final h = await pump(tester);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), 'Pause');
    await tester.pump(const Duration(seconds: 4)); await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Player keys');
    await key(tester, LogicalKeyboardKey.arrowUp);
    h.currentState!.pause(); await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(focused(), 'Play');
  });

  testWidgets('tracks trap arrows, select current row, and system Back returns to Subtitles', (tester) async {
    final h = await pump(tester);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    expect(h.currentState!.panel, isTrue);
    expect(focused(), 'Off');
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'Off');
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), 'Off');
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Off');
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(), 'English');
    await tester.pump(const Duration(seconds: 8));
    expect(focused(), 'English');
    await back(tester);
    expect(h.currentState!.panel, isFalse);
    expect(focused(), 'Subtitles');
    await back(tester);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Player keys');
  });

  testWidgets('Android Back key and navigation event close only one layer', (tester) async {
    final h = await pump(tester);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    h.currentState!.languages = true;
    final layer = tester.widgetList<Focus>(find.byType(Focus)).firstWhere((f) => f.focusNode?.debugLabel == 'Player keys');
    layer.onKeyEvent!(layer.focusNode!, const KeyDownEvent(physicalKey: PhysicalKeyboardKey.escape,
      logicalKey: LogicalKeyboardKey.goBack, timeStamp: Duration.zero));
    await back(tester);
    expect(h.currentState!.closes, 1);
    expect(h.currentState!.panel, isTrue);
  });

  testWidgets('Up Next never steals focus; Up reaches card and its disappearance restores Play', (tester) async {
    final h = await pump(tester);
    h.currentState!.showNext(true); await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Player keys');
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Subtitles');
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<UpNextCard>(), isNotNull);
    await tester.pump(const Duration(seconds: 8));
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<UpNextCard>(), isNotNull);
    h.currentState!.showNext(false); await tester.pumpAndSettle();
    expect(focused(), 'Pause');
  });


  testWidgets('played and buffered rails have visible height and advance proportionally', (tester) async {
    await pump(tester);
    await key(tester, LogicalKeyboardKey.arrowUp);
    final rail = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == '2:00 of 10:00');
    final played = find.descendant(of: rail,
      matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == FlickTokens.activeMarker));
    final buffered = find.descendant(of: rail,
      matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == FlickTokens.textSecondary));
    expect(tester.getSize(played).height, greaterThan(0));
    expect(tester.getSize(played).width, closeTo(tester.getSize(rail).width * .2, .1));
    expect(tester.getSize(buffered).height, greaterThan(0));
    expect(tester.getSize(buffered).width, greaterThan(tester.getSize(played).width));
  });

  testWidgets('remote opens speed without pausing and controls fit with larger text', (tester) async {
    final h = await pump(tester, size: const Size(900, 500), scale: 1.3);
    h.currentState!.enableSpeed();
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Speed');
    await key(tester, LogicalKeyboardKey.select);
    expect(h.currentState!.speedCalls, 1);
    expect(h.currentState!.toggles, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('remote opens player tools without pausing, and a full bar fits with larger text', (tester) async {
    final h = await pump(tester, size: const Size(900, 500), scale: 1.3);
    h.currentState!.enableSpeed();
    h.currentState!.enableTools();
    h.currentState!.showNext(false);
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Player tools');
    await key(tester, LogicalKeyboardKey.select);
    expect(h.currentState!.toolCalls, 1);
    expect(h.currentState!.toggles, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline state keeps valid focus and Back can exit', (tester) async {
    final h = await pump(tester);
    h.currentState!.wait(); await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Player keys');
    expect(find.text('Try another source'), findsNothing);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), 'Pause');
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), 'Back');
    await key(tester, LogicalKeyboardKey.select);
    expect(h.currentState!.exits, 1);
  });

  group('Skip button', () {
    testWidgets('Up skips once, without moving focus or showing the bar', (tester) async {
      final h = await pump(tester);
      h.currentState!.offerSkip(SkipKind.intro); await tester.pumpAndSettle();
      expect(find.text('Skip intro'), findsOneWidget);
      expect(find.text('Press Up'), findsOneWidget);
      final before = FocusManager.instance.primaryFocus;
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.currentState!.skips, 1);
      expect(FocusManager.instance.primaryFocus, before);
      expect(find.text('Flash Gordon'), findsNothing, reason: 'the bar stays hidden');
    });

    testWidgets('appearing takes no focus, and Select still pauses', (tester) async {
      final h = await pump(tester);
      final before = FocusManager.instance.primaryFocus;
      h.currentState!.offerSkip(SkipKind.recap); await tester.pumpAndSettle();
      expect(find.text('Skip recap'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, before);
      await key(tester, LogicalKeyboardKey.select);
      expect(h.currentState!.toggles, 1);
      expect(h.currentState!.skips, 0);
    });

    testWidgets('holding Up cannot run on into the next segment', (tester) async {
      final h = await pump(tester);
      h.currentState!.offerSkip(SkipKind.intro); await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(h.currentState!.skips, 1);
      h.currentState!.offerSkip(SkipKind.recap);
      await tester.pump();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(h.currentState!.skips, 1);
      expect(find.text('Flash Gordon'), findsNothing, reason: 'nor does it open the bar');
    });

    testWidgets('the bar and the seek hint appearing do not replay its entrance', (tester) async {
      final h = await pump(tester);
      h.currentState!.offerSkip(SkipKind.intro); await tester.pumpAndSettle();
      double opacity() => tester.widget<Opacity>(find.descendant(of: find.byType(SkipButton), matching: find.byType(Opacity))).opacity;
      expect(opacity(), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.textContaining('Seeking'), findsOneWidget);
      expect(opacity(), 1, reason: 'seek hint');
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(find.text('Flash Gordon'), findsOneWidget);
      expect(opacity(), 1, reason: 'bar');
    });

    testWidgets('with nothing to skip, Up shows the bar', (tester) async {
      final h = await pump(tester);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.currentState!.skips, 0);
      expect(focused(), 'Pause');
    });

    testWidgets('anything over the video keeps Up for itself', (tester) async {
      final h = await pump(tester);
      h.currentState!..offerSkip(SkipKind.intro)..showNext(true);
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.currentState!.skips, 0, reason: 'Up Next');
      h.currentState!.showNext(false); await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.select);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), 'Subtitles');
      await key(tester, LogicalKeyboardKey.select);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.currentState!.skips, 0, reason: 'tracks panel');
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('clears the bar at ${scale}x', (tester) async {
        final h = await pump(tester, scale: scale);
        h.currentState!.offerSkip(SkipKind.intro); await tester.pumpAndSettle();
        await key(tester, LogicalKeyboardKey.select);
        expect(find.byTooltip('Subtitles'), findsOneWidget, reason: 'the bar is showing');
        final bar = find.descendant(of: find.byKey(const ValueKey('player-timeline')),
          matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == FlickTokens.outline));
        final gap = tester.getTopLeft(bar).dy - tester.getBottomLeft(find.byType(SkipButton)).dy;
        expect(gap, greaterThanOrEqualTo(0));
        expect(gap, lessThanOrEqualTo(24), reason: 'just above it, with no band of air');
        expect(tester.takeException(), isNull);
      });
    }
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('the toast clears the bar title and subtitle at ${scale}x', (tester) async {
      await pump(tester, scale: scale, overlay: const PlayerToast(message: 'Switched to 720p'));
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(), 'Pause', reason: 'the bar is showing');
      final toast = tester.getTopLeft(find.descendant(of: find.byType(PlayerToast), matching: find.byType(DecoratedBox)).first);
      expect(toast.dy, greaterThanOrEqualTo(tester.getBottomLeft(find.text('S1 E2 · The Tunnel of Terror')).dy));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the panel is held while the notice is up', (tester) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    device.tv = true;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(body: TvPlayerControls(
      title: 'Flash Gordon', position: Duration.zero, duration: Duration.zero, buffer: Duration.zero,
      playing: false, panel: false, tracks: const SizedBox(), muted: false, onVolume: (_) async {},
      buffering: (phase: BufferPhase.starting, progress: null), panelHeld: true,
      onToggle: () {}, onSeek: (_) {}, onExit: () {}, onTracks: () {}, onCloseTracks: () {}, onRetry: () {}))));
    await tester.pump();
    expect(tester.widget<BufferingPanel>(find.byType(BufferingPanel)).held, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('fatal recovery focuses Retry and activates it by remote', (tester) async {
    final h = await pump(tester);
    h.currentState!.fail(); await tester.pumpAndSettle();
    expect(focused(), 'Retry');
    await key(tester, LogicalKeyboardKey.select);
    expect(h.currentState!.retry, 1);
  });

  for (final reduced in [false, true]) {
    testWidgets('the failure layer fades out over its exit${reduced ? ' (instantly with reduced motion)' : ''}', (tester) async {
      device.tv = true;
      addTearDown(() => device.tv = false);
      final error = ValueNotifier<String?>('Failed');
      addTearDown(error.dispose);
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: MediaQuery(
        data: MediaQueryData(size: const Size(1280, 720), disableAnimations: reduced),
        child: Scaffold(body: ValueListenableBuilder<String?>(valueListenable: error, builder: (context, e, _) => TvPlayerControls(
          title: 'Severance', position: Duration.zero, duration: const Duration(minutes: 10), buffer: Duration.zero,
          playing: true, panel: false, tracks: const SizedBox(), muted: false, onVolume: (_) async {},
          buffering: (phase: BufferPhase.starting, progress: null), error: e,
          onToggle: () {}, onSeek: (_) {}, onExit: () {}, onTracks: () {}, onCloseTracks: () {}, onRetry: () {}))))));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlaybackFailure), findsOneWidget);
      error.value = null;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(PlaybackFailure), reduced ? findsNothing : findsOneWidget);
      if (!reduced) {
        expect(find.descendant(of: find.byType(PlaybackFailure), matching: find.byType(IgnorePointer)), findsWidgets);
        await tester.pump(FlickTokens.noticeExit);
      }
      expect(find.byType(PlaybackFailure), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('controls, Up Next and tracks fit 900x500 at 1.3x text', (tester) async {
    final h = await pump(tester, size: const Size(900, 500), scale: 1.3);
    h.currentState!.showNext(true); await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(tester.takeException(), isNull);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.select);
    expect(focused(), 'Off');
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact control row fits 720px at 1.3x text with every action available', (tester) async {
    final h = await pump(tester, size: const Size(720, 480), scale: 1.3);
    h.currentState!.enableAll();
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(tester.takeException(), isNull);
    for (final icon in [Icons.speed, Icons.tune, Icons.playlist_play, Icons.skip_next, Icons.fullscreen]) {
      expect(find.byIcon(icon), findsWidgets);
    }
    for (final label in ['Subtitles', 'Speed', 'Player tools', 'Playback queue', 'Next episode', 'Episodes', 'Volume', 'Enter fullscreen']) {
      final control = find.descendant(of: find.byTooltip(label), matching: find.byType(FocusFrame));
      expect(tester.getSize(control), const Size(48, 48));
      expect(find.descendant(of: control, matching: find.byType(Text)), findsNothing);
    }
    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pump();
    expect(h.currentState!.fullscreenCalls, 1);
    await tester.tap(find.byTooltip('Episodes'));
    expect(h.currentState!.episodeCalls, 1);
  });

  testWidgets('desktop controls fit the minimum window at 1.3x with every action', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final h = await pump(tester, scale: 1.3);
    h.currentState!.enableAll();
    await key(tester, LogicalKeyboardKey.tab);
    expect(tester.takeException(), isNull);
    for (final label in ['Back 10 seconds', 'Forward 10 seconds', 'Enter fullscreen']) {
      expect(tester.getSize(find.byTooltip(label)), const Size(48, 48));
    }
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
}
