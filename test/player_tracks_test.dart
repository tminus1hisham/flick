import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flick/screens/player.dart';
import 'package:flick/state.dart';

Caption caption(String id, String language, {String? url}) => (
  track: SubtitleTrack(id, language, language), url: url,
  lang: subtitleLanguage(language), label: id, detail: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('language preferences default to existing behavior and persist independently', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings();
    await settings.load();
    expect(settings.audioLanguage, isNull);
    expect(settings.subtitleLanguage, isNull);
    await settings.saveAudioLanguage(subtitleLanguage('jpn'));
    await settings.saveSubtitleLanguage(subtitleLanguage('eng'));
    final restored = Settings();
    await restored.load();
    expect(restored.audioLanguage, 'ja');
    expect(restored.subtitleLanguage, 'en');
    await restored.saveSubtitleLanguage('off');
    final off = Settings();
    await off.load();
    expect(off.subtitleLanguage, 'off');
    expect(off.audioLanguage, 'ja');
    await off.saveSubtitleLanguage('fr');
    final enabled = Settings();
    await enabled.load();
    expect(enabled.subtitleLanguage, 'fr');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'audioLanguage', 'subtitleLanguage'});
  });

  group('audio preferences', () {
    final english = AudioTrack('1', 'English', 'eng');
    final japanese = AudioTrack('2', 'Japanese', 'ja-JP');
    test('matches normalized language across new track IDs and offline tracks', () {
      expect(preferredAudioTrack([english, japanese], 'jpn'), japanese);
      final next = AudioTrack('97', 'Japanese next episode', 'jpn');
      expect(preferredAudioTrack([english, next], 'ja'), next);
    });
    test('Original takes the track the file marks default, else the first', () {
      final dub = AudioTrack('1', 'English dub', 'eng');
      final original = AudioTrack('2', 'Japanese', 'jpn', isDefault: true);
      expect(preferredAudioTrack([AudioTrack.auto(), dub, original], originalAudio), original);
      expect(preferredAudioTrack([AudioTrack.auto(), AudioTrack.no(), english, japanese], originalAudio), english,
        reason: 'no default flag: the first real track');
      expect(preferredAudioTrack([AudioTrack.auto(), AudioTrack.no()], originalAudio), isNull);
      expect(preferredAudioTrack([dub, original], originalAudio, choice: dub), dub, reason: 'a choice in this video still wins');
    });
    test('no preference means English, ahead of a dub the file marks default', () {
      final dub = AudioTrack('1', 'Hindi', 'hin', isDefault: true);
      expect(preferredAudioTrack([AudioTrack.auto(), dub, english], null), english);
      expect(preferredAudioTrack([dub, japanese], null), isNull, reason: 'no English: the engine keeps its choice');
    });
    test('missing language leaves the engine fallback alone', () {
      expect(preferredAudioTrack([english], 'fr'), isNull);
      expect(preferredAudioTrack([AudioTrack.auto(), AudioTrack.no()], 'en'), isNull);
    });
    test('the current video choice wins on Retry, including an unknown language', () {
      expect(preferredAudioTrack([english, japanese], 'en', choice: japanese), japanese);
      final unknown = AudioTrack('3', 'Commentary', null);
      expect(preferredAudioTrack([english, unknown], 'en', choice: unknown), unknown);
      expect(preferredAudioTrack([english], 'en', choice: japanese), isNull);
      final commentary = AudioTrack('3', 'English commentary', 'eng');
      expect(preferredAudioTrack([english, commentary], 'en', choice: commentary), commentary);
    });
  });

  group('subtitle preferences', () {
    final embedded = caption('1', 'eng');
    final addon = caption('https://subs.test/addon', 'eng', url: 'https://subs.test/addon');
    final stream = caption('https://subs.test/stream', 'en-US', url: 'https://subs.test/stream');
    Caption? pick(List<Caption> tracks, {String? preference = 'en', Caption? choice,
      String? audio = 'en', String selected = '1'}) => preferredCaption(tracks,
        preference: preference, choice: choice, deviceLanguage: 'en-US',
        audioLanguage: audio, selectedId: selected, streamUrls: {stream.url!});

    test('Off applies with no subtitle catalogue and despite engine-selected tracks', () {
      expect(pick([], preference: 'off')!.track.id, 'no');
      expect(pick([], preference: 'off')!.lang, 'en');
      expect(pick([embedded], preference: 'off')!.track.id, 'no');
    });
    test('an explicit language overrides same-language audio and engine selection', () {
      expect(pick([embedded]), embedded);
      expect(pick([caption('9', 'fra')], preference: 'fr')!.track.id, '9');
    });
    test('default keeps device/audio heuristic and existing engine selection', () {
      expect(pick([embedded], preference: null), isNull);
      expect(pick([embedded], preference: null, audio: 'ja'), isNull);
      expect(pick([embedded], preference: null, audio: 'ja', selected: 'no'), embedded);
    });
    test('stream files precede addon files, with embedded-only offline fallback', () {
      expect(pick([embedded, addon, stream]), stream);
      expect(pick([embedded, addon]), addon);
      expect(pick([embedded]), embedded);
    });
    test('a missing language safely preserves the current engine choice', () {
      expect(pick([embedded], preference: 'de'), isNull);
      expect(pick([], preference: 'en'), isNull);
    });
    test('Retry uses a manual external file with its fresh mpv ID', () {
      final reloaded = caption('new-id', 'eng', url: addon.url);
      expect(pick([reloaded, stream], preference: 'fr', choice: addon), reloaded);
    });
    group('foreign-only and forced', () {
      final forcedEn = caption('7', 'eng');
      final titledForced = (track: SubtitleTrack('8', 'English (Forced)', 'eng'), url: null, lang: 'en', label: 'English (Forced)', detail: '');
      Caption? auto(List<Caption> tracks, {String? preference = 'en', String? audio = 'en', String selected = 'no',
          bool foreignOnly = false, bool forced = true, Caption? choice}) => preferredCaption(tracks,
        preference: preference, choice: choice, deviceLanguage: 'en-US', audioLanguage: audio, selectedId: selected,
        foreignOnly: foreignOnly, forced: forced, forcedIds: {'7'});

      test('foreign-only leaves an explicit language off over the same audio, and on over foreign audio', () {
        expect(auto([embedded], foreignOnly: true, forced: false), isNull);
        expect(auto([embedded], foreignOnly: true, audio: 'ja'), embedded);
        expect(auto([embedded], foreignOnly: true, audio: null), embedded, reason: 'unknown audio keeps captions');
        expect(auto([embedded], foreignOnly: false), embedded);
      });
      test('with captions off for same-language audio, a forced track in that language still shows', () {
        expect(auto([embedded, forcedEn], foreignOnly: true), forcedEn);
        expect(auto([embedded, titledForced], preference: null), titledForced, reason: 'forced by title, default heuristic');
        expect(auto([embedded, forcedEn], foreignOnly: true, forced: false), isNull);
        expect(auto([forcedEn], foreignOnly: true, selected: '1'), isNull, reason: 'the engine already chose a track');
        expect(auto([caption('9', 'fra')], foreignOnly: true), isNull, reason: 'no forced track in the audio language');
      });
      test('wanted captions take a full track before a forced one, and a forced one rather than none', () {
        expect(auto([forcedEn, embedded], audio: 'ja'), embedded);
        expect(auto([forcedEn], audio: 'ja'), forcedEn);
      });
      test('a manual pick, Off and a saved caption still win', () {
        expect(auto([embedded, forcedEn], foreignOnly: true, choice: embedded), embedded);
        expect(auto([embedded, forcedEn], preference: 'off')!.track.id, 'no');
        final saved = caption('s', 'eng', url: 'file:///saved.srt');
        expect(preferredCaption([embedded, saved], preference: 'en', deviceLanguage: 'en', audioLanguage: 'en',
          selectedId: 'no', savedUrl: saved.url, foreignOnly: true, forced: true), saved);
      });
      test('forced ids come from mpv track-list JSON, and bad JSON gives none', () {
        expect(forcedSubtitleIds('[{"id":1,"type":"sub","forced":true},{"id":2,"type":"sub","forced":false},'
          '{"id":1,"type":"audio","forced":true}]'), {'1'});
        expect(forcedSubtitleIds('not json'), isEmpty);
        expect(forcedSubtitleIds('{"id":1}'), isEmpty);
      });
    });
    test('manual embedded and Off choices win over stored preferences on Retry', () {
      expect(pick([embedded, stream], preference: 'off', choice: embedded), embedded);
      final off = (track: SubtitleTrack.no(), url: null, lang: 'en', label: 'Off', detail: '');
      expect(pick([embedded], choice: off)!.track.id, 'no');
    });
  });

  test('device languages match Stremio aliases and region variants', () {
    for (final (code, expected) in [
      ('eng', 'en'),
      ('spa', 'es'),
      ('fre', 'fr'),
      ('fra', 'fr'),
      ('ger', 'de'),
      ('deu', 'de'),
      ('dut', 'nl'),
      ('nld', 'nl'),
      ('por', 'pt'),
      ('ita', 'it'),
      ('pol', 'pl'),
      ('rus', 'ru'),
      ('tur', 'tr'),
      ('ara', 'ar'),
      ('swa', 'sw'),
      ('EN-us', 'en'),
      ('pt_BR', 'pt'),
      ('unknown', 'unknown'),
    ]) {
      expect(subtitleLanguage(code), expected);
    }
    expect(subtitleLanguageName('eng'), 'English');
    expect(subtitleLanguageName('es'), 'Spanish');
    expect(subtitleLanguageName('fr-FR'), 'French');
    expect(subtitleLanguageName(''), 'Unknown language');
  });
}
