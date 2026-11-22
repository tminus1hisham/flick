import 'dart:async';

import 'package:flick/player_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the next episode waits for the last player to release its video output', (tester) async {
    final teardown = Completer<void>();
    retirePlayer(teardown.future);
    var settled = false;
    unawaited(playersSettled().then((_) => settled = true));
    await tester.pump();
    await tester.pump();
    expect(settled, isFalse, reason: 'the old decoder and texture are still going');
    teardown.complete();
    await tester.pump();
    await tester.pump();
    expect(settled, isTrue);
  });

  testWidgets('a teardown that fails or hangs never holds the next episode back for long', (tester) async {
    retirePlayer(Future<void>.error(StateError('dispose failed')));
    retirePlayer(Completer<void>().future);
    var settled = false;
    unawaited(playersSettled(limit: const Duration(seconds: 3)).then((_) => settled = true));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(settled, isFalse);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(settled, isTrue);
  });
}
