import 'package:flick/diagnostics.dart';
import 'package:flick/history.dart';
import 'package:flutter_test/flutter_test.dart';

String _report({String? current, String? previous, bool logs = true, WatchProgress? last, bool noLast = false}) => buildReport(
  version: '1.0.2', platform: 'windows', osVersion: 'Windows 11', tv: false, speed: 5 * 1024 * 1024,
  sources: [(name: 'Cinemeta', base: 'https://v3-cinemeta.strem.io'), (name: 'Mine', base: 'https://user.example/SECRETCONFIG')],
  last: noLast ? null : last ?? const WatchProgress(type: 'series', videoId: 'tt123:4:2', title: 'Some Show',
    source: ResumeSource('torrent', 'abcdef0123456789', provider: 'Torrentio'),
    position: Duration(minutes: 12, seconds: 5), duration: Duration(minutes: 40)),
  currentLog: current, previousLog: previous, logsApply: logs);

void main() {
  test('names version, platform, sources by host and the last played source', () {
    final r = _report(current: 'ok');
    expect(r, contains('Version: 1.0.2'));
    expect(r, contains('Platform: windows (Windows 11)'));
    expect(r, contains('Connection speed: 5.0 MB/s'));
    expect(r, contains('- Cinemeta (v3-cinemeta.strem.io)'));
    expect(r, contains('- Mine (user.example)'));
    expect(r, isNot(contains('SECRETCONFIG')));
    expect(r, contains('tt123:4:2'));
    expect(r, contains('12:05 of 40:00'));
    expect(r, contains('torrent abcdef0123456789 via Torrentio'));
  });

  test('redacts query strings and addresses from the log but keeps host and path', () {
    final r = _report(current: 'GET https://cdn.example/a/b.m3u8?token=abc&x=1 ok\npeer 192.168.1.20 up');
    expect(r, contains('https://cdn.example/a/b.m3u8 ok'));
    expect(r, isNot(contains('token=abc')));
    expect(r, isNot(contains('192.168.1.20')));
  });

  test('keeps only the tail of a large log, from a whole line', () {
    final r = _report(current: '${List.generate(50000, (i) => 'line $i').join('\n')}\nlast line');
    expect(r, contains('last line'));
    expect(r, isNot(contains('line 0\n')));
    expect(r.length, lessThan(currentLogBytes + previousLogBytes + 2000));
  });

  test('says when a log is missing, and has no log sections off Windows', () {
    expect(_report(), contains('--- flick.log (last 200 KB) ---\nNot found.'));
    expect(_report(current: 'x', previous: 'older'), contains('older'));
    expect(_report(logs: false), isNot(contains('flick.log')));
  });

  test('handles nothing played and an unknown speed', () {
    expect(_report(noLast: true), contains('nothing yet'));
  });
}
