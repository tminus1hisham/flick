import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flick/kit/choice.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/popover.dart';
import 'package:flick/kit/task_panel.dart';
import 'package:flick/screens/picture_fit.dart';
import 'package:flick/screens/player_tools.dart';
import 'package:flick/screens/volume.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => device.tv = false);

  testWidgets('tools detail replaces index, stays live, Back restores entry and outside dismiss consumes tap', (tester) async {
    final picture = ValueNotifier(BoxFit.contain);
    addTearDown(picture.dispose);
    var backgroundTaps = 0;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), shortcuts: tvShortcuts,
      home: Scaffold(body: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => backgroundTaps++,
        child: Stack(children: [Align(alignment: Alignment.bottomRight, child: Builder(builder: (anchor) => TextButton(
          onPressed: () => showFlickPopover<void>(anchor, (_) => PlayerToolsPanel(rows: [
            PictureFitRow(picture: picture, onChanged: (fit) => picture.value = fit),
            ToolRow(icon: Icons.bedtime, label: 'Sleep timer', child: const Text('Duration options')),
          ])), child: const Text('Tools'))))])))));
    await tester.tap(find.text('Tools')); await tester.pumpAndSettle();
    expect(find.text('Fill'), findsNothing);
    await tester.tap(find.text('Picture')); await tester.pumpAndSettle();
    expect(find.text('Sleep timer'), findsNothing);
    await tester.tap(find.text('Fill')); await tester.pumpAndSettle();
    expect(picture.value, BoxFit.cover);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
    expect(find.text('Sleep timer'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Picture');
    expect(find.text('Fill'), findsOneWidget); // summary, not a second choice group
    await tester.tap(find.text('Picture')); await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20)); await tester.pumpAndSettle();
    expect(find.byType(PlayerToolsPanel), findsNothing);
    expect(backgroundTaps, 0);
  });

  testWidgets('volume supports keys, buttons and screen reader without a stock slider', (tester) async {
    final handle = tester.ensureSemantics();
    final changes = StreamController<double>.broadcast(sync: true);
    addTearDown(changes.close);
    var volume = 60.0;
    void change(double value) { volume = value; changes.add(value); }
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(body: VolumePanel(
      stream: changes.stream, readVolume: () => volume, onChanged: change, onMute: () => change(volume == 0 ? 60 : 0)))));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); await tester.pump();
    expect(volume, 65);
    await tester.tap(find.byTooltip('Decrease volume')); await tester.pump();
    expect(volume, 60);
    final meter = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Volume');
    final node = tester.getSemantics(meter);
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pump(); expect(volume, 65);
    await tester.tap(find.byTooltip('Mute')); await tester.pump(); expect(volume, 0);
    expect(find.byType(Slider), findsNothing);
    handle.dispose();
  });

  testWidgets('house choices announce selection and retain a 48 dp activation target', (tester) async {
    final handle = tester.ensureSemantics();
    var activated = false;
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: Scaffold(body: FlickChoice(
      label: const Text('720p'), selected: true, onSelected: (_) => activated = true))));
    final data = tester.getSemantics(find.text('720p')).getSemanticsData();
    expect(data.flagsCollection.isSelected, Tristate.isTrue);
    expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(tester.getSize(find.byType(FlickChoice)).height, greaterThanOrEqualTo(48));
    await tester.tap(find.text('720p')); expect(activated, isTrue);
    handle.dispose();
  });

  testWidgets('long task details scroll while its decision stays visible at large text', (tester) async {
    tester.view.physicalSize = const Size(360, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
      home: Scaffold(body: FlickTaskPanel(title: 'Confirm action',
        details: [for (var i = 0; i < 30; i++) Text('A complete explanation $i')],
        actions: [TextButton(onPressed: () {}, child: const Text('Cancel'))]))));
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(find.text('Cancel')).dy, lessThanOrEqualTo(320));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -200)); await tester.pumpAndSettle();
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
