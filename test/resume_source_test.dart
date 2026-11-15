import 'dart:convert';

import 'package:flick/addons.dart';
import 'package:flick/anime.dart';
import 'package:flick/history.dart';
import 'package:flick/resume_source.dart';
import 'package:flick/skip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

AddonStream stream({String url = 'https://cdn.test/file?token=secret', String? hash, int? file,
    String? name = 'Server A', String? title = 'Release 1080p', String? filename}) => (
  name: name, title: title, infoHash: hash, fileIdx: file, url: hash == null ? url : null,
  externalUrl: null, trackers: [], filename: filename, headers: {'Authorization': 'secret'},
  subtitles: [], videoSize: null, videoHash: null, bingeGroup: null);

void main() {
  final addon = Addon({'id': 'a'}, 'https://addon.test/private-key', scopeId: 'local-provider');
  final other = Addon({'id': 'b'}, 'https://other.test', scopeId: 'other-provider');
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('per-episode server and millisecond checkpoint survive restart without transport secrets', () async {
    final history = ViewingHistory();
    await history.load();
    final source = addonResumeSource(stream(hash: 'ABC', file: 7), addon)!;
    await history.save(WatchProgress(type: 'series', videoId: 'tt1:1:2', title: 'Show', source: source,
      position: const Duration(milliseconds: 123456), duration: const Duration(minutes: 20)));
    final restored = ViewingHistory();
    await restored.load();
    expect(restored.entries.single.source, source);
    expect(restored.entries.single.position.inMilliseconds, 123456);
    final stored = (await SharedPreferences.getInstance()).getString('viewingHistory')!;
    expect(stored, isNot(contains('secret')));
    expect(stored, isNot(contains('https://')));
    expect(stored, isNot(contains('private-key')));
    expect(source.file, 7);
    expect(source.identity, 'abc');
  });

  test('malformed optional source preserves a usable legacy checkpoint', () {
    final json = WatchProgress(type: 'movie', videoId: 'tt1', title: 'Film',
      position: const Duration(seconds: 1), duration: const Duration(minutes: 20)).toJson();
    for (final value in [null, [], {'kind': 'torrent', 'identity': 2},
      {'kind': 'addon', 'identity': 'https://private.test'},
      {'kind': 'torrent', 'identity': 'abc', 'file': -1}]) {
      expect(WatchProgress.fromJson({...json, 'source': value}).source, isNull);
    }
  });

  test('fresh signed URL and headers do not change the saved HTTP server identity', () {
    final before = stream(), after = stream(url: 'https://new-cdn.test/fresh?token=new');
    final saved = addonResumeSource(before, addon)!;
    expect(resumeAddon([after], addon, saved), after);
    expect(resumeAddon([after], other, saved), isNull);
    expect(resumeAddon([after, after], addon, saved), isNull);
    expect(resumeAddon([stream(name: 'Server B')], addon, saved), isNull);
    expect(jsonEncode(saved.toJson()), isNot(contains('secret')));
  });

  test('a bare URL or URL-bearing release metadata is not a persistent server identity', () {
    expect(addonResumeSource(stream(name: null, title: null), addon), isNull);
    expect(addonResumeSource(stream(title: 'https://private.test/key'), addon), isNull);
  });

  test('a torrent never substitutes another provider, hash or explicitly different file', () {
    final saved = addonResumeSource(stream(hash: 'ABC', file: 7), addon)!;
    expect(resumeAddon([stream(hash: 'abc', file: 7)], addon, saved), isNotNull);
    expect(resumeAddon([stream(hash: 'abc', file: 8)], addon, saved), isNull);
    expect(resumeAddon([stream(hash: 'def', file: 7)], addon, saved), isNull);
    expect(resumeAddon([stream(hash: 'abc', file: 7)], other, saved), isNull);
  });

  test('Miruro identity includes provider, language, server, quality and format but no URL', () {
    const AnimeVariant variant = (provider: 'p', language: 'dub', streams: [], downloads: [], subtitles: []);
    const AnimeLink link = (url: 'https://cdn.test/secret', quality: '1080p', server: 's',
      kind: AnimeLinkKind.hls, headers: {'Authorization': 'secret'});
    final saved = miruroResumeSource(variant, link);
    expect(saved, ResumeSource.read(saved.toJson()));
    expect(saved.identity, '["dub","s","1080p","hls"]');
    expect(jsonEncode(saved.toJson()), isNot(contains('secret')));
  });

  test('explicit resume suppresses only the containing segment, keeping manual skip and later auto skip', () {
    const segments = (intro: (start: Duration.zero, end: Duration(seconds: 60), confidence: 1.0),
      recap: (start: Duration(seconds: 65), end: Duration(seconds: 80), confidence: 1.0),
      outro: null, postCredits: false);
    final tracker = SkipTracker(segments, auto: true, resume: const Duration(milliseconds: 12345));
    expect(tracker.position(const Duration(milliseconds: 12345)), isNull);
    expect(tracker.offer(const Duration(seconds: 13), const Duration(minutes: 20)), SkipKind.intro);
    expect(tracker.position(const Duration(seconds: 59)), isNull);
    expect(tracker.position(const Duration(seconds: 61)), isNull);
    expect(tracker.position(const Duration(seconds: 65)), SkipKind.recap);
  });
}
