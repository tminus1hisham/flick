import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'torrent_engine.dart';

final _btih = RegExp(r'^urn:btih:([0-9a-f]{40}|[a-z2-7]{32})$', caseSensitive: false);
final _btmh = RegExp(r'^urn:btmh:1220[0-9a-f]{64}$', caseSensitive: false);

/// True when [s] is a magnet link carrying a BitTorrent v1 or v2 info-hash.
bool isMagnet(String s) {
  try {
    final u = Uri.parse(s.trim());
    if (u.scheme != 'magnet') return false;
    final xt = u.queryParametersAll['xt'] ?? const <String>[];
    return xt.any((v) => _btih.hasMatch(v) || _btmh.hasMatch(v));
  } on FormatException {
    return false; // includes bad percent-encoding, which only surfaces when the query is decoded
  }
}

const _videoExtensions = {
  'mp4', 'm4v', 'mkv', 'webm', 'avi', 'mov', 'ts', 'm2ts', 'wmv', 'flv', 'mpg', 'mpeg'
};

/// True when [name] looks like a video the player can stream.
bool isVideo(String name) {
  final dot = name.lastIndexOf('.');
  return dot >= 0 && _videoExtensions.contains(name.substring(dot + 1).toLowerCase());
}

typedef TorrentStatus = ({String name, int peers, int rate, bool hasMetadata, String? error});
typedef TorrentFile = ({int index, String name, int size});

/// Native persistence owns the data directory; ids are refreshed by resumeKept after a restart.
class KeptTorrent {
  const KeptTorrent({
    required this.id, required this.infoHash, required this.magnet, required this.file,
    required this.dir, required this.titleJson, required this.name, required this.size, required this.done,
  });
  final int id;
  final String infoHash, magnet, dir, titleJson, name;
  final int file, size;
  final bool done;

  String get taskId => 'torrent-$infoHash-$file';

  factory KeptTorrent.fromJson(Map<String, Object?> m) => KeptTorrent(
    id: m['id'] as int,
    infoHash: m['infoHash'] as String,
    magnet: m['magnet'] as String,
    file: m['file'] as int,
    dir: m['dir'] as String,
    titleJson: m['titleJson'] as String,
    name: m['name'] as String,
    size: m['size'] as int,
    done: m['done'] as bool,
  );

  Map<String, Object?> toJson() => {
    'id': id, 'infoHash': infoHash, 'magnet': magnet, 'file': file,
    'dir': dir, 'titleJson': titleJson, 'name': name, 'size': size, 'done': done,
  };
}

/// Progress counts bytes in the selected file, never bytes in the whole season pack.
class TorrentProgress {
  const TorrentProgress({
    required this.downloaded, required this.total, required this.done, this.path, this.error, this.waiting = false,
    this.playbackWaiting = false, this.paused = false,
  });
  final int downloaded, total;
  final bool done;
  final bool waiting;
  final bool playbackWaiting, paused;
  final String? path, error;

  double get progress => total > 0 ? (downloaded / total).clamp(0.0, 1.0).toDouble() : 0;
  bool get active => !done && error == null;

  factory TorrentProgress.fromStatus(Map<String, Object?> m) {
    final total = ((m['total'] as num?)?.toInt() ?? 0).clamp(0, 0x7fffffffffffffff).toInt();
    final bytes = ((m['downloaded'] as num?)?.toInt() ?? 0).clamp(0, 0x7fffffffffffffff).toInt();
    final path = m['path'] as String?;
    final error = m['error'] as String?;
    final done = m['done'] == true && total > 0 && bytes >= total &&
        path != null && path.isNotEmpty && error == null;
    return TorrentProgress(
      downloaded: total > 0 ? bytes.clamp(0, total).toInt() : bytes,
      total: total,
      done: done,
      path: done ? path : null,
      error: error,
      waiting: m['waiting'] == true,
      playbackWaiting: m['playbackWaiting'] == true,
      paused: m['paused'] == true,
    );
  }
}

/// The libtorrent4j engine in android/app/src/main/kotlin/dev/local/flick/Torrents.kt.
class TorrentEngine {
  const TorrentEngine._();
  static const _ch = MethodChannel('flick/torrent');

  Future<int> add(String magnet, String dir, {bool downloadOnly = false}) async =>
      (await _ch.invokeMethod<int>('add', {'magnet': magnet, 'dir': dir, 'downloadOnly': downloadOnly}))!;

  Future<Map<String, Object?>> downloadEnvironment() async =>
      (await _ch.invokeMapMethod<String, Object?>('downloadEnvironment'))!;

  Future<void> setDownloadWifiOnly(bool on) => _ch.invokeMethod('setDownloadWifiOnly', {'on': on});

  Future<void> setPlaybackPriority(bool active, List<int> streamingIds) =>
      _ch.invokeMethod('setPlaybackPriority', {'active': active, 'streamingIds': streamingIds});

  /// Null once the torrent has been removed.
  Future<TorrentStatus?> status(int id) async {
    final m = await _ch.invokeMapMethod<String, Object?>('status', {'id': id});
    return m == null
        ? null
        : (
            name: m['name'] as String,
            peers: m['peers'] as int,
            rate: m['rate'] as int,
            hasMetadata: m['hasMetadata'] as bool,
            error: m['error'] as String?,
          );
  }

  Future<TorrentProgress?> downloadStatus(int id) async {
    final m = await _ch.invokeMapMethod<String, Object?>('status', {'id': id});
    return m == null ? null : TorrentProgress.fromStatus(m);
  }

  /// Promotes this entry out of the streaming cache and persists its selected file and title.
  Future<KeptTorrent> keep(int id, int file, {required String titleJson}) async {
    final m = await _ch.invokeMapMethod<String, Object?>(
        'keep', {'id': id, 'file': file, 'titleJson': titleJson});
    return KeptTorrent.fromJson(m!);
  }

  /// Idempotent within the native engine; returned ids belong to the current process.
  Future<List<KeptTorrent>> resumeKept() async => [
    for (final m in (await _ch.invokeListMethod<Map<Object?, Object?>>('resumeKept'))!)
      KeptTorrent.fromJson(Map<String, Object?>.from(m)),
  ];

  /// Empty until metadata has arrived.
  Future<List<TorrentFile>> files(int id) async => [
        for (final m in (await _ch.invokeListMethod<Map<Object?, Object?>>('files', {'id': id}))!)
          (index: m['index'] as int, name: m['name'] as String, size: m['size'] as int),
      ];

  /// Starts downloading [file] and returns its loopback stream URL.
  Future<String> stream(int id, int file) async =>
      (await _ch.invokeMethod<String>('stream', {'id': id, 'file': file}))!;

  /// Stops streaming. A kept download continues until its selected file is complete.
  Future<void> stopStream(int id) => _ch.invokeMethod('stopStream', {'id': id});

  /// Removes the torrent and deletes its data. Retries can protect a pre-existing download.
  Future<void> remove(int id, {bool unlessKept = false}) =>
      _ch.invokeMethod('remove', {'id': id, 'unlessKept': unlessKept});

  /// Stops playback; kept downloads survive, other torrents stay available for 60 seconds.
  Future<void> release(int id) => _ch.invokeMethod('release', {'id': id});

  /// Downloads only [file], fully, and pins the torrent so release and the 60 s timer leave it alone.
  Future<void> download(int id, int file) => _ch.invokeMethod('download', {'id': id, 'file': file});

  /// Progress of pinned [file]; null once the torrent is gone or [file] is no longer pinned.
  Future<NativeTorrentProgress?> progress(int id, int file) async {
    final m = await _ch.invokeMapMethod<String, Object?>('progress', {'id': id, 'file': file});
    return m == null
        ? null
        : (
            bytes: m['bytes'] as int,
            total: m['total'] as int,
            rate: m['rate'] as int,
            peers: m['peers'] as int,
            state: m['state'] as String,
            error: m['error'] as String?,
            path: m['path'] as String?,
          );
  }

  Future<void> pause(int id) => _ch.invokeMethod('pause', {'id': id});

  /// Data saver: pauses ([on]) or resumes the torrent itself, which [pause] does not do for a stream-only one.
  Future<void> holdStream(int id, bool on) => _ch.invokeMethod('holdStream', {'id': id, 'on': on});

  /// Mobile-data bytes used since the app started, or -1 when the device can't tell.
  Future<int> mobileDataUsed() async {
    try {
      return await _ch.invokeMethod<int>('mobileData') ?? -1;
    } on PlatformException {
      return -1;
    } on MissingPluginException {
      return -1;
    }
  }
  Future<void> resume(int id) => _ch.invokeMethod('resume', {'id': id});

  /// Removes a download and deletes its files.
  Future<void> delete(int id) => _ch.invokeMethod('delete', {'id': id});

  /// Removes one file's download and its data; the torrent and its other files stay. True when it was the
  /// torrent's last pinned file and the torrent went too (keeping the other files' data).
  Future<bool> deleteFile(int id, int file) async =>
      await _ch.invokeMethod<bool>('deleteFile', {'id': id, 'file': file}) ?? true;

  /// Asks for the notification permission (Android 13+); true when granted.
  Future<bool> requestNotifications() async => await _ch.invokeMethod<bool>('requestNotifications') ?? false;

  /// The playing file's average bytes per second, which spaces the piece deadlines ahead of the player.
  Future<void> bitrate(int id, int bytesPerSec) =>
      _ch.invokeMethod('bitrate', {'id': id, 'bytesPerSec': bytesPerSec});
}

/// A download rate for display, such as "1.8 MB/s".
String formatRate(int bytesPerSec) => '${(bytesPerSec / (1 << 20)).toStringAsFixed(1)} MB/s';

/// Whether Flick runs on an Android TV. False when it can't tell.
Future<bool> isTv() async {
  try {
    return await TorrentEngine._ch.invokeMethod<bool>('tv') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// Whether any of [addresses] can reach beyond this machine: not loopback, not self-assigned (169.254, fe80).
bool routable(Iterable<InternetAddress> addresses) => addresses.any((a) => !a.isLoopback && !a.isLinkLocal);

/// Whether the device has a validated network. True when it can't tell.
Future<bool> networkOnline() async {
  // Only Android has the native check. ponytail: elsewhere "has an address" stands in for "validated", so a virtual
  // adapter (Hyper-V, WSL) or a router with no internet reads as online; a native check in the runner fixes that.
  if (defaultTargetPlatform != TargetPlatform.android) {
    try {
      return routable([for (final i in await NetworkInterface.list()) ...i.addresses]);
    } catch (_) {
      return true;
    }
  }
  try {
    return await TorrentEngine._ch.invokeMethod<bool>('online') ?? true;
  } catch (_) {
    return true;
  }
}

/// Whether the active network is metered, such as mobile data. False when it can't tell.
Future<bool> networkMetered() async {
  try {
    return await TorrentEngine._ch.invokeMethod<bool>('metered') ?? false;
  } catch (_) {
    return false;
  }
}

/// state is downloading | waiting | playback | paused | done | error.
typedef NativeTorrentProgress = ({int bytes, int total, int rate, int peers, String state, String? error, String? path});

/// The lowercase v1 info-hash in [magnet], or null.
String? infoHashOf(String magnet) {
  for (final v in Uri.parse(magnet.trim()).queryParametersAll['xt'] ?? const <String>[]) {
    final m = _btih.firstMatch(v);
    if (m != null) return m[1]!.toLowerCase();
  }
  return null;
}

/// Where a download's data lives: app storage, never the streaming session folders the engine sweeps.
Future<String> downloadDir(String hash) async {
  if (!RegExp(r'^(?:[0-9a-f]{40}|[a-z2-7]{32})$').hasMatch(hash)) {
    throw ArgumentError.value(hash, 'hash', 'Invalid torrent hash');
  }
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/downloads/$hash');
  await dir.create(recursive: true);
  return dir.path;
}

Future<Directory> _root() async =>
    Directory('${(await getTemporaryDirectory()).path}/flick-torrents');

LibtorrentEngine? _dartEngine;

/// The torrent engine: Kotlin on Android, the shared Dart engine over libtorrent elsewhere. Data left behind by a
/// killed process is swept on the first add.
Future<TorrentEngine> torrentEngine() async =>
    defaultTargetPlatform == TargetPlatform.android ? const TorrentEngine._() : _dartEngine ??= LibtorrentEngine();

/// A fresh directory for one torrent session's data.
Future<Directory> torrentDir() async {
  final root = await _root();
  await root.create(recursive: true);
  return root.createTemp('s');
}

/// Which file to play when a stream names none (enginefs guessFileIdx). A valid [fileIdx]-style choice is the
/// caller's; this picks a unique SxxEyy match, else the sole video ([sure] true), else suggests the largest
/// video for the file list ([sure] false). Null index when there is no video.
({int? index, bool sure}) guessFile(List<TorrentFile> files, {int? season, int? episode}) {
  var videos = files.where((f) => isVideo(f.name)).toList();
  if (season != null && episode != null) {
    final matches = episodeFiles(videos, season: season, episode: episode);
    if (matches.isNotEmpty) videos = matches;
  }
  if (videos.isEmpty) return (index: null, sure: false);
  videos.sort((a, b) => b.size.compareTo(a.size));
  return (index: videos.first.index, sure: videos.length == 1);
}

/// Exact episode names only: reusing a pack must never fall back to its largest or sole file.
List<TorrentFile> episodeFiles(List<TorrentFile> files, {required int season, required int episode}) {
  final pattern = RegExp(r'(?:^|[^0-9])(?:s(\d+)\.?e(\d+)|(\d+)x(\d+))(?![0-9])', caseSensitive: false);
  return files.where((f) => isVideo(f.name) && pattern.allMatches(f.name).any((m) =>
      int.parse(m[1] ?? m[3]!) == season && int.parse(m[2] ?? m[4]!) == episode)).toList();
}
