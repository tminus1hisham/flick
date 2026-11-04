import 'dart:convert';

import 'package:flick/live/aes_ctr.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> hex(String s) => [for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)];
String unhex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  const iv = 'f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff';
  const plain = '6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51'
      '30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710';

  test('NIST SP 800-38A F.5.5 CTR-AES256', () {
    expect(unhex(aesCtr(hex('603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4'), hex(iv), hex(plain))),
      '601ec313775789a5b7a7f504bbf3d228f443e3ca4d62b59aca84e990cacaf5c5'
      '2b0930daa23de94ce87017ba2d84988ddfc9c58db67aada613c2dd08457941a6');
  });

  test('NIST SP 800-38A F.5.1 CTR-AES128', () {
    expect(unhex(aesCtr(hex('2b7e151628aed2a6abf7158809cf4f3c'), hex(iv), hex(plain))),
      '874d6191b620e3261bef6864990db6ce9806f66b7970fdff8617187bb9fffdff'
      '5ae4df3edbd5d35e5b4f09020db03eab1e031dda2fbe03d1792170a0f3009cee');
  });

  test('matches Java AES/CTR/NoPadding with the FCTV session key, including a partial final block', () {
    // Reference tokens from javax.crypto with Fctv.kt's key/IV (.scratch/Seal.java), Base64 before URL encoding.
    String seal(String session) => base64.encode(aesCtr(ascii.encode('a7981cc9eb2f4d19dcfea57b101ecd89'),
      ascii.encode('8017d3a8f1400d2f'), utf8.encode(session)));
    expect(seal('session'), 'ZhM42OnLdw==');
    expect(seal('rb-0d3c8e1f6a9b4c2d-1730700000-ID-AS-foth'), 'ZxRmm+SXev7O7DMukuJsnTiB3Y/Tgir+ayWqxqFODUmG+8H9HRYFTtI=');
  });
}
