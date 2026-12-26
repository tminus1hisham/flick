import 'dart:ui' as ui;

import 'package:flick/kit/download_button.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/kit/toggle.dart';
import 'package:flick/screens/desktop_pip.dart';
import 'package:flick/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Windows rejects an accessibility update for a node outside the tree, and one rejection silences Narrator until Flick
/// restarts (accessibility_bridge.cc never clears the error). Widget tests don't notice, so this replays the updates.
class _Binding extends AutomatedTestWidgetsFlutterBinding {
  final tree = <int, List<int>>{};
  final orphans = <String>[];
  int updates = 0;

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() => _Recorder(super.createSemanticsUpdateBuilder(), this);
}

class _Recorder implements ui.SemanticsUpdateBuilder {
  _Recorder(this.real, this.binding);
  final ui.SemanticsUpdateBuilder real;
  final _Binding binding;
  final nodes = <int, List<int>>{};

  @override
  ui.SemanticsUpdate build() {
    final tree = binding.tree..addAll(nodes);
    final reached = <int>{};
    void walk(int id) {
      if (reached.add(id)) tree[id]?.forEach(walk);
    }
    walk(0);
    binding.updates++;
    binding.orphans.addAll([for (final id in nodes.keys) if (!reached.contains(id)) 'node $id']);
    tree.removeWhere((id, _) => !reached.contains(id));
    return real.build();
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #updateNode) {
      nodes[call.namedArguments[#id] as int] = List.of(call.namedArguments[#childrenInTraversalOrder] as List<int>);
      return Function.apply(real.updateNode, const [], call.namedArguments);
    }
    if (call.memberName == #updateCustomAction) return Function.apply(real.updateCustomAction, const [], call.namedArguments);
    return super.noSuchMethod(call);
  }
}

void main() {
  final binding = _Binding();
  setUp(() {
    binding.tree.clear();
    binding.orphans.clear();
    binding.updates = 0;
  });

  void expectWhole() {
    expect(binding.updates, greaterThan(0));
    expect(binding.orphans, isEmpty);
  }

  testWidgets('a button with a tooltip', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: false), home: Scaffold(
      body: FlickButton.icon(Icons.close, label: 'Close', tooltip: 'Close', onPressed: () {}))));
    expect(tester.getSemantics(find.bySemanticsLabel('Close')), matchesSemantics(label: 'Close', isButton: true,
      hasEnabledState: true, isEnabled: true, isFocusable: true, hasTapAction: true, hasFocusAction: true));
    expectWhole();
  });

  testWidgets('hovering each of several controls in a row', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: false), home: Scaffold(body: Row(children: [
      FlickButton.icon(Icons.close, label: 'One', tooltip: 'One', onPressed: () {}),
      FlickButton.icon(Icons.close, label: 'Two', tooltip: 'Two', toggled: true, onPressed: () {}),
      DownloadButton(label: 'Three', progress: null, done: false, onPressed: () {}),
      ToggleAction(icon: Icons.add, onIcon: Icons.check, label: 'Four', onLabel: 'Four', on: false, onPressed: () async => true),
    ]))));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(700, 10));
    for (final label in ['One', 'Two', 'Three', 'Four']) {
      await mouse.moveTo(tester.getCenter(find.byTooltip(label)));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.text(label, findRichText: true), findsOneWidget);
    }
    expectWhole();
  });

  testWidgets('controls that hide while a tooltip is up', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: true), home: Scaffold(body: DesktopPipControls(
      playing: true, failed: false, position: Duration.zero, duration: const Duration(hours: 1), pending: 0,
      onToggle: () {}, onExpand: () {}, onClose: () {}, onDrag: () {}, onResize: (_) {}, onNudge: (_) {}, onSeek: (_) {}))));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.byTooltip('Pause')));
    await mouse.moveBy(const Offset(1, 0));
    // Real frames: the order the fades and the tooltip start in is the point.
    Future<void> frames(int ms) async {
      for (var t = 0; t < ms; t += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    await frames(1000);
    expect(find.text('Pause', findRichText: true), findsOneWidget, reason: 'the tooltip is up');
    await frames(2000);
    expect(find.text('Pause', findRichText: true), findsNothing);
    expectWhole();
  });
}
