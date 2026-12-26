// The stock-widget guard (design/stock-spec.md §6): screens and kit use FlickButton / FlickNotice, never Material's
// stock buttons, list tiles, cards or the retired notice widgets. gates.py has no hook for custom patterns, so this
// test is the check. An exception needs `// stock:allow <reason>` on its line (only media_kit's own bars today).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _banned = RegExp(r'\b(TextButton|FilledButton|OutlinedButton|ElevatedButton|IconButton)(\.\w+)?\s*\(|'
    r'\bListTile\s*\(|\bInkWell\s*\(|\bCard\s*\(|\bTvActionButton\s*\(|\bCatalogNotice\s*\(|\bTvNotice\s*\(|\bInlineFailure\s*\(');
final _allow = RegExp(r'//\s*stock:allow media_kit bar');
// A hand-built button must be a FlickButton. Cards, rows, chips and toggles keep FocusFrame.button and say so.
final _frameButton = RegExp(r'FocusFrame\.button\(');
final _frameAllow = RegExp(r'//\s*stock:allow\s+\S');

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

  test('no FocusFrame.button in lib/screens without a stock:allow row/card/chip reason', () {
    final hits = <String>[];
    for (final file in Directory('lib/screens').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (_frameButton.hasMatch(lines[i]) && !_frameAllow.hasMatch(lines[i])) hits.add('${file.path}:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(hits, isEmpty, reason: 'A control that acts as a button is a FlickButton / FlickButton.icon; a card, row, chip or toggle '
        'keeps FocusFrame.button with `// stock:allow row|card|chip|toggle`:\n'
        '${hits.join('\n')}');
  });

  test('the guard catches a stock button and honours a reasoned allow', () {
    expect(_banned.hasMatch('child: TextButton(onPressed: f, child: x)'), isTrue);
    expect(_banned.hasMatch('IconButton.styleFrom('), isTrue);
    expect(_banned.hasMatch('FlickButton(label, onPressed: f)'), isFalse);
    expect(_allow.hasMatch('IconButton(  // stock:allow media_kit bar'), isTrue);
    expect(_allow.hasMatch('IconButton(  // stock:allow'), isFalse);
    expect(_frameButton.hasMatch('child: FocusFrame.button(onActivate: f,'), isTrue);
    expect(_frameButton.hasMatch('FocusFrame(child: x)'), isFalse);
    expect(_allow.hasMatch('InkWell( // stock:allow poster/row ripple, follow-up'), isFalse);
  });
}
