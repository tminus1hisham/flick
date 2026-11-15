import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

bool canonicalVideoId(String id) => RegExp(r'^(tt\d+(?::\d+:\d+)?|kitsu:\d+(?::\d+)?|anilist:\d+:\d+)$').hasMatch(id);

typedef ContentScope = ({String provider, String titleId});
ContentScope? readContentScope(Object? value) => value == null ? null :
    (provider: (value as Map)['provider'] as String, titleId: value['titleId'] as String);
Map<String, String>? writeContentScope(ContentScope? scope) => scope == null ? null :
    {'provider': scope.provider, 'titleId': scope.titleId};
ContentScope? videoScope(String id, ContentScope? scope) => canonicalVideoId(id) ? null : scope;
bool _validId(String id, ContentScope? scope) => canonicalVideoId(id) ||
    id.isNotEmpty && scope != null && scope.provider.isNotEmpty && scope.titleId.isNotEmpty &&
    !id.contains('://');

/// mpv reports zero during open/close as well as when the user seeks to the start.
Duration? watchPosition(Duration reported, {required bool started, required bool opening, required bool completed}) {
  if (reported.isNegative || reported == Duration.zero && (!started || opening || completed)) return null;
  return reported;
}

/// What to save: a video the Up Next card moved on from counts as finished, because an anime outro can start the card
/// at 90%.
Duration checkpointPosition(Duration position, Duration duration, {required bool handedOff}) =>
    handedOff && duration > Duration.zero ? duration : position;

typedef VideoKey = (String, String, ContentScope?);

/// A source locator, never a saved media URL or its authorization headers.
class ResumeSource {
  const ResumeSource(this.kind, this.identity, {this.provider, this.file});
  final String kind, identity;
  final String? provider;
  final int? file;

  Map<String, Object?> toJson() => {'kind': kind, 'identity': identity,
    if (provider != null) 'provider': provider, if (file != null) 'file': file};

  static ResumeSource? read(Object? value) {
    if (value is! Map || !['torrent', 'addon', 'miruro', 'download'].contains(value['kind']) ||
        value['identity'] is! String || (value['identity'] as String).isEmpty ||
        (value['identity'] as String).contains('://') ||
        value['provider'] != null && value['provider'] is! String ||
        value['file'] != null && (value['file'] is! int || (value['file'] as int) < 0)) {
      return null;
    }
    return ResumeSource(value['kind'] as String, value['identity'] as String,
      provider: value['provider'] as String?, file: value['file'] as int?);
  }

  @override
  bool operator ==(Object other) => other is ResumeSource && kind == other.kind &&
    identity == other.identity && provider == other.provider && file == other.file;
  @override
  int get hashCode => Object.hash(kind, identity, provider, file);
}

/// Content identity, progress and a source locator; never stream URLs or request headers.
/// [isNext] is an episode nobody has started: the one after a finished episode, at position zero.
class WatchProgress {
  const WatchProgress({required this.type, required this.videoId, required this.title,
    this.subtitle, this.poster, this.artwork, this.scope, this.source, required this.position, required this.duration, this.isNext = false});

  final String type, videoId, title;
  final String? subtitle, poster, artwork;
  final Duration position, duration;
  final ContentScope? scope;
  final ResumeSource? source;
  final bool isNext;

  VideoKey get key => (type, videoId, videoScope(videoId, scope));
  bool get finished => duration > Duration.zero && position.inMilliseconds >= duration.inMilliseconds * 0.95;

  Map<String, Object?> toJson() => {
    'type': type, 'videoId': videoId, 'title': title, 'subtitle': subtitle, 'poster': poster,
    'position': position.inMilliseconds, 'duration': duration.inMilliseconds,
    if (videoScope(videoId, scope) != null) 'scope': writeContentScope(scope),
    if (isNext) 'isNext': true,
    if (source != null) 'source': source!.toJson(),
    if (artwork != null) 'artwork': artwork,
  };

  factory WatchProgress.fromJson(Map<String, dynamic> j) {
    final progress = WatchProgress(
      type: j['type'] as String, videoId: j['videoId'] as String, title: j['title'] as String,
      subtitle: j['subtitle'] as String?, poster: j['poster'] as String?,
      artwork: j['artwork'] is String ? j['artwork'] as String : null,
      scope: readContentScope(j['scope']),
      source: ResumeSource.read(j['source']),
      position: Duration(milliseconds: j['position'] as int),
      duration: Duration(milliseconds: j['duration'] as int),
      isNext: j['isNext'] == true,
    );
    if (progress.type.isEmpty || !_validId(progress.videoId, progress.scope) ||
        progress.position <= Duration.zero && !progress.isNext ||
        progress.duration.isNegative || progress.finished) {
      throw const FormatException('Invalid viewing progress');
    }
    return progress;
  }
}

/// Canonical IDs are shared across sources; custom IDs include their owning provider and parent title.
/// Downloads retain that same identity, independently of the selected stream.
class ViewingHistory extends ChangeNotifier {
  SharedPreferences? _prefs;
  final _entries = <VideoKey, WatchProgress>{};
  /// Oldest first. Stored apart from the entries because it outlives them.
  final _watched = <VideoKey>{};
  /// Checkpoints a hand mark dropped this session, so unmarking can put them back.
  final _markedOver = <VideoKey, WatchProgress>{};
  bool _unsaved = false, _marksUnsaved = false;
  Future<void>? _markWrite;

  List<WatchProgress> get entries => _entries.values.toList().reversed.toList();
  Duration position(String type, String videoId, {ContentScope? scope}) =>
      entry(type, videoId, scope: scope)?.position ?? Duration.zero;
  WatchProgress? entry(String type, String videoId, {ContentScope? scope}) =>
      _entries[(type, videoId, videoScope(videoId, scope))];
  bool isWatched(String type, String videoId, {ContentScope? scope}) =>
      _watched.contains((type, videoId, videoScope(videoId, scope)));
  Iterable<VideoKey> get watchedLatestFirst => _watched.toList().reversed;
  bool get hasWatched => _watched.isNotEmpty;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _entries.clear();
    _watched.clear();
    try {
      final stored = jsonDecode(_prefs!.getString('viewingHistory') ?? '[]') as List;
      for (final value in stored) {
        try {
          final progress = WatchProgress.fromJson(value as Map<String, dynamic>);
          _entries[progress.key] = progress;
        } catch (_) { /* A damaged entry must not discard other titles or prevent startup. */ }
      }
    } catch (_) { /* A damaged registry must not prevent startup. */ }
    try {
      for (final value in jsonDecode(_prefs!.getString('watchedVideos') ?? '[]') as List) {
        try {
          final j = value as Map<String, dynamic>;
          final type = j['type'] as String, videoId = j['videoId'] as String;
          final scope = readContentScope(j['scope']);
          if (type.isNotEmpty && _validId(videoId, scope)) _watched.add((type, videoId, videoScope(videoId, scope)));
        } catch (_) { /* A damaged mark must not discard the others. */ }
      }
    } catch (_) { /* Nor must a damaged list prevent startup. */ }
    notifyListeners();
  }

  /// A finished [progress] is marked watched and leaves the unfinished entries, and [next] takes its place at the
  /// front. A [next] that already has a checkpoint keeps it: the old player can close after the new one has saved.
  Future<void> save(WatchProgress progress, {WatchProgress? next}) async {
    if (progress.type.isEmpty || !_validId(progress.videoId, progress.scope) || progress.position.isNegative || progress.duration.isNegative) return;
    final previous = _entries.remove(progress.key);
    var changed = previous != null;
    if (progress.finished) {
      final fresh = !_watched.contains(progress.key);
      if (fresh || changed) _mark(progress.key);
      changed = changed || fresh;
      if (changed && next != null) _entries[next.key] = _entries.remove(next.key) ?? next;
    } else if (progress.position > Duration.zero) {
      _entries[progress.key] = progress;
      changed = true;
    }
    // Checkpoints past the end arrive every few seconds, and each would rewrite every mark.
    if (!changed && !_unsaved) return;
    // shortcut: retain the most recent 100 unfinished videos; revisit for a full history browser.
    while (_entries.length > 100) { _entries.remove(_entries.keys.first); }
    await _persist();
  }

  /// A hand mark. Marking drops the video's checkpoint, and marking the show's next episode moves that on to [next].
  /// A failed save leaves the previous state and raises. Changes apply in order.
  Future<void> setWatched(String type, String videoId, bool value, {ContentScope? scope, WatchProgress? next}) {
    final key = (type, videoId, videoScope(videoId, scope));
    final write = (_markWrite ?? Future<void>.value()).then((_) async {
      final entries = {..._entries}, watched = {..._watched}, markedOver = {..._markedOver};
      if (value) {
        _mark(key);
        final old = _entries.remove(key);
        if (old != null && !old.isNext) _markedOver[key] = old;
        if (old != null && old.isNext && next != null) _entries[next.key] = _entries.remove(next.key) ?? next;
      } else {
        _watched.remove(key);
        _marksUnsaved = true;
        final old = _markedOver.remove(key);
        if (old != null) _entries[key] = old;
      }
      try {
        await _persist();
      } catch (_) {
        _entries..clear()..addAll(entries);
        _watched..clear()..addAll(watched);
        _markedOver..clear()..addAll(markedOver);
        _unsaved = _marksUnsaved = false;
        notifyListeners();
        rethrow;
      }
    });
    final settled = write.then<void>((_) {}, onError: (Object _, StackTrace stack) {});
    _markWrite = settled;
    settled.then((_) { if (identical(_markWrite, settled)) _markWrite = null; });
    return write;
  }

  void _mark(VideoKey key) {
    _watched..remove(key)..add(key);
    _marksUnsaved = true;
    // ponytail: the oldest marks go past 5000; the whole list is rewritten on each change. A table if that shows up.
    while (_watched.length > 5000) { _watched.remove(_watched.first); }
  }

  Future<void> remove(String type, String videoId, {ContentScope? scope}) async {
    _entries.remove((type, videoId, videoScope(videoId, scope)));
    // A retry must write again even if a failed write already removed the in-memory entry.
    await _persist();
  }

  Future<void> clear() async {
    _entries.clear();
    _watched.clear();
    _markedOver.clear();
    _marksUnsaved = true;
    await _persist();
  }

  Future<void> _persist() async {
    _unsaved = true;
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    if (_marksUnsaved) {
      final marks = [for (final (type, videoId, scope) in _watched)
        {'type': type, 'videoId': videoId, if (scope != null) 'scope': writeContentScope(scope)}];
      if (!await store('watchedVideos', jsonEncode(marks))) throw StateError('Could not save watched videos');
      _marksUnsaved = false;
    }
    if (!await store('viewingHistory', jsonEncode([for (final p in _entries.values) p.toJson()]))) {
      throw StateError('Could not save viewing progress');
    }
    _unsaved = false;
  }

  @protected
  Future<bool> store(String key, String value) => _prefs!.setString(key, value);
}
