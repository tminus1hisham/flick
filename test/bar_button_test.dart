import 'package:flick/kit/bar_button.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FocusNode node;
  var presses = 0;
  setUp(() { node = FocusNode(); presses = 0; });
  tearDown(() async => node.dispose());

  Future<void> pump(WidgetTester tester, {bool enabled = true, bool open = false, bool still = false}) =>
    tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Center(child: PlayerBarButton(icon: Icons.tune, label: 'Tools', focusNode: node, open: open,
        onPressed: enabled ? () => presses++ : null)))));
  Color? iconColor(WidgetTester tester) => tester.widget<Icon>(find.byIcon(Icons.tune)).color;
  final slashes = find.byType(SlashMarker);
  final painted = find.byWidgetPredicate((w) => w is CustomPaint && (w.foregroundPainter is FocusTint || w.foregroundPainter is FocusRing));

  testWidgets('rest is quiet; hover brightens with no box and no growth', (tester) async {
    await pump(tester);
    expect(iconColor(tester), FlickTokens.textSecondary);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(PlayerBarButton)));
    await tester.pumpAndSettle();
    expect(iconColor(tester), FlickTokens.textPrimary);
    expect(painted, findsNothing);
    expect(tester.widget<AnimatedScale>(find.descendant(of: find.byType(FocusFrame), matching: find.byType(AnimatedScale)).first).scale, 1);
    expect(tester.getSize(find.byType(PlayerBarButton)), const Size(48, 48));
    await mouse.removePointer();
  });

  testWidgets('a mouse press dips the icon, activates, and leaves no marker behind', (tester) async {
    await pump(tester);
    final mouse = await tester.startGesture(tester.getCenter(find.byType(PlayerBarButton)), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final dip = find.ancestor(of: find.byIcon(Icons.tune), matching: find.byType(AnimatedScale)).first;
    expect(tester.widget<AnimatedScale>(dip).scale, 0.92);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(presses, 1);
    expect(node.hasFocus, isTrue, reason: 'a click still moves keyboard focus');
    expect(slashes, findsNothing);
    expect(painted, findsNothing);
    expect(tester.widget<AnimatedScale>(dip).scale, 1);
  });

  testWidgets('keyboard focus shows two slashes; the next click hides them', (tester) async {
    await pump(tester);
    node.requestFocus();
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(slashes, findsNWidgets(2));
    expect(iconColor(tester), FlickTokens.textPrimary);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 1);
    await tester.tap(find.byType(PlayerBarButton), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(slashes, findsNothing);
  });

  testWidgets('reduced motion: no dip, a dimmer icon while pressed', (tester) async {
    await pump(tester, still: true);
    final mouse = await tester.startGesture(tester.getCenter(find.byType(PlayerBarButton)), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.widget<AnimatedScale>(find.ancestor(of: find.byIcon(Icons.tune), matching: find.byType(AnimatedScale)).first).scale, 1);
    expect(iconColor(tester), FlickTokens.textPrimary.withValues(alpha: 0.8));
    await mouse.up();
  });

  testWidgets('disabled is dim and never marked; open carries one short slash', (tester) async {
    await pump(tester, enabled: false);
    expect(iconColor(tester), FlickTokens.textSecondary.withValues(alpha: 0.38));
    node.requestFocus();
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(slashes, findsNothing);
    await pump(tester, open: true);
    await tester.tap(find.byType(PlayerBarButton), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(slashes, findsOneWidget);
    expect(tester.getRect(slashes).height, moreOrLessEquals(8));
  });
}
