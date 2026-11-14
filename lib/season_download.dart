import 'dart:async';

import 'package:background_downloader/background_downloader.dart' show TaskRecord, TaskStatus;
import 'package:flutter/foundation.dart';

import 'addons.dart';
import 'downloads.dart';
import 'history.dart' show ContentScope;
import 'playback.dart';
import 'state.dart';
import 'stream_pick.dart';
import 'torrent.dart';

/// How big a release "Download a season" may pick. Never 4K.
enum DownloadQuality {
  smallest('480p', 'Smallest'),
  balanced('720p', 'Balanced'),
  best('1080p', 'Best');

  const DownloadQuality(this.cap, this.label);
  final String cap, label;

  /// As Settings and the season sheet name it.
  String get full => '$label · up to $cap';
}

/// Whether [videoId] is already downloaded or downloading in any of the three download lists. A failed or cancelled
/// download doesn't count, so a run may try that episode again.
bool episodeHeld(Downloads d, String videoId, ContentScope? scope) {
  bool same(Playback p) => p.videoId == videoId && p.scope == scope;
  bool ok(TaskStatus s) => s != TaskStatus.failed && s != TaskStatus.canceled && s != TaskStatus.notFound;
  bool stream(TaskRecord r) {
    try {
      final p = d.streamOf(r)?.playback;
      return p != null && same(p) && ok(r.status);
    } catch (_) {
      return false; // metadata of some other kind of task
    }
  }

  return d.items.any((x) => x.state != DownloadState.failed && same(x.playback)) ||
      d.records.any(stream) ||
      d.torrentRecords.any((r) => ok(r.status) && same(r.stream.playback));
}

final _storageError = RegExp(r'space|storage|enospc|disk full|no room', caseSensitive: false);

/// Finds a release for each episode of one season and queues it as a download, one episode at a time. No UI: a row
/// listens to it. See design/season-download.md.
class SeasonDownload extends ChangeNotifier {
  /// [lookup] answers an episode's streams (default: every automatic source, failures ignored). [engine], [dir],
  /// [online], [now] and the durations are seams for tests.
  SeasonDownload(this.meta, this.episodes,
      {Future<TorrentEngine> Function()? engine, Future<List<StreamChoice>> Function(Playback)? lookup,
      Future<String> Function(String hash)? dir, Future<bool> Function()? online, DateTime Function()? now,
      Duration? poll, Duration? details})
      : _engineOf = engine ?? torrentEngine,
        _lookup = lookup ?? _find,
        _dirOf = dir ?? downloadDir,
        _online = online ?? networkOnline,
        _now = now ?? DateTime.now,
        _poll = poll ?? const Duration(seconds: 1),
        _details = details ?? const Duration(seconds: 30);

  final Meta meta;
  final List<Video> episodes;
  final Future<TorrentEngine> Function() _engineOf;
  final Future<List<StreamChoice>> Function(Playback) _lookup;
  final Future<String> Function(String hash) _dirOf;
  final Future<bool> Function() _online;
  final DateTime Function() _now;
  final Duration _poll, _details;

  /// The season this run belongs to; a row shows a run only for its own season.
  int? get season => episodes.firstOrNull?.season;

  /// Episodes this run covers, and how many are queued or given up on. Totals count what earlier runs queued too.
  int total = 0, done = 0, queued = 0;

  /// Episodes no release could be added for.
  final missing = <Video>[];

  /// Why each missing episode failed, by video id. For the log, not for the user.
  final reasons = <String, String>{};

  /// Offline: the same episode starts again when the network returns; nothing is counted as failed meanwhile.
  bool waiting = false, running = false, storageFull = false;
  bool _stopped = false;

  // The torrent the last queued episode came from; the next episode prefers it, so a season pack is likely reused.
  String? _pack;

  /// Queues every eligible episode. Does nothing while a run is going.
  Future<void> run() async {
    if (running) return;
    running = true;
    _stopped = false;
    storageFull = false;
    _quality = settings.downloadQuality;
    missing.clear();
    reasons.clear();
    final todo = [for (final v in episodes) if (!_held(v)) v];
    total = queued + todo.length;
    done = queued;
    notifyListeners();
    try {
      try {
        await downloads.refreshEnvironment();
      } catch (_) {} // the storage check then has nothing to compare
      for (final v in todo) {
        if (_stopped || storageFull) break;
        if (_held(v)) {
          total--; // downloaded since the run began
          continue;
        }
        try {
          await _episode(v);
        } catch (e) {
          _miss(v, 'unexpected: $e');
        }
      }
    } finally {
      running = false;
      waiting = false;
      notifyListeners();
    }
  }

  /// Runs again for what is left: queued episodes are held now, so only the rest is eligible.
  Future<void> retry() => run();

  /// Ends the run after the current step. Nothing already queued is removed.
  void stop() {
    if (!running) return;
    _stopped = true;
  }

  bool _held(Video v) {
    final p = episodePlayback(meta, v);
    return episodeHeld(downloads, p.videoId, p.scope);
  }

  void _miss(Video v, String reason) {
    missing.add(v);
    reasons[v.id] = reason;
    done++;
    notifyListeners();
  }

  static Object _identity(AddonStream s) => (s.infoHash?.toLowerCase(), s.fileIdx, s.url);

  static Future<List<StreamChoice>> _find(Playback p) async {
    final found = <StreamChoice>[];
    await Future.wait([
      for (final a in addons.autoSources(p.type, p.videoId))
        addons.streams(a, p.type, p.videoId).then((l) => found.addAll(l.map((s) => (stream: s, addon: a)))).catchError((Object _) {}),
    ]);
    return found;
  }

  /// Ranked, capped, and with the run's pack torrent first when this episode's answers offer it.
  List<StreamChoice> _candidates(List<StreamChoice> found) {
    final cap = qualityRank(_quality.cap);
    final ranked = [
      for (final c in rankStreams(found,
          maxQuality: _quality.cap, metered: false, tv: false,
          foreignLast: settings.audioLanguage == null || settings.audioLanguage!.startsWith('en')))
        if (_allowed(c.stream, cap)) c,
    ];
    final pack = _pack;
    if (pack == null) return ranked;
    final at = ranked.indexWhere((c) => c.stream.infoHash?.toLowerCase() == pack);
    return at <= 0 ? ranked : [ranked[at], ...ranked.take(at), ...ranked.skip(at + 1)];
  }

  // Read once, when a run starts.
  DownloadQuality _quality = DownloadQuality.balanced;

  bool _allowed(AddonStream s, int cap) {
    if (s.url == null && !device.torrentDownloads) return false;
    final quality = describe(s).quality;
    return quality != 'Unknown' && qualityRank(quality) <= cap;
  }

  /// Waits for a network. False when stopped meanwhile.
  Future<bool> _ensureOnline() async {
    while (!_stopped && !await _online()) {
      if (!waiting) {
        waiting = true;
        notifyListeners();
      }
      await Future<void>.delayed(_poll);
    }
    if (waiting) {
      waiting = false;
      notifyListeners();
    }
    return !_stopped;
  }

  Future<void> _episode(Video v) async {
    final playback = episodePlayback(meta, v);
    final failed = <Object>{}; // candidates that failed while online; three is the limit
    while (true) {
      if (!await _ensureOnline()) return;
      var found = const <StreamChoice>[];
      try {
        found = await _lookup(playback);
      } catch (_) {}
      if (_stopped) return;
      if (found.isEmpty) {
        if (!await _online()) continue; // the request may have died with the connection
        return _miss(v, 'no streams');
      }
      var offline = false;
      for (final c in _candidates(found).where((c) => !failed.contains(_identity(c.stream))).take(3 - failed.length)) {
        if (_stopped) return;
        final String? problem;
        try {
          problem = await _queue(c.stream, playback, v);
        } on _StorageFull {
          storageFull = true;
          notifyListeners();
          return;
        }
        if (problem == null) {
          queued++;
          done++;
          notifyListeners();
          return;
        }
        if (_stopped) return;
        if (!await _online()) {
          offline = true;
          break;
        }
        failed.add(_identity(c.stream));
        reasons[v.id] = problem;
      }
      if (offline) continue;
      return _miss(v, reasons[v.id] ?? 'no candidate within the quality limit');
    }
  }

  /// Queues one candidate. Null when it is queued, otherwise why it isn't.
  Future<String?> _queue(AddonStream s, Playback playback, Video v) async {
    if (s.url != null) {
      await _room(s.videoSize);
      try {
        await downloads.enqueueStream(url: s.url!, headers: s.headers, title: playback.title, poster: meta.poster,
            playback: playback, subtitles: s.subtitles);
        return null;
      } catch (e) {
        _storage(e);
        return 'direct link refused: $e';
      }
    }
    final hash = s.infoHash!.toLowerCase();
    final engine = await _engineOf();
    int id;
    try {
      id = await engine.add(magnetFor(s), await _dirOf(hash), downloadOnly: true);
    } catch (e) {
      return 'add failed: $e';
    }
    var kept = false;
    try {
      final deadline = _now().add(_details);
      while (true) {
        if (_stopped) return 'stopped';
        final status = await engine.status(id);
        if (status == null) return 'torrent gone';
        if (status.error != null) return status.error;
        if (status.hasMetadata) break;
        if (!_now().isBefore(deadline)) return 'no details in time';
        await Future<void>.delayed(_poll);
      }
      final videos = (await engine.files(id)).where((f) => isVideo(f.name)).toList();
      final guess = guessFile(videos, season: playback.season, episode: playback.episode);
      final TorrentFile? file;
      if (s.fileIdx != null) {
        // The source answered for this one episode: trust its index unless the names surely say another file.
        final named = videos.where((f) => f.index == s.fileIdx).firstOrNull;
        file = named != null && !(guess.sure && guess.index != named.index) ? named : null;
      } else {
        file = guess.sure ? videos.where((f) => f.index == guess.index).firstOrNull : null;
      }
      if (file == null) return 'no sure file for this episode';
      final old = downloads.of(hash, file.index);
      if (old != null && old.state != DownloadState.failed) return 'file already used by another episode';
      await _room(file.size);
      try {
        await downloads.start(magnetFor(s), playback, file.index, poster: meta.poster, subtitles: s.subtitles, quiet: true);
      } catch (e) {
        _storage(e);
        return 'download refused: $e';
      }
      kept = true;
      _pack = hash;
      return null;
    } finally {
      if (!kept) await _release(engine, id, hash);
    }
  }

  /// A torrent added for a candidate that didn't queue goes, unless a queued download uses it.
  Future<void> _release(TorrentEngine engine, int id, String hash) async {
    if (downloads.items.any((d) => d.hash == hash) || downloads.torrentRecords.any((r) => r.kept.infoHash == hash)) return;
    await engine.remove(id, unlessKept: true).catchError((Object _) {});
  }

  // ponytail: the engine reports no storage error that tells itself apart, so the run compares the file with the free
  // space the downloader last read, and also takes an error that names storage. Replace with the engine's own code
  // if one is added.
  Future<void> _room(int? size) async {
    final free = downloads.freeBytes;
    if (free != null && size != null && size > 0 && downloads.remainingBytes + size > free) throw _StorageFull();
  }

  void _storage(Object e) {
    if (_storageError.hasMatch(e.toString())) throw _StorageFull();
  }
}

class _StorageFull implements Exception {}
