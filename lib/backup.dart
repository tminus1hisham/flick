import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addons.dart';
import 'state.dart';

const backupVersion = 1;

/// Preference keys a backup carries, with their stored type. A restored file is untrusted and `Settings`' getters
/// cast, so a value is only written back if it has this type. test/backup_test.dart fails on a key in `lib/` that is
/// in neither this table nor [deviceOnlyKeys]. Spec: design/backup.md.
const backupKeys = <String, Type>{
  'myList': String,
  // Merged into My List by Saved.load; kept so an older backup still brings its titles.
  'favourites': String,
  'likes': List,
  'likesV2': List,
  'viewingHistory': String,
  'seriesRestarts': String,
  'watchedVideos': String,
  'movieQueue': String,
  'addons': String,
  'addonsDisabled': List,
  'autoplayNext': bool,
  'autoplayPreviews': bool,
  'skipSegments': bool,
  'autoSkip': bool,
  'audioLanguage': String,
  'subtitleLanguage': String,
  'subtitleAppearance': String,
  'videoFit': String,
  'swipeControls': bool,
  'maxQuality': String,
  'downloadQuality': String,
  'subtitlesForeignOnly': bool,
  'forcedSubtitles': bool,
  'cleanSubtitles': bool,
  'dialogueBoost': bool,
  'hideSpoilers': bool,
  'meteredPlayback': String,
};

/// Left out on purpose: they describe this device, its files or its network, or a one-time notice a new install repeats.
const deviceOnlyKeys = <String>{
  // Secure storage, never exported or restored, even if injected into an older preference backup.
  'flickCompanionV1',
  'downloads',
  'downloadSubtitles',
  'playbackPausedDownloads',
  'notificationsAsked',
  'torrentNoticeSeen',
  'speedMetered',
  'speedWifi',
  // Remembered releases belong to this device's sources and connection.
  'streamMarks',
  // What was typed here is nobody else's business.
  'recentSearches',
  // Set for a box that plays surround silently: true of that box, not of the next one.
  'stereoAudio',
};

/// [tooNew] is a backup from a later Flick; [invalid] is anything else that can't be read as one.
enum BackupError { invalid, tooNew }

class BackupException implements Exception {
  BackupException(this.error);
  final BackupError error;
}

/// What a backup holds, for the person deciding whether to restore it. Counts are the rows in the file;
/// the stores drop damaged rows when they load.
class BackupSummary {
  const BackupSummary({this.created, this.myList = 0, this.favourites = 0, this.likes = 0, this.history = 0, this.queue = 0, this.sources = const [], this.sourcesLeftOut = false});
  final DateTime? created;
  final int myList, favourites, likes, history, queue;
  final List<String> sources;

  /// The file was saved without added sources, so restoring it keeps the ones on this device.
  final bool sourcesLeftOut;
}

class Backup {
  const Backup(this.values, this.summary);
  final Map<String, Object> values;
  final BackupSummary summary;
}

String encodeBackup(Map<String, Object> values, DateTime created, {bool sourcesLeftOut = false}) => jsonEncode({
  'app': 'flick',
  'version': backupVersion,
  'created': created.toUtc().toIso8601String(),
  if (sourcesLeftOut) 'sourcesLeftOut': true,
  'data': values,
});

/// Source links can hold private keys, and they reach further than `addons`: a queued movie's provider is the source's
/// base URL, and a source can serve posters from it. A row keeps going without its poster; a row that still holds a
/// link can't play without that source anyway, so it goes.
Map<String, Object> withoutSources(Map<String, Object> values, Iterable<String> bases) {
  bool leaks(Object? row) => bases.any(jsonEncode(row).contains);
  final clean = {...values}..remove('addons');
  for (final key in const ['myList', 'favourites', 'viewingHistory', 'watchedVideos', 'movieQueue']) {
    final raw = clean[key];
    if (raw is! String) continue;
    final Object? rows;
    try {
      rows = jsonDecode(raw);
    } catch (_) {
      clean.remove(key);
      continue;
    }
    if (rows is! List) {
      clean.remove(key);
      continue;
    }
    clean[key] = jsonEncode([
      for (final row in rows)
        if (!leaks(row)) row
        else if (row is Map && !leaks({...row}..remove('poster')..remove('artwork')))
          {...row}..remove('poster')..remove('artwork'),
    ]);
  }
  return clean;
}

String backupFileName(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'flick-backup-${now.year}-${two(now.month)}-${two(now.day)}.json';
}

/// The stored value if it has the table's type, in the form preferences expect.
Object? _typed(Type type, Object? value) => switch (type) {
  const (String) => value is String ? value : null,
  const (bool) => value is bool ? value : null,
  const (List) => value is List && value.every((e) => e is String) ? value.cast<String>().toList() : null,
  _ => null,
};

int _rows(Object? json) {
  if (json is! String) return 0;
  try {
    final rows = jsonDecode(json);
    return rows is List ? rows.length : 0;
  } catch (_) {
    return 0;
  }
}

Backup parseBackup(String text) {
  final Object? root;
  try {
    root = jsonDecode(text);
  } catch (_) {
    throw BackupException(BackupError.invalid);
  }
  if (root is! Map || root['app'] != 'flick') throw BackupException(BackupError.invalid);
  final version = root['version'];
  if (version is! int || version < 1) throw BackupException(BackupError.invalid);
  if (version > backupVersion) throw BackupException(BackupError.tooNew);
  final data = root['data'];
  if (data is! Map) throw BackupException(BackupError.invalid);
  final values = <String, Object>{};
  backupKeys.forEach((key, type) {
    final value = _typed(type, data[key]);
    if (value != null) values[key] = value;
  });
  final sources = <String>[];
  final sourcesLeftOut = root['sourcesLeftOut'] == true;
  if (sourcesLeftOut) values.remove('addons');
  if (values['addons'] case final String raw) {
    final records = sanitizeAddonRecords(raw);
    values['addons'] = jsonEncode(records);
    for (final record in records) {
      sources.add(((record['manifest'] as Map)['name'] as String?) ?? (record['url'] as String));
    }
  }
  final created = root['created'];
  return Backup(values, BackupSummary(
    created: created is String ? DateTime.tryParse(created)?.toLocal() : null,
    myList: _rows(values['myList']),
    favourites: _rows(values['favourites']),
    likes: ((values['likesV2'] ?? values['likes']) as List?)?.length ?? 0,
    history: _rows(values['viewingHistory']),
    queue: _rows(values['movieQueue']),
    sources: sources,
    sourcesLeftOut: sourcesLeftOut,
  ));
}

/// Everything a backup would carry from this device now.
Map<String, Object> captureBackup(SharedPreferences prefs) => {
  for (final MapEntry(:key, :value) in backupKeys.entries)
    if (_typed(value, prefs.get(key)) case final Object stored) key: stored,
};

Future<void> _write(SharedPreferences prefs, Map<String, Object> values, {bool keepSources = false}) async {
  for (final key in backupKeys.keys) {
    if (keepSources && key == 'addons') continue;
    final value = values[key];
    final saved = switch (value) {
      null => await prefs.remove(key),
      final String text => await prefs.setString(key, text),
      final bool on => await prefs.setBool(key, on),
      final List<String> list => await prefs.setStringList(key, list),
      _ => throw ArgumentError.value(value, key),
    };
    if (!saved) throw StateError('Could not save $key');
  }
}

Future<void> _reloadStores() async {
  await saved.load();
  await addons.load();
  await history.load();
  await movieQueue.load();
}

/// Replaces every key in [backupKeys] with [values] and returns what was there, which restores it again for Undo.
/// A failed write puts the old values back before rethrowing, so a failure leaves nothing half done.
/// [keepSources] is for a file saved without added sources.
Future<Map<String, Object>> applyBackup(Map<String, Object> values, {bool keepSources = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final before = captureBackup(prefs);
  try {
    await _write(prefs, values, keepSources: keepSources);
  } catch (_) {
    try {
      await _write(prefs, before);
    } catch (_) { /* The first failure is what gets reported; reload shows what was truly saved. */ }
    try {
      await prefs.reload();
    } catch (_) { /* Keeps the cached values. */ }
    await _reloadStores();
    rethrow;
  }
  await _reloadStores();
  return before;
}

/// Why the system file picker couldn't finish. Cancelling it isn't a failure and returns null instead.
enum BackupFileError { noHandler, tooLarge, failed }

class BackupFileException implements Exception {
  BackupFileException(this.error);
  final BackupFileError error;
}

class BackupFiles {
  static const _channel = MethodChannel('flick/backup');

  static BackupFileException _error(PlatformException e) => BackupFileException(switch (e.code) {
    'noHandler' => BackupFileError.noHandler,
    'tooLarge' => BackupFileError.tooLarge,
    _ => BackupFileError.failed,
  });

  /// The saved file's display name, or null if the picker was cancelled.
  static Future<String?> save(String name, String text) async {
    try {
      return await _channel.invokeMethod<String>('save', {'name': name, 'text': text});
    } on PlatformException catch (e) {
      throw _error(e);
    }
  }

  /// The chosen file's text, or null if the picker was cancelled. Undecodable bytes aren't a backup.
  static Future<String?> open() async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('open');
      return bytes == null ? null : utf8.decode(bytes);
    } on PlatformException catch (e) {
      throw _error(e);
    } on FormatException {
      throw BackupException(BackupError.invalid);
    }
  }
}
