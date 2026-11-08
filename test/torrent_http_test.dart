// Port of android/app/src/test/kotlin/dev/local/flick/HttpTest.kt.
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flick/torrent_http.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseRange forms', () {
    expect(parseRange(null, 100), const FullRange());
    expect(parseRange('bytes=10-19', 100), const PartRange(10, 19));
    expect(parseRange('bytes=10-', 100), const PartRange(10, 99));
    expect(parseRange('bytes=-10', 100), const PartRange(90, 99));
    expect(parseRange('bytes=-500', 100), const PartRange(0, 99));
    expect(parseRange('bytes=95-500', 100), const PartRange(95, 99));
    expect(parseRange(' bytes=5-5 ', 100), const PartRange(5, 5));
  });

  test('parseRange ignores malformed and multi-range', () {
    expect(parseRange('bytes=0-1,5-6', 100), const FullRange());
    expect(parseRange('items=0-1', 100), const FullRange());
    expect(parseRange('bytes=20-10', 100), const FullRange());
    expect(parseRange('bytes=-', 100), const FullRange());
    expect(parseRange('bytes=99999999999999999999-', 100), const FullRange());
  });

  test('parseRange unsatisfiable', () {
    expect(parseRange('bytes=100-', 100), const UnsatisfiableRange());
    expect(parseRange('bytes=-0', 100), const UnsatisfiableRange());
    expect(parseRange('bytes=0-', 0), const UnsatisfiableRange());
    expect(parseRange('bytes=-5', 0), const UnsatisfiableRange());
  });

  test('response heads', () {
    expect(responseHead(const FullRange(), 100, 'video/mp4'),
        'HTTP/1.1 200 OK\r\nContent-Type: video/mp4\r\nContent-Length: 100\r\nAccept-Ranges: bytes\r\n'
        'Connection: close\r\n\r\n');
    final partial = responseHead(const PartRange(10, 19), 100, 'video/mp4');
    expect(partial, startsWith('HTTP/1.1 206 Partial Content\r\n'));
    expect(partial, allOf(contains('Content-Length: 10\r\n'), contains('Content-Range: bytes 10-19/100\r\n')));
    final bad = responseHead(const UnsatisfiableRange(), 100, 'video/mp4');
    expect(bad, allOf(startsWith('HTTP/1.1 416 '), contains('Content-Length: 0\r\n')));
    expect(bad, contains('Content-Range: bytes */100\r\n'));
    expect(responseHead(const FullRange(), 0, 'x'), contains('Content-Length: 0\r\n'));
  });

  test('chunk handles a file starting mid-piece', () {
    // pieces of 100; file starts at torrent offset 250 (inside piece 2, at 50)
    int size(int _) => 100;
    expect(chunk(250, 0, 999, 100, size), (piece: 2, start: 50, len: 50));
    expect(chunk(250, 50, 999, 100, size), (piece: 3, start: 0, len: 100));
    expect(chunk(250, 60, 60, 100, size), (piece: 3, start: 10, len: 1)); // single byte
    expect(chunk(250, 20, 24, 100, size), (piece: 2, start: 70, len: 5)); // range ends inside the piece
  });

  test('chunk stops at a short final piece', () {
    expect(chunk(0, 410, 10000, 100, (p) => p == 4 ? 30 : 100), (piece: 4, start: 10, len: 20));
  });

  test('pieceRange covers the file', () {
    expect(pieceRange(250, 100, 100), (2, 3));
    expect(pieceRange(250, 50, 100), (2, 2));
    expect(pieceRange(0, 1, 100), (0, 0));
    expect(pieceRange(250, 0, 100), isNull);
  });

  test('sha1 spans files and padding', () async {
    final dir = await Directory.systemTemp.createTemp('httptest');
    try {
      final a = File('${dir.path}/a')..writeAsBytesSync(List.generate(300, (i) => i & 0xff));
      final b = File('${dir.path}/b')..writeAsBytesSync(List.generate(50, (i) => (i * 3) & 0xff));
      final slices = [Slice(a.path, 200, 100), const Slice(null, 0, 7), Slice(b.path, 0, 50)];
      final expected = sha1.convert([...a.readAsBytesSync().sublist(200, 300), ...Uint8List(7), ...b.readAsBytesSync()]);
      expect(await sha1Slices(slices, () => false), expected.bytes);
      expect(await sha1Slices([Slice(b.path, 40, 20)], () => false), isNull); // short file
      expect(await sha1Slices([Slice(a.path, 0, 10)], () => true), isNull); // cancelled
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('mime by extension', () {
    expect(mimeOf('Show.S01E01.MKV'), 'video/x-matroska');
    expect(mimeOf('readme'), 'application/octet-stream');
  });

  test('window clamps both ends and keeps two', () {
    const mib = 1 << 20;
    expect(window(0, 1 << 20), 8); // 8 MiB floor
    expect(window(100 * mib, 1 << 20), 64); // 64 MiB ceiling
    expect(window(mib, 1 << 20), 30); // 30 s at 1 MiB/s
    expect(window(mib, 4 << 20), 8); // 30 MiB of 4 MiB pieces rounds up
    expect(window(0, 32 << 20), 2); // one piece would cover 8 MiB; at least 2
  });

  const mib = 1 << 20;

  test('schedule skips had pieces and spaces deadlines by bitrate', () {
    // 1 MiB pieces at 2 MiB/s: the player reaches each piece 500 ms after the one before.
    expect(schedule(10, 13, mib, 2 * mib, 0, (p) => p == 11, {}), [(10, 0), (12, 1000), (13, 1500)]);
    // Bounded by the window (30 pieces at 1 MiB/s), not the file's end.
    expect(schedule(0, 1000, mib, mib, 0, (_) => false, {}).last.$1, 30);
  });

  test('schedule never postpones an existing deadline', () {
    final due = {10: 0, 11: 500, 12: 1000, 13: 1500}; // set at 0 ms
    expect(schedule(10, 13, mib, 2 * mib, 500, (_) => false, due), isEmpty);
  });

  test('schedule moves a deadline earlier', () {
    // The bitrate doubles: 11–13 come due sooner; 10 stays as it was.
    final due = {10: 0, 11: 500, 12: 1000, 13: 1500};
    expect(schedule(10, 13, mib, 4 * mib, 0, (_) => false, due), [(11, 250), (12, 500), (13, 750)]);
  });

  test('isSeek only outside the window', () {
    expect(isSeek(15, 10, 30, 1000), isFalse); // inside
    expect(isSeek(9, 10, 30, 1000), isFalse); // behind by one
    expect(isSeek(40, 10, 30, 1000), isFalse); // window's end
    expect(isSeek(500, 10, 30, 1000), isTrue); // far ahead
    expect(isSeek(8, 10, 30, 1000), isTrue); // back
  });

  test('a tail probe is never a seek', () {
    expect(isSeek(1000, 10, 30, 1000), isFalse); // the last piece
    expect(isSeek(999, 10, 30, 1000), isFalse);
    expect(isSeek(998, 10, 30, 1000), isTrue);
  });
}
