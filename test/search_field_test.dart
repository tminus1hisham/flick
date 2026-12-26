import 'package:flick/kit/search_field.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<TextEditingController> pump(
    WidgetTester tester, {
    ValueChanged<String>? onSubmitted,
    ValueChanged<String>? onChanged,
  }) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: flickTheme(),
      home: Scaffold(
        body: FlickSearchField(
          controller: controller,
          onSubmitted: onSubmitted,
          onChanged: onChanged,
        ),
      ),
    ));
    return controller;
  }

  double clearOpacity(WidgetTester tester) =>
      tester.widget<AnimatedOpacity>(find.ancestor(
        of: find.byTooltip('Clear search', skipOffstage: false),
        matching: find.byType(AnimatedOpacity),
      ).first).opacity;

  testWidgets('the clear button shows only with text and empties the field', (tester) async {
    final changes = <String>[];
    final controller = await pump(tester, onChanged: changes.add);
    expect(clearOpacity(tester), 0);
    expect(
      tester.widget<IgnorePointer>(find.ancestor(
        of: find.byTooltip('Clear search'),
        matching: find.byType(IgnorePointer),
      ).first).ignoring,
      isTrue,
      reason: 'an invisible clear button takes no taps',
    );

    await tester.enterText(find.byType(TextField), 'kid');
    await tester.pumpAndSettle();
    expect(clearOpacity(tester), 1);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);
    expect(changes.last, '', reason: 'an emptied field is reported like typing');
    expect(clearOpacity(tester), 0);
  });

  testWidgets('submitting from the keyboard reports the text', (tester) async {
    final submitted = <String>[];
    await pump(tester, onSubmitted: submitted.add);
    await tester.enterText(find.byType(TextField), 'dune');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(submitted, ['dune']);
    expect(tester.widget<TextField>(find.byType(TextField)).textInputAction, TextInputAction.search);
  });
}
