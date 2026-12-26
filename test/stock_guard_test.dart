// The stock-widget guard (design/stock-spec.md §6): screens and kit use FlickButton / FlickNotice, never Material's
// stock buttons, list tiles, cards or the retired notice widgets. gates.py has no hook for custom patterns, so this
// test is the check. An exception needs `// stock:allow <reason>` on its line (only media_kit's own bars today).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _banned = RegExp(r'\b(TextButton|FilledButton|OutlinedButton|ElevatedButton|IconButton)(\.\w+)?\s*\(|'
    r'\bListTile\s*\(|\bInkWell\s*\(|\bCard\s*\(|\bTvActionButton\s*\(|\bCatalogNotice\s*\(|\bTvNotice\s*\(|\bInlineFailure\s*\(');
final _allow = RegExp(r'//\s*stock:allow media_kit bar');

void main() {
  test('no stock Material buttons, tiles, cards or retired notices in lib/screens and lib/kit', () {
    final hits = <String>[];
    for (final dir in ['lib/screens', 'lib/kit']) {
      for (final file in Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final code = lines[i].trimLeft();
          if (code.startsWith('//')) continue;
          if (_banned.hasMatch(lines[i]) && !_allow.hasMatch(lines[i])) hits.add('${file.path}:${i + 1}: ${code.trim()}');
        }
      }
    }
    expect(hits, isEmpty, reason: 'Use FlickButton / FlickNotice (lib/kit/pressable.dart, lib/kit/notice.dart):\n'
        '${hits.join('\n')}');
  });

  test('the guard catches a stock button and honours a reasoned allow', () {
    expect(_banned.hasMatch('child: TextButton(onPressed: f, child: x)'), isTrue);
    expect(_banned.hasMatch('IconButton.styleFrom('), isTrue);
    expect(_banned.hasMatch('FlickButton(label, onPressed: f)'), isFalse);
    expect(_allow.hasMatch('IconButton(  // stock:allow media_kit bar'), isTrue);
    expect(_allow.hasMatch('IconButton(  // stock:allow'), isFalse);
    expect(_allow.hasMatch('InkWell( // stock:allow poster/row ripple, follow-up'), isFalse);
  });
}
