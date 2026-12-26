import 'dart:async';
import 'dart:io';

import 'package:flick/addons.dart';
import 'package:flick/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('friendlyError turns network failures into sentences', () {
    expect(friendlyError(const SocketException('down')), contains("Couldn't reach this addon"));
    expect(friendlyError(TimeoutException('slow')), contains('took too long'));
    final messages = {
      AddonError.timeout: 'This addon took too long to respond. Try again.',
      AddonError.unreachable: "Couldn't reach this addon. Check your connection or try again later.",
      AddonError.server: "The addon's server had a problem. Try again in a moment.",
      AddonError.invalid: 'This addon returned an invalid response.',
      AddonError.duplicate: 'This addon is already added.',
    };
    expect(friendlyNotice(AddonException(AddonError.timeout)), (sentence: "Couldn't reach this addon", cause: 'It took too long to respond.'));
    for (final entry in messages.entries) {
      expect(friendlyError(AddonException(entry.key)), entry.value);
    }
  });
}
