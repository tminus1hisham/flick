import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show BoxFit;
import 'package:shared_preferences/shared_preferences.dart';

import 'addons.dart';
import 'data_saver.dart';
import 'downloads.dart';
import 'history.dart';
import 'queue.dart';
import 'saved.dart';
import 'season_download.dart' show DownloadQuality;
import 'stream_memory.dart';
import 'stream_pick.dart' show maxQualityChoices;
import 'subtitles.dart';

final saved = Saved();
// Not final so tests can swap in a fake.
ViewingHistory history = ViewingHistory();
final movieQueue = MovieQueue();
final liveQueue = LiveQueue();

/// Device settings.
final settings = Settings();

/// A pushed page asks the shell to show one of its tabs; the shell takes the value and clears it.
final shellTab = ValueNotifier<int?>(null);

/// Downloads is the fourth tab on phone and TV.
const downloadsTab = 3;

/// What the app runs on, read once in main(). Tests set its fields.
final device = Device();

/// Not final so widget tests can swap in fakes.
Downloads downloads = Downloads();
Addons addons = Addons();

class Settings {
  late SharedPreferences _prefs;
  var _loaded = false;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _loaded = true;
  }

  /// Up Next counts down and plays the next episode on its own; off, it waits for a tap.
  bool get autoplayNext => _prefs.getBool('autoplayNext') ?? true;
  set autoplayNext(bool on) => _prefs.setBool('autoplayNext', on);
  Future<void> saveAutoplayNext(bool on) async {
    if (!await _prefs.setBool('autoplayNext', on)) throw StateError('Could not save autoplay preference');
  }

  bool get autoplayPreviews => _prefs.getBool('autoplayPreviews') ?? false;
  Future<void> saveAutoplayPreviews(bool on) async {
    if (!await _prefs.setBool('autoplayPreviews', on)) throw StateError('Could not save preview preference');
  }

  /// Vertical swipes on the player set brightness (left) and volume (right). Phone only.
  bool get swipeControls => _prefs.getBool('swipeControls') ?? true;
  Future<void> saveSwipeControls(bool on) async {
    if (!await _prefs.setBool('swipeControls', on)) throw StateError('Could not save swipe preference');
  }

  /// The Skip button and Up Next's outro timing, from IntroDB; off, no lookup is made.
  bool get skipSegments => _prefs.getBool('skipSegments') ?? true;
  Future<void> saveSkipSegments(bool on) async {
    if (!await _prefs.setBool('skipSegments', on)) throw StateError('Could not save skip preference');
  }

  /// Leaves intros and recaps without waiting for the button. Needs [skipSegments], which supplies the timestamps.
  bool get autoSkip => _prefs.getBool('autoSkip') ?? false;
  Future<void> saveAutoSkip(bool on) async {
    if (!await _prefs.setBool('autoSkip', on)) throw StateError('Could not save auto-skip preference');
  }

  /// How the picture meets the screen: Fit, Fill or Stretch. Anything else saved reads as Fit.
  BoxFit get videoFit => const {'cover': BoxFit.cover, 'fill': BoxFit.fill}[_prefs.get('videoFit')] ?? BoxFit.contain;
  Future<void> saveVideoFit(BoxFit fit) async {
    if (!await _prefs.setString('videoFit', fit.name)) throw StateError('Could not save picture fit');
  }

  /// The highest quality automatic choice picks, from [maxQualityChoices]; null, or anything else saved, is automatic.
  String? get maxQuality => switch (_prefs.get('maxQuality')) {
    final String q when maxQualityChoices.contains(q) => q,
    _ => null,
  };
  Future<void> saveMaxQuality(String? quality) async {
    if (!await (quality == null ? _prefs.remove('maxQuality') : _prefs.setString('maxQuality', quality))) {
      throw StateError('Could not save maximum quality');
    }
  }

  /// The quality "Download a season" caps releases at; independent of [maxQuality], which governs playback.
  DownloadQuality get downloadQuality =>
      DownloadQuality.values.where((q) => q.name == _prefs.get('downloadQuality')).firstOrNull ?? DownloadQuality.balanced;
  Future<void> saveDownloadQuality(DownloadQuality quality) async {
    if (!await _prefs.setString('downloadQuality', quality.name)) throw StateError('Could not save download quality');
  }

  /// SharedPreferences updates its cache before writing, so a failed save would otherwise read back as saved.
  Future<void> restoreSaved() async {
    try {
      await _prefs.reload();
    } catch (_) { /* The save's own failure is what gets reported. */ }
  }

  /// The one-time notice that torrents share the IP address has been accepted.
  bool get torrentNoticeSeen => _prefs.getBool('torrentNoticeSeen') ?? false;
  Future<bool> saveTorrentNoticeSeen() => _prefs.setBool('torrentNoticeSeen', true);

  /// What playback does on mobile data. Spec: design/data-controls.md.
  MeteredPlayback get meteredPlayback => MeteredPlayback.parse(_prefs.getString('meteredPlayback'));
  Future<void> saveMeteredPlayback(MeteredPlayback mode) async {
    if (!await _prefs.setString('meteredPlayback', mode.name)) throw StateError('Could not save mobile data preference');
  }

  /// Measured playback speed in bytes per second, kept apart for Wi-Fi and metered networks.
  int? savedSpeed({required bool metered}) => _prefs.getInt(metered ? 'speedMetered' : 'speedWifi');
  Future<void> saveSpeed(int bytesPerSec, {required bool metered}) =>
      _prefs.setInt(metered ? 'speedMetered' : 'speedWifi', bytesPerSec);

  /// The release each title last played from, newest last; the oldest are dropped past [_marksKept].
  static const _marksKept = 200;
  Map<String, dynamic> get _marks {
    try {
      return jsonDecode(_prefs.getString('streamMarks') ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  StreamMark? streamMark(String title) {
    final m = _marks[title];
    return m is Map ? (hash: m['hash'] as String?, group: m['group'] as String?, source: m['source'] as String?) : null;
  }

  /// Null forgets the title's mark.
  Future<bool> saveStreamMark(String title, StreamMark? mark) {
    final marks = _marks..remove(title);
    if (mark != null) marks[title] = {'hash': mark.hash, 'group': mark.group, 'source': mark.source};
    while (marks.length > _marksKept) {
      marks.remove(marks.keys.first);
    }
    return _prefs.setString('streamMarks', jsonEncode(marks));
  }

  /// Newest first. Kept on this device and out of backups.
  static const recentSearchLimit = 8;
  List<String> get recentSearches => switch (_loaded ? _prefs.get('recentSearches') : null) {
    final List list => [...list.whereType<String>().take(recentSearchLimit)],
    _ => const [],
  };

  /// Called when a search is submitted or one of its results is opened, never per keystroke.
  Future<void> rememberSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty || !_loaded) return;
    await _prefs.setStringList('recentSearches', [q, ...recentSearches.where((r) => r.toLowerCase() != q.toLowerCase())]
        .take(recentSearchLimit).toList());
  }

  Future<void> forgetSearch(String query) => _prefs.setStringList('recentSearches', recentSearches..remove(query));
  Future<void> clearSearches() => _prefs.remove('recentSearches');

  /// A language code, or 'original' for the release's own default track. Null means English (defaultLanguage).
  String? get audioLanguage => _prefs.getString('audioLanguage');

  /// Two-channel output, for boxes that play surround video without sound. Applies from the next video.
  bool get stereoAudio => _prefs.getBool('stereoAudio') ?? false;
  Future<void> saveStereoAudio(bool on) async {
    if (!await _prefs.setBool('stereoAudio', on)) throw StateError('Could not save stereo preference');
  }

  /// Evens out loud and quiet sounds so dialogue stays audible (mpv's dynaudnorm). Applies at once, including mid-video.
  bool get dialogueBoost => _prefs.getBool('dialogueBoost') ?? false;
  Future<void> saveDialogueBoost(bool on) async {
    if (!await _prefs.setBool('dialogueBoost', on)) throw StateError('Could not save dialogue boost preference');
  }

  /// Blurs the pictures of episodes not yet watched.
  /// Off until [load] has run: episode rows read it, and Title screens are built in tests without Settings.
  bool get hideSpoilers => _loaded && (_prefs.getBool('hideSpoilers') ?? false);
  Future<void> saveHideSpoilers(bool on) async {
    if (!await _prefs.setBool('hideSpoilers', on)) throw StateError('Could not save spoiler preference');
  }

  /// Smarter subtitles (Settings > Language > Subtitle options). Spec: design/player-preferences.md.
  /// Captions stay off when the audio is already in their language.
  bool get subtitlesForeignOnly => _prefs.getBool('subtitlesForeignOnly') ?? false;
  Future<void> saveSubtitlesForeignOnly(bool on) => _saveSubtitleOption('subtitlesForeignOnly', on);

  /// A forced track (dialogue in another language) shows when captions are otherwise off.
  bool get forcedSubtitles => _prefs.getBool('forcedSubtitles') ?? true;
  Future<void> saveForcedSubtitles(bool on) => _saveSubtitleOption('forcedSubtitles', on);

  /// mpv's sub-filter-sdh: speaker labels and sound descriptions leave text captions. From the next video.
  bool get cleanSubtitles => _prefs.getBool('cleanSubtitles') ?? false;
  Future<void> saveCleanSubtitles(bool on) => _saveSubtitleOption('cleanSubtitles', on);

  Future<void> _saveSubtitleOption(String key, bool on) async {
    if (!await _prefs.setBool(key, on)) throw StateError('Could not save subtitle option');
  }

  /// A language code, 'off', or null for English captions when the audio isn't English.
  String? get subtitleLanguage => _prefs.getString('subtitleLanguage');

  /// A null [language] returns to the default.
  Future<void> saveAudioLanguage(String? language) => _saveLanguage('audioLanguage', language);
  Future<void> saveSubtitleLanguage(String? language) => _saveLanguage('subtitleLanguage', language);

  SubtitleAppearance get subtitleAppearance {
    try {
      final value = jsonDecode(_prefs.getString('subtitleAppearance') ?? '{}') as Map;
      final appearance = (size: value['size'] as int, background: value['background'] as bool);
      if (validSubtitleAppearance(appearance)) return appearance;
    } catch (_) { /* Invalid appearance preferences use readable defaults. */ }
    return defaultSubtitleAppearance;
  }

  Future<void> saveSubtitleAppearance(SubtitleAppearance value) async {
    if (!validSubtitleAppearance(value)) throw ArgumentError.value(value);
    if (!await _prefs.setString('subtitleAppearance', jsonEncode({'size': value.size, 'background': value.background}))) {
      throw StateError('Could not save subtitle appearance');
    }
  }

  Future<void> _saveLanguage(String key, String? language) async {
    if (!await (language == null ? _prefs.remove(key) : _prefs.setString(key, language))) throw StateError('Could not save language preference');
  }
}

class Device {
  /// An Android TV (UiModeManager television mode): D-pad focus, 10-foot layout. Width never sets it.
  bool tv = false;

  /// Torrents, Wi-Fi-only downloads and app updates are native Kotlin, so Android only for now.
  bool get android => defaultTargetPlatform == TargetPlatform.android;

  /// Windows: the TV shell driven by mouse and keyboard.
  bool get desktop => defaultTargetPlatform == TargetPlatform.windows;

  /// Torrent streams play where a torrent engine exists: Kotlin on Android, libtorrent behind the Dart engine on
  /// Windows.
  bool get torrents => android || desktop;

  /// Per-file downloads and playback priority are supported by both torrent engines.
  bool get torrentDownloads => android || desktop;
}
