import 'dart:async';
import 'dart:math';

import 'addons.dart';
import 'history.dart';
import 'resume_source.dart';
import 'playback.dart' show Playback;
import 'state.dart';
import 'stream_memory.dart';
import 'stream_pick.dart';
import 'torrent.dart';

/// Tuning values; adjust after device measurements.
const raceSize = 3, raceRounds = 3, raceWindow = Duration(seconds: 20);

/// A stream ready for the player.
typedef StartedStream = ({
  String url,
  Map<String, String> headers,
  ({TorrentEngine engine, int id})? torrent,
  String? filename,
  int? size,
  String? hash,
  List<Subtitle> subtitles,
  AddonStream stream,
  Addon? addon,
  int? fileIndex,
  String quality,
});

/// Chooses and opens the stream for one video, and owns its torrent until [close]. [first] is the stream the user
/// tapped, or the same release of the next episode; without one the best stream is looked up. Failures and slow
/// streams move on to the next stream. See design/autostream.md.
class StreamStarter {
  StreamStarter(this.playback, {this.first, this.addon, this.sameAddon = false, this.resume, this.source, this.resolveResume, Future<TorrentEngine> Function()? engine,
      Future<SessionDir> Function()? dir, Duration? window, Duration? poll, DateTime Function()? now})
      : _engineOf = engine ?? torrentEngine,
        _now = now ?? DateTime.now,
        _dirOf = dir ?? _torrentPath,
        _window = window ?? raceWindow,
        _poll = poll ?? const Duration(seconds: 1);

  final Playback playback;
  final AddonStream? first;
  final Addon? addon;
  final bool sameAddon;
  final ResumeSource? resume, source;
  final Future<AddonStream> Function()? resolveResume;
  ResumeSource? get checkpointSource => current == null ? null : current!.addon == null ? source :
    addonResumeSource(current!.stream, current!.addon, file: current!.fileIndex);
  final Future<TorrentEngine> Function() _engineOf;
  final Future<SessionDir> Function() _dirOf;
  final Duration _window, _poll;
  final DateTime Function() _now;

  /// Asked before the first torrent connects; false stops starting.
  Future<bool> Function() confirmTorrents = () async => true;

  /// The user turned down the torrent notice.
  bool declined = false;
  StartedStream? current;
  StartedStream? _previous;
  Future<List<StreamChoice>>? _ranked;
  final _tried = <Object>{};
  bool _firstTried = false, _closed = false, _firstExpired = false;
  int _generation = 0;
  final _moviepireOwner = Object();
  // The release this title last played from, when this lookup offers it again, and when [current] became current.
  Object? _remembered;
  DateTime? _since;

  // The engine lowercases info-hashes; an addon may not.
  static Object _identity(AddonStream s) => s.infoHash?.toLowerCase() ?? s.url ?? s;

  /// Every enabled source's streams, best first. A failed source is left out. Waits briefly after the first useful
  /// answer rather than for the slowest source.
  Future<List<StreamChoice>> _lookup(Duration? duration) {
    return _ranked ??= () async {
      final sources = sameAddon ? [if (addon != null && addons.isEnabled(addon!)) addon!] : addons.autoSources(playback.type, playback.videoId);
      final found = <StreamChoice>[];
      final done = Completer<void>();
      Timer? settle;
      var pending = sources.length;
      if (pending == 0) return const <StreamChoice>[];
      for (final a in sources) {
        unawaited(addons.streams(a, playback.type, playback.videoId).then((streams) {
          found.addAll(streams.map((s) => (stream: s, addon: a)));
          if (found.isNotEmpty) settle ??= Timer(const Duration(seconds: 6), () { if (!done.isCompleted) done.complete(); });
        }).catchError((Object _) {}).whenComplete(() {
          if (--pending == 0 && !done.isCompleted) done.complete();
        }));
      }
      await done.future;
      settle?.cancel();
      final metered = await networkMetered();
      final speed = settings.savedSpeed(metered: metered);
      final ranked = rankStreams(found.toList(),
          runtime: duration != null && duration > Duration.zero ? duration : parseRuntime(playback.meta?.runtime),
          speed: speed,
          metered: metered,
          tv: device.tv,
          maxQuality: settings.maxQuality,
          foreignLast: settings.audioLanguage == null || settings.audioLanguage!.startsWith('en'));
      final mark = settings.streamMark(titleKey(playback));
      final again = mark == null ? null : remembered(ranked, mark);
      if (again == null) return ranked;
      // A release remembered on Wi-Fi stays within today's limit on a metered connection.
      final auto = qualityLimit(metered: metered, tv: device.tv, speed: speed);
      final limit = settings.maxQuality == null ? auto : min(auto, qualityRank(settings.maxQuality!));
      if (qualityRank(describe(again.stream).quality) > limit) return ranked;
      _remembered = _identity(again.stream);
      final at = ranked.indexOf(again);
      return [again, ...ranked.take(at), ...ranked.skip(at + 1)];
    }();
  }

  /// Opens the next stream, or null when nothing is left. [maxQuality] keeps a slow-stream switch from stepping up.
  /// The previous stream keeps playing until the caller adopts the new one and calls [retirePrevious].
  Future<StartedStream?> start({int? maxQuality, Duration? duration}) async {
    if (sameAddon && (addon == null || !addons.isEnabled(addon!))) throw StateError('Source unavailable');
    final generation = ++_generation;
    bool stale() => _closed || generation != _generation;
    final saved = resume;
    if (saved != null) {
      // Exact resume never enters the automatic race, even after a failed open.
      if (_firstTried) return null;
      _firstTried = true;
      final AddonStream? stream;
      Addon? owner;
      if (resolveResume != null) {
        stream = await resolveResume!();
      } else {
        owner = addons.active.where((a) => a.scopeId == saved.provider).firstOrNull;
        if (owner == null) throw StateError('The saved server is disabled or removed.');
        addons.forget();
        final found = owner.isMoviepire
          ? await addons.moviepireStreams(playback.type, playback.videoId, owner: _moviepireOwner)
          : await addons.streams(owner, playback.type, playback.videoId);
        stream = resumeAddon(found, owner, saved);
      }
      if (stale()) return null;
      if (stream == null) throw StateError('The saved server is no longer available.');
      if (stream.url == null && stream.infoHash == null) throw StateError('The saved server cannot play this video.');
      return _try([(stream: stream, addon: owner)], stale);
    }
    var tapped = first;
    if (tapped != null && !_firstTried) {
      _firstTried = true;
      if (_firstExpired && addon?.isMoviepire == true) tapped = await _freshMoviepire(addon!);
      final started = await _try([(stream: tapped, addon: addon)], stale);
      if (started != null || stale() || declined) return started;
    }
    final ranked = await _lookup(duration);
    if (stale()) return null;
    var rounds = raceRounds;
    while (rounds > 0) {
      final left = [
        for (final c in ranked)
          if (!_tried.contains(_identity(c.stream)) &&
              (maxQuality == null || qualityRank(describe(c.stream).quality) <= maxQuality)) c,
      ];
      if (left.isEmpty) return null;
      // A direct link is ready at once, so it never waits on a race.
      // So is the release this title last played from, and trying it costs no round.
      final again = _identity(left.first.stream) == _remembered;
      if (!again) rounds--;
      final group = again || left.first.stream.url != null ? [left.first] : left.where((c) => c.stream.url == null).take(raceSize).toList();
      final started = await _try(group, stale);
      if (started != null || stale() || declined) return started;
      // It no longer works, so the next start goes straight to the race.
      if (again) await settings.saveStreamMark(titleKey(playback), null);
    }
    return null;
  }

  /// A Moviepire link is signed and short-lived, so Retry asks again. Failures reach the player rather than moving on,
  /// because the user may have just cancelled the verification page.
  Future<AddonStream> _freshMoviepire(Addon source) async {
    if (!addons.isEnabled(source)) throw StateError('Moviepire is disabled. Choose another source.');
    final found = await addons.moviepireStreams(playback.type, playback.videoId, owner: _moviepireOwner);
    if (found.isEmpty) throw StateError('No Moviepire source found. Choose another source.');
    return found.first;
  }

  Future<StartedStream?> _try(List<StreamChoice> group, bool Function() stale) async {
    _tried.addAll(group.map((c) => _identity(c.stream)));
    if (stale()) return null;
    final direct = group.first;
    if (direct.stream.url != null) {
      final s = direct.stream;
      return _adopt((url: s.url!, headers: s.headers, torrent: null, filename: s.filename, size: s.videoSize,
          hash: s.videoHash, subtitles: s.subtitles, stream: s, addon: direct.addon, fileIndex: null, quality: describe(s).quality));
    }
    if (!await confirmTorrents()) {
      declined = true;
      return null;
    }
    if (stale()) return null;
    return _race(group, stale);
  }

  StartedStream _adopt(StartedStream started) {
    // Retry can win with the torrent already playing: the engine gives back the same id, so there's nothing to retire.
    if (!_sameTorrent(current, started)) _previous = current;
    current = started;
    _since = _now();
    return started;
  }

  static bool _sameTorrent(StartedStream? a, StartedStream? b) =>
      a?.torrent != null && a?.torrent?.id == b?.torrent?.id;

  /// The first torrent with details, a peer and a playable file wins; the others are removed.
  Future<StartedStream?> _race(List<StreamChoice> group, bool Function() stale) async {
    final engine = await _engineOf();
    final entries = <int, StreamChoice>{};
    await Future.wait([
      for (final c in group)
        () async {
          try {
            final dir = await _dirOf();
            if (stale()) return dir.delete();
            try {
              entries[await engine.add(magnetFor(c.stream), dir.path)] = c;
            } catch (_) {
              await dir.delete();
            }
          } catch (_) {
            // No session directory for this one; the rest still race.
          }
        }(),
    ]);
    StartedStream? winner;
    final deadline = DateTime.now().add(_window);
    while (winner == null && entries.isNotEmpty && !stale() && DateTime.now().isBefore(deadline)) {
      for (final MapEntry(key: id, value: c) in entries.entries.toList()) {
        if (winner != null || stale()) break;
        try {
          final status = await engine.status(id);
          if (status == null) {
            entries.remove(id);
            continue;
          }
          if (status.error != null) throw StateError(status.error!);
          if (!status.hasMetadata) continue;
          // A finished download has no need of peers.
          if (status.peers == 0 && (await engine.downloadStatus(id))?.done != true) continue;
          final file = _file(await engine.files(id), c.stream);
          if (file == null) throw StateError('No playable video');
          final url = await engine.stream(id, file.index);
          if (stale()) break;
          entries.remove(id);
          winner = ((url: url, headers: const {}, torrent: (engine: engine, id: id), filename: file.name, size: file.size,
              hash: c.stream.videoHash, subtitles: c.stream.subtitles, stream: c.stream, addon: c.addon, fileIndex: file.index,
              quality: describe(c.stream).quality));
        } catch (_) {
          await _drop(engine, id);
          entries.remove(id);
        }
      }
      if (winner == null && entries.isNotEmpty && !stale()) await Future<void>.delayed(_poll);
    }
    // Beaten, not failed: still worth trying if the winner turns out slow.
    if (winner != null) _tried.removeAll(entries.values.map((c) => _identity(c.stream)));
    await Future.wait(entries.keys.map((id) => _drop(engine, id)));
    if (winner == null) return null;
    if (stale()) {
      if (!_sameTorrent(current, winner) && !_sameTorrent(_previous, winner)) await _release(winner);
      return null;
    }
    return _adopt(winner);
  }

  TorrentFile? _file(List<TorrentFile> files, AddonStream s) {
    final videos = files.where((f) => isVideo(f.name)).toList();
    if (videos.isEmpty) return null;
    if (resume?.kind == 'torrent') {
      return videos.where((f) => f.index == resume!.file).firstOrNull;
    }
    for (final f in videos) {
      if (f.index == s.fileIdx) return f;
    }
    final index = guessFile(videos, season: playback.season, episode: playback.episode).index;
    return videos.where((f) => f.index == index).firstOrNull;
  }

  Future<void> _drop(TorrentEngine engine, int id) async {
    // The torrent playing now can come back from add under the same id; losing a race must not delete it.
    if (id == current?.torrent?.id || id == _previous?.torrent?.id) return;
    await engine.remove(id, unlessKept: true).catchError((Object _) {});
  }

  /// Stops the stream that was replaced, once the player has moved off it.
  Future<void> retirePrevious() async {
    final previous = _previous;
    _previous = null;
    await _release(previous);
  }

  static Future<void> _release(StartedStream? s) async {
    final t = s?.torrent;
    if (t == null) return;
    await t.engine.stopStream(t.id).catchError((Object _) {});
    await t.engine.release(t.id).catchError((Object _) {});
  }

  /// The stream that was being replaced recovered while its replacement was found: stay on it.
  Future<void> keepPrevious() async {
    final previous = _previous;
    if (previous == null) return;
    final replacement = current;
    current = previous;
    _since = _now();
    _previous = null;
    // It just proved it works, so it stays available if this one stalls again.
    if (replacement != null) _tried.remove(_identity(replacement.stream));
    await _release(replacement);
  }

  /// Retry from the top, after everything failed.
  void reset() {
    _generation++;
    _tried.clear();
    _firstTried = false;
    _firstExpired = true;
    _ranked = null;
    declined = false;
  }

  /// Cancels any race and releases what this starter owns. Safe to call twice.
  Future<void> close() async {
    _closed = true;
    await addons.moviepire.cancel(_moviepireOwner);
    await retirePrevious();
    final owned = current;
    current = null;
    // Held to the end without a switch: the title's next start tries this release first.
    final mark = owned == null ? null : markOf(owned.stream, owned.addon);
    if (mark != null && _since != null && _now().difference(_since!) >= rememberAfter) {
      await settings.saveStreamMark(titleKey(playback), mark).catchError((Object _) => false);
    }
    await _release(owned);
  }
}

/// A torrent session directory: the part of [torrentDir] the starter needs, so tests stay off the file system.
typedef SessionDir = ({String path, Future<void> Function() delete});

Future<SessionDir> _torrentPath() async {
  final dir = await torrentDir();
  return (path: dir.path, delete: () => dir.delete(recursive: true).then((_) {}, onError: (Object _) {}));
}
