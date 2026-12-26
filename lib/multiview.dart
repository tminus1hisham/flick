import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'audio_focus.dart';
import 'live.dart';
import 'player_keys.dart' show LiveSeekRange, liveSeekRange;
import 'stall.dart';
import 'torrent.dart' show networkOnline;

int multiviewLimit(Size size, {required bool tv}) => tv ? 6 : size.shortestSide < 600 ? 2 : 4;

int multiviewColumns(int count, Size size) {
  final columns = count <= 2 ? count : count <= 4 ? 2 : 3;
  return size.width >= size.height ? columns : (count / columns).ceil();
}

abstract class MultiviewPlayer {
  Widget get video;
  bool get playing;
  Stream<String> get errors;
  Stream<bool> get buffering;
  Stream<bool> get completed;
  Future<void> open(LiveSource source, {required bool play});
  Future<void> volume(double value);
  Future<void> play();
  Future<void> pause();
  Future<void> dispose();
  /// The cached interval around the playhead; null while nothing is seekable.
  ValueListenable<LiveSeekRange?> get range;
  Duration get position;
  Future<void> seek(Duration to);
}

class NativeMultiviewPlayer implements MultiviewPlayer {
  final _player = Player(configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024));
  late final _controller = VideoController(_player);
  // Silence before either a source opens or audio selection can unmute it.
  late final _ready = _player.setVolume(0);
  @override
  final ValueNotifier<LiveSeekRange?> range = ValueNotifier(null);
  // Same seekable-range source as the single Live player.
  late final _observe = (_player.platform as NativePlayer).observeProperty('demuxer-cache-state',
    (cache) async => range.value = liveSeekRange(cache, _player.state.position));
  @override
  Duration get position => _player.state.position;
  @override
  Future<void> seek(Duration to) => _player.seek(to);
  @override
  Widget get video => Video(controller: _controller, controls: NoVideoControls, fit: BoxFit.contain,
    // LiveTile owns background pause/resume and remembers manual pauses.
    pauseUponEnteringBackgroundMode: false);
  @override
  bool get playing => _player.state.playing;
  @override
  Stream<String> get errors => _player.stream.error;
  @override
  Stream<bool> get buffering => _player.stream.buffering;
  @override
  Stream<bool> get completed => _player.stream.completed;
  @override
  Future<void> open(LiveSource source, {required bool play}) async {
    await _ready;
    await _observe;
    range.value = null;
    await _player.open(Media(source.url, httpHeaders: source.headers), play: play);
  }
  @override
  Future<void> volume(double value) async { await _ready; await _player.setVolume(value); }
  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> dispose() async { await _player.dispose(); range.dispose(); }
}

class LiveTile extends ChangeNotifier {
  LiveTile(this.event, this.client, this.player) {
    _subscriptions.addAll([
      player.errors.listen((message) { if (message.isNotEmpty) _fail('Playback failed. Retry or choose another server.'); }),
      player.buffering.listen((value) { if (!_closed) { buffering = value; _watchStall(); notifyListeners(); } }),
      player.completed.listen((value) { if (value) _fail('This live stream stopped. Retry or choose another server.'); }),
    ]);
    player.range.addListener(_rangeChanged);
  }

  /// Whether ±10 s can move within this tile's cached range.
  bool get seekable => player.range.value != null;
  bool _seekable = false;
  Duration? _target;
  DateTime _targetAt = DateTime(0);

  // Rebuild only when the buttons enable or disable, not on every cache update.
  void _rangeChanged() {
    if (_closed || seekable == _seekable) return;
    _seekable = seekable;
    notifyListeners();
  }

  /// Seeks this tile alone by [seconds], clamped to its cached range; presses within a second add up.
  Future<void> nudge(int seconds) async {
    final range = player.range.value;
    if (_closed || busy || error != null || range == null) return;
    final now = DateTime.now();
    final from = _target != null && now.difference(_targetAt) < const Duration(seconds: 1) ? _target! : player.position;
    final to = from + Duration(seconds: seconds);
    final target = _target = to < range.start ? range.start : to > range.end ? range.end : to;
    _targetAt = now;
    try { await player.seek(target); } catch (_) { _fail('Could not seek this stream. Retry.'); }
  }
  final LiveEvent event;
  final LiveClient client;
  final MultiviewPlayer player;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  List<LiveChannel> channels = [];
  LiveChannel? channel;
  LiveChannel? _retryChannel;
  bool busy = false, buffering = false, paused = false, background = false;
  bool _closed = false, _resume = false;
  int _generation = 0;
  String? error;
  Future<void>? _shutdown;
  Future<void>? _stop;

  Timer? _stall;
  int _attempts = 0;

  /// Reopens a stalled tile under the same limits as the single Live player. Errors and ended streams already offer Retry.
  // ponytail: a picture that freezes without mpv reporting buffering isn't noticed; add StuckWatch if it happens.
  void _watchStall() {
    _stall?.cancel();
    if (_closed || error != null) return;
    if (!buffering) {
      _stall = Timer(steadyLimit, () => _attempts = 0);
      return;
    }
    _stall = Timer(stallLimit, () async {
      final online = await networkOnline();
      if (_closed || !buffering || error != null) return;
      if (!online || busy || paused || background) { _watchStall(); return; }
      if (_attempts >= liveRetries) { _fail('This live stream stopped. Retry or choose another server.'); return; }
      _attempts++;
      await start(channel, true);
      if (_closed) return;
      // One failed lookup isn't the end while attempts remain.
      if (error != null && _attempts < liveRetries) { error = null; notifyListeners(); }
      // The reopened stream may never report buffering again if it is dead.
      _watchStall();
    });
  }

  void _fail(String message) {
    if (_closed) return;
    _stall?.cancel();
    error = message;
    buffering = false;
    notifyListeners();
  }

  /// [auto] is a stalled tile reopening itself; the viewer asking starts the attempts afresh.
  Future<void> start([LiveChannel? target, bool auto = false]) async {
    if (_closed || busy) return;
    if (!auto) _attempts = 0;
    final generation = ++_generation;
    busy = true;
    error = null;
    notifyListeners();
    try {
      if (channels.isEmpty || !channels.any((c) => c.available)) channels = await client.channels(event);
      if (_closed || generation != _generation) return;
      final next = target ?? _retryChannel ?? channel ?? channels.where((c) => c.available).firstOrNull;
      if (next == null) { error = 'No available servers. Retry to refresh.'; return; }
      _retryChannel = next;
      final source = await client.prepare(next);
      if (_closed || generation != _generation) return;
      await client.commit(source);
      if (_closed || generation != _generation) return;
      channel = next;
      await player.open(source, play: !background && !paused);
      if (_closed || generation != _generation) return;
      if (background || paused) { await player.pause(); }
      else if (!player.playing) { await player.play(); }
      _retryChannel = null;
    } catch (e) {
      if (!_closed && generation == _generation) {
        error = liveError(e);
      }
    } finally {
      if (!_closed && generation == _generation) { busy = false; notifyListeners(); }
    }
  }

  Future<void> toggle() async {
    if (_closed) return;
    try {
      if (paused) { if (!background) await player.play(); } else { await player.pause(); }
      if (!_closed) { paused = !paused; notifyListeners(); }
    } catch (_) { _fail('Could not change playback. Retry.'); }
  }

  /// Pauses or resumes for the system (a call, unplugged headphones). Unlike [toggle], [paused] changes at once, so a
  /// second event can't flip it back.
  Future<void> setPaused(bool value) async {
    if (_closed || paused == value) return;
    paused = value;
    notifyListeners();
    try {
      if (value) { await player.pause(); }
      else if (background) { _resume = true; }
      else if (!busy) { await player.play(); }
    } catch (_) { _fail('Could not change playback. Retry.'); }
  }

  Future<void> setBackground(bool value) async {
    if (background == value) return;
    background = value;
    if (_closed) return;
    try {
      if (value) {
        _resume = player.playing || busy;
        await player.pause();
      } else if (_resume && !paused && !busy && channel != null) { await player.play(); }
    } catch (_) { _fail('Could not resume this stream. Retry.'); }
  }

  Future<void> live() async { paused = false; _retryChannel = null; await start(channel); }

  Future<void> close() => _shutdown ??= _close();

  void cancel() {
    if (_closed) return;
    _closed = true;
    _stall?.cancel();
    _generation++;
    // Invalidate startup immediately, even while disposal waits for an audio handoff.
    _stop = client.stop();
    _stop!.ignore();
  }

  Future<void> _close() async {
    cancel();
    player.range.removeListener(_rangeChanged);
    for (final subscription in _subscriptions) { await subscription.cancel(); }
    try { await player.dispose(); }
    finally { try { await _stop; } finally { super.dispose(); } }
  }
}

class LiveMultiview extends ChangeNotifier {
  LiveMultiview({LiveClient Function(String)? client, MultiviewPlayer Function()? player})
      : _client = client ?? ((id) => LiveClient(session: id)), _player = player ?? NativeMultiviewPlayer.new {
    audioFocus.attach(this,
      pause: () {
        _held = tiles.where((t) => !t.paused).toList();
        for (final tile in _held) { tile.setPaused(true); }
      },
      resume: () { for (final tile in _held) { tile.setPaused(false); } },
      denied: () { notice = audioBusy; notifyListeners(); });
  }

  /// The tiles a call paused, so one the viewer had already paused stays paused.
  List<LiveTile> _held = const [];

  // One request for the whole screen: any tile that is on keeps the sound.
  void _focus() {
    if (_closed) return;
    final on = !_background && tiles.any((t) => !t.paused && t.error == null);
    if (on && notice == audioBusy) { notice = null; notifyListeners(); }
    audioFocus.playing(this, on);
  }

  final LiveClient Function(String) _client;
  final MultiviewPlayer Function() _player;
  final tiles = <LiveTile>[];
  LiveTile? selected;
  static int _nextId = 0;
  bool _closed = false, _background = false;
  Future<void> _audio = Future.value();
  final _removals = <Future<void>>[];
  String? notice;
  Future<void>? _shutdown;

  bool contains(LiveEvent event) => tiles.any((t) => t.event.id == event.id && t.event.sport == event.sport);

  void add(LiveEvent event, int limit) {
    if (_closed || contains(event) || tiles.length >= limit) return;
    final tile = LiveTile(event, _client('multiview-${++_nextId}'), _player())..background = _background;
    tiles.add(tile);
    tile.addListener(_focus);
    if (selected == null) select(tile);
    tile.start();
    _focus();
    notifyListeners();
  }

  Future<void> select(LiveTile tile) {
    if (_closed || !tiles.contains(tile)) return _audio;
    selected = tile;
    notifyListeners();
    _audio = _audio.then((_) async {
      if (_closed) return;
      // Complete every mute before unmuting; failure leaves the new tile silent.
      for (final other in List.of(tiles)) {
        if (other != tile) await other.player.volume(0);
      }
      if (!_closed && selected == tile && tiles.contains(tile)) await tile.player.volume(100);
    }).catchError((Object _) {
      if (!_closed) { notice = 'Could not change audio. Select a stream to retry.'; notifyListeners(); }
    });
    return _audio;
  }

  Future<void> remove(LiveTile tile) {
    if (!tiles.remove(tile)) return Future.value();
    tile.cancel();
    final wasSelected = selected == tile;
    if (wasSelected) selected = null;
    _focus();
    notifyListeners();
    // Disposal joins the audio queue so a removed tile is silent before a new one speaks.
    final closed = _audio.then((_) => tile.close());
    _audio = closed.catchError((Object _) {});
    final work = closed.then((_) async {
      if (!_closed && wasSelected && selected == null && tiles.isNotEmpty) await select(tiles.first);
    });
    _removals.add(work);
    work.whenComplete(() => _removals.remove(work)).ignore();
    return work;
  }

  void resize(int limit) {
    if (tiles.length <= limit) return;
    final keep = [?selected, ...tiles.where((t) => t != selected)].take(limit).toSet();
    for (final tile in List.of(tiles)) {
      if (!keep.contains(tile)) {
        remove(tile).catchError((Object _) {
          if (!_closed) { notice = 'Could not fully close a removed stream. Leave Multiview and retry.'; notifyListeners(); }
        });
      }
    }
    notice = 'Screen size changed. Multiview now allows $limit streams.';
    notifyListeners();
  }

  void background(bool value) {
    _background = value;
    _focus();
    for (final tile in tiles) { tile.setBackground(value); }
  }

  Future<void> close() => _shutdown ??= _close();

  Future<void> _close() async {
    _closed = true;
    audioFocus.detach(this);
    for (final tile in tiles) { tile.cancel(); }
    await _audio;
    await Future.wait([..._removals, for (final tile in tiles) tile.close()]);
    tiles.clear();
    super.dispose();
  }
}
