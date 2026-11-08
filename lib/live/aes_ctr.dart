import 'dart:typed_data';

/// AES (FIPS-197) forward cipher in CTR mode, matching Java's `AES/CTR/NoPadding`:
/// the whole 16-byte counter block increments big-endian. CTR never needs the inverse cipher.
Uint8List aesCtr(List<int> key, List<int> iv, List<int> data) {
  if (iv.length != 16 || !const [16, 24, 32].contains(key.length)) throw ArgumentError('Invalid AES key or IV');
  final rounds = key.length ~/ 4 + 6, w = _expand(key, rounds);
  final counter = Uint8List.fromList(iv), block = Uint8List(16), out = Uint8List(data.length);
  for (var i = 0; i < data.length; i++) {
    if (i % 16 == 0) {
      block.setAll(0, counter);
      _encrypt(w, rounds, block);
      for (var j = 15; j >= 0; j--) {
        counter[j] = (counter[j] + 1) & 255;
        if (counter[j] != 0) break;
      }
    }
    out[i] = data[i] ^ block[i % 16];
  }
  return out;
}

final Uint8List _sbox = () {
  // p walks GF(2^8)* by multiplying with 3, q by its inverse; the S-box is the affine map of 1/p.
  final box = Uint8List(256);
  var p = 1, q = 1;
  int rotl(int x, int n) => ((x << n) | (x >> (8 - n))) & 255;
  do {
    p = (p ^ (p << 1) ^ ((p & 128) != 0 ? 0x1b : 0)) & 255;
    q ^= q << 1;
    q ^= q << 2;
    q ^= q << 4;
    q &= 255;
    if ((q & 128) != 0) q ^= 0x09;
    box[p] = q ^ rotl(q, 1) ^ rotl(q, 2) ^ rotl(q, 3) ^ rotl(q, 4) ^ 0x63;
  } while (p != 1);
  box[0] = 0x63;
  return box;
}();

int _xtime(int b) => ((b << 1) ^ ((b & 128) != 0 ? 0x1b : 0)) & 255;

Uint8List _expand(List<int> key, int rounds) {
  final nk = key.length ~/ 4, w = Uint8List(16 * (rounds + 1))..setAll(0, key);
  var rcon = 1;
  for (var i = nk; i < 4 * (rounds + 1); i++) {
    var t = w.sublist(4 * i - 4, 4 * i);
    if (i % nk == 0) {
      t = Uint8List.fromList([_sbox[t[1]] ^ rcon, _sbox[t[2]], _sbox[t[3]], _sbox[t[0]]]);
      rcon = _xtime(rcon);
    } else if (nk > 6 && i % nk == 4) {
      t = Uint8List.fromList([for (final b in t) _sbox[b]]);
    }
    for (var j = 0; j < 4; j++) {
      w[4 * i + j] = w[4 * (i - nk) + j] ^ t[j];
    }
  }
  return w;
}

void _encrypt(Uint8List w, int rounds, Uint8List s) {
  void addKey(int round) {
    for (var i = 0; i < 16; i++) {
      s[i] ^= w[16 * round + i];
    }
  }
  addKey(0);
  for (var round = 1; round <= rounds; round++) {
    // SubBytes + ShiftRows: byte (row r, column c) sits at 4c + r and moves left by r columns.
    final t = Uint8List.fromList(s);
    for (var c = 0; c < 4; c++) {
      for (var r = 0; r < 4; r++) {
        s[4 * c + r] = _sbox[t[4 * ((c + r) % 4) + r]];
      }
    }
    if (round != rounds) {
      for (var c = 0; c < 16; c += 4) {
        final a0 = s[c], a1 = s[c + 1], a2 = s[c + 2], a3 = s[c + 3], x = a0 ^ a1 ^ a2 ^ a3;
        s[c] = a0 ^ x ^ _xtime(a0 ^ a1);
        s[c + 1] = a1 ^ x ^ _xtime(a1 ^ a2);
        s[c + 2] = a2 ^ x ^ _xtime(a2 ^ a3);
        s[c + 3] = a3 ^ x ^ _xtime(a3 ^ a0);
      }
    }
    addKey(round);
  }
}
