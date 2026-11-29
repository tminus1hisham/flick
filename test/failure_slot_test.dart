import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flick/screens/playback_failure.dart';
import 'package:flick/theme.dart';

void main() {
  testWidgets('FailureSlot exits in place: same element, ease-out fade, no re-announce, then gone', (tester) async {
    final handle = tester.ensureSemantics();
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: flickTheme(),
      home: Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (_, s, _) => FailureSlot(
            show: s,
            failure: () => PlaybackFailure(cause: 'Failed', retrying: false, onRetry: () {}),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    final before = tester.element(find.byType(PlaybackFailure));
    // Effective opacity: product of every FadeTransition above the block.
    double opacity() => find
        .ancestor(of: find.byType(PlaybackFailure), matching: find.byType(FadeTransition))
        .evaluate()
        .map((e) => (e.widget as FadeTransition).opacity.value)
        .fold(1.0, (a, b) => a * b);
    int liveRegions() {
      var n = 0;
      void walk(SemanticsNode node) {
        if (node.getSemanticsData().flagsCollection.isLiveRegion) n++;
        node.visitChildren((c) { walk(c); return true; });
      }
      walk(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
      return n;
    }
    final lives = liveRegions();
    expect(lives, greaterThan(0));

    show.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.element(find.byType(PlaybackFailure)), same(before));
    expect(opacity(), greaterThanOrEqualTo(0.9));
    expect(liveRegions(), lessThanOrEqualTo(lives));

    await tester.pump(const Duration(milliseconds: 60));
    expect(opacity(), lessThanOrEqualTo(0.35));
    expect(liveRegions(), lessThanOrEqualTo(lives));

    await tester.pump(FlickTokens.noticeExit);
    expect(find.byType(PlaybackFailure), findsNothing);
    handle.dispose();
  });
}
