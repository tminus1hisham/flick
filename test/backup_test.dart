import 'dart:convert';
import 'dart:io';

import 'package:flick/addons.dart';
import 'package:flick/backup.dart';
import 'package:flick/companion.dart' show companionStorageKey;
import 'package:flick/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _secret = 'https://torrentio.example/realdebrid=SECRETKEY';

Map<String, Object?> _source(String id, {String url = '$_secret/manifest.json', Object? scopeId = 'local-1'}) => {
  'url': url,
  'scopeId': scopeId,
  'manifest': {'id': id, 'name': 'Source $id', 'resources': <Object>[]},
};

String _file(Map<String, Object?> data, {int version = 1, Object? app = 'flick', bool? sourcesLeftOut}) => jsonEncode({
  'app': app,
  'version': version,
  'created': '2026-11-06T09:30:00.000Z',
  'sourcesLeftOut': ?sourcesLeftOut,
  'data': data,
});

Future<void> _start(Map<String, Object> stored) async {
  SharedPreferences.setMockInitialValues(stored);
  SharedPreferences.resetStatic();
  await settings.load();
  addons = Addons();
  await addons.load();
  await saved.load();
  await history.load();
  await movieQueue.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('preference keys', () {
    test('every preference key in lib/ is either backed up or deliberately left out', () {
      final call = RegExp(r"""[pP]refs[?!]*\.(?:get|set|remove)\w*\(([^,)]*)""");
      final literal = RegExp(r"""'(\w+)'""");
      final found = <String>{};
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        for (final match in call.allMatches(file.readAsStringSync())) {
          found.addAll(literal.allMatches(match.group(1)!).map((m) => m.group(1)!));
        }
      }
      expect(found, contains('autoplayNext'), reason: 'The scan found nothing, so it proves nothing.');
      final unknown = found.difference({...backupKeys.keys, ...deviceOnlyKeys});
      expect(unknown, isEmpty, reason: 'New preference keys. Add each to backupKeys (with its type) or deviceOnlyKeys in lib/backup.dart.');
    });

    test('no key is both backed up and device-only', () {
      expect(backupKeys.keys.toSet().intersection(deviceOnlyKeys), isEmpty);
    });

    test('companion keys and credentials cannot enter a restored backup', () {
      expect(deviceOnlyKeys, contains(companionStorageKey));
      expect(parseBackup(_file({companionStorageKey: '{"token":"secret","enabled":true}'})).values, isEmpty);
    });
  });

  group('parseBackup', () {
    test('rejects what is not a Flick backup', () {
      for (final text in ['not json', '[]', '{}', _file({}, app: 'other'), _file({}, version: 0),
          jsonEncode({'app': 'flick', 'version': 1}), jsonEncode({'app': 'flick', 'version': '1', 'data': {}})]) {
        expect(() => parseBackup(text), throwsA(isA<BackupException>().having((e) => e.error, 'error', BackupError.invalid)), reason: text);
      }
    });

    test('a later version reads as too new, not as damaged', () {
      expect(() => parseBackup(_file({}, version: backupVersion + 1)), throwsA(isA<BackupException>().having((e) => e.error, 'error', BackupError.tooNew)));
    });

    test('ignores unknown and device-only keys, and drops a known key of the wrong type', () {
      final backup = parseBackup(_file({
        'autoplayNext': false,
        'autoplayPreviews': 'yes',
        'addonsDisabled': ['a', 1],
        'audioLanguage': 7,
        'downloads': '[]',
        'torrentNoticeSeen': true,
        'somethingElse': 1,
      }));
      expect(backup.values, {'autoplayNext': false});
    });

    test('counts rows and names sources for the sheet', () {
      final backup = parseBackup(_file({
        'myList': jsonEncode([{'id': 'tt1'}, {'id': 'tt2'}]),
        'favourites': 'not json',
        'likesV2': ['a', 'b', 'c'],
        'viewingHistory': jsonEncode([{}]),
        'movieQueue': '[]',
        'addons': jsonEncode([_source('one')]),
      }));
      final s = backup.summary;
      expect(s.created, DateTime.utc(2026, 11, 6, 9, 30).toLocal());
      expect((s.myList, s.favourites, s.likes, s.history, s.queue), (2, 0, 3, 1, 0));
      expect(s.sources, ['Source one']);
      expect(s.sourcesLeftOut, isFalse);
    });

    test('an unusable date only loses the date', () {
      final text = jsonEncode({'app': 'flick', 'version': 1, 'created': 'soon', 'data': {}});
      expect(parseBackup(text).summary.created, isNull);
    });

    test('bad source records cost only themselves', () {
      final backup = parseBackup(_file({'addons': jsonEncode([
        _source('good', url: 'https://ok.example/manifest.json'),
        _source('file', url: 'file:///data/secrets'),
        _source('script', url: 'javascript:alert(1)'),
        _source('scope', url: 'https://a.example/manifest.json', scopeId: 5),
        _source('good', url: 'https://other.example/manifest.json'),
        {'url': 'https://b.example/manifest.json', 'manifest': {'id': 'nameless'}},
        'nonsense',
      ])}));
      expect(backup.summary.sources, ['Source good']);
    });

    test('a malformed source list reads as no sources, without failing the file', () {
      expect(parseBackup(_file({'addons': '{'})).summary.sources, isEmpty);
    });
  });

  group('leaving sources out', () {
    final base = _secret;
    final captured = <String, Object>{
      'addons': jsonEncode([_source('one')]),
      'myList': jsonEncode([
        {'id': 'tt1', 'type': 'movie', 'name': 'Plain', 'poster': 'https://img.example/1.jpg'},
        {'id': 'tt2', 'type': 'movie', 'name': 'Served', 'poster': '$base/poster/2.jpg'},
      ]),
      'movieQueue': jsonEncode([
        {'id': 'tt3', 'title': 'Queued here', 'provider': base},
        {'id': 'tt4', 'title': 'Queued elsewhere', 'provider': 'https://bundled.example'},
      ]),
      'viewingHistory': jsonEncode([{'type': 'movie', 'videoId': 'tt5', 'title': 'Seen', 'poster': '$base/poster/5.jpg',
        'artwork': '$base/background/5.jpg', 'position': 1, 'duration': 9}]),
      'watchedVideos': jsonEncode([
        {'type': 'movie', 'videoId': 'custom1', 'scope': {'provider': base}},
        {'type': 'movie', 'videoId': 'tt6'},
      ]),
      'autoplayNext': false,
    };

    test('no added source link survives anywhere in the file', () {
      final text = encodeBackup(withoutSources(captured, [base]), DateTime(2026, 11, 6), sourcesLeftOut: true);
      expect(text, isNot(contains('SECRETKEY')));
      expect(text, isNot(contains('torrentio.example')));
    });

    test('this test can fail: the file with sources does hold the link', () {
      expect(encodeBackup(captured, DateTime(2026, 11, 6)), contains('SECRETKEY'));
    });

    test('rows keep going without their poster, and a queue row needing the source goes', () {
      final clean = withoutSources(captured, [base]);
      final list = jsonDecode(clean['myList'] as String) as List;
      expect(list.map((r) => r['id']), ['tt1', 'tt2']);
      expect(list[0]['poster'], 'https://img.example/1.jpg');
      expect((list[1] as Map).containsKey('poster'), isFalse);
      expect((jsonDecode(clean['movieQueue'] as String) as List).map((r) => r['id']), ['tt4']);
      expect((jsonDecode(clean['viewingHistory'] as String) as List).single['title'], 'Seen');
      expect((jsonDecode(clean['watchedVideos'] as String) as List).single['videoId'], 'tt6');
      expect(clean['autoplayNext'], false);
    });

    test('a file saved without sources keeps those on this device, and a stray list in it is ignored', () async {
      final mine = jsonEncode([_source('mine', url: 'https://mine.example/manifest.json')]);
      await _start({'addons': mine, 'autoplayNext': true});
      final backup = parseBackup(_file({
        'addons': jsonEncode([_source('stray', url: 'https://stray.example/manifest.json')]),
        'autoplayNext': false,
      }, sourcesLeftOut: true));
      expect(backup.summary.sourcesLeftOut, isTrue);
      expect(backup.summary.sources, isEmpty);
      await applyBackup(backup.values, keepSources: true);
      expect([for (final a in addons.all) if (!a.bundled) a.id], ['mine']);
      expect(settings.autoplayNext, isFalse);
    });
  });

  group('applyBackup', () {
    Map<String, Object> phone() => {
      'myList': jsonEncode([{'id': 'tt1', 'type': 'movie', 'name': 'From the phone'}]),
      'addons': jsonEncode([_source('old', url: 'https://old.example/manifest.json')]),
      'autoplayNext': false,
      'audioLanguage': 'fr',
      'downloadQuality': 'best',
      'streamMarks': '{}',
      'viewingHistory': jsonEncode([{'type': 'movie', 'videoId': 'tt9', 'title': 'Half seen', 'position': 1234, 'duration': 9000,
        'source': {'kind': 'torrent', 'identity': 'abc', 'provider': 'local-1', 'file': 7}}]),
      'movieQueue': jsonEncode([{'id': 'tt8', 'title': 'Next', 'provider': 'https://old.example'}]),
      'likesV2': ['["tt7"]'],
      'downloads': '["kept"]',
      'torrentNoticeSeen': true,
    };

    test('a round trip brings everything back on a fresh install, and leaves device data alone', () async {
      await _start(phone());
      final file = encodeBackup(captureBackup(await SharedPreferences.getInstance()), DateTime(2026, 11, 6));

      await _start({'downloads': '["other"]'});
      expect(saved.myList, isEmpty);
      await applyBackup(parseBackup(file).values);

      expect(saved.myList.single.name, 'From the phone');
      expect([for (final a in addons.all) if (!a.bundled) a.id], ['old']);
      expect(settings.autoplayNext, isFalse);
      expect(settings.audioLanguage, 'fr');
      expect(settings.downloadQuality.name, 'best');
      expect(history.entries.single.title, 'Half seen');
      expect(history.entries.single.position.inMilliseconds, 1234);
      expect(history.entries.single.source!.provider, 'local-1');
      expect(history.entries.single.source!.file, 7);
      expect(movieQueue.items.single.title, 'Next');
      expect(saved.isLiked('tt7'), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('downloads'), '["other"]');
      expect(prefs.getBool('torrentNoticeSeen'), isNull);
      expect(prefs.getString('streamMarks'), isNull);
    });

    test('listeners hear about the change, so open screens redraw', () async {
      await _start(phone());
      var heardSaved = 0, heardAddons = 0;
      void onSaved() => heardSaved++;
      saved.addListener(onSaved);
      addTearDown(() => saved.removeListener(onSaved));
      addons.addListener(() => heardAddons++);
      await applyBackup(parseBackup(_file({})).values);
      expect(heardSaved, greaterThan(0));
      expect(heardAddons, greaterThan(0));
    });

    test('a key the file lacks returns to its default', () async {
      await _start(phone());
      await applyBackup(parseBackup(_file({'autoplayPreviews': true})).values);
      expect(settings.autoplayNext, isTrue);
      expect(settings.audioLanguage, isNull);
      expect(saved.myList, isEmpty);
      expect(settings.autoplayPreviews, isTrue);
    });

    test('Undo puts back exactly what was here', () async {
      await _start(phone());
      final before = await applyBackup(parseBackup(_file({'autoplayNext': true})).values);
      expect(saved.myList, isEmpty);
      await applyBackup(before);
      expect(saved.myList.single.name, 'From the phone');
      expect(settings.autoplayNext, isFalse);
      expect(settings.audioLanguage, 'fr');
      expect(settings.downloadQuality.name, 'best');
      expect([for (final a in addons.all) if (!a.bundled) a.id], ['old']);
    });

    test("an older backup's Favourites come back in My List", () async {
      await _start({});
      Map<String, Object> row(String id) => {'id': id, 'type': 'movie', 'name': id};
      await applyBackup(parseBackup(_file({
        'myList': jsonEncode([row('tt1')]),
        'favourites': jsonEncode([row('tt1'), row('tt2')]),
      })).values);
      expect([for (final p in saved.myList) p.id], ['tt1', 'tt2']);
      expect((await SharedPreferences.getInstance()).containsKey('favourites'), isFalse);
    });

    test('a damaged list in the file cannot stop the app starting', () async {
      await _start({});
      await applyBackup(parseBackup(_file({'myList': '{', 'viewingHistory': '7', 'movieQueue': '[1]', 'subtitleAppearance': 'x'})).values);
      expect(saved.myList, isEmpty);
      expect(history.entries, isEmpty);
      expect(movieQueue.items, isEmpty);
      expect(settings.subtitleAppearance.size, 100);
    });
  });

  test('backupFileName uses the local date, zero padded', () {
    expect(backupFileName(DateTime(2026, 3, 5, 23, 59)), 'flick-backup-2026-03-05.json');
  });
}
