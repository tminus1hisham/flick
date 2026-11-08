import 'dart:convert';
import 'dart:io';

import 'package:flick/live/roots.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the bundled Mozilla roots parse and include the root the live CDN chains to', () {
    expect(() => SecurityContext(withTrustedRoots: false).setTrustedCertificatesBytes(utf8.encode(mozillaRoots)),
        returnsNormally);
    expect('-----BEGIN CERTIFICATE-----'.allMatches(mozillaRoots).length, greaterThan(100));
    // SSL.com TLS ECC Root CA 2022, which the 2026-11 Windows root store lacked.
    expect(mozillaRoots, contains('MIICOjCCAcCgAwIBAgIQFAP1q/s3ixdAW+JDsqXRxDAKBggqhkjOPQQDAzBOMQswCQYDVQQGEwJV'));
  });
}
