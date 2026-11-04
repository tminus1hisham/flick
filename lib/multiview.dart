import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'live.dart';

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
}

class NativeMultiviewPlayer implements MultiviewPlayer {
  final _player = Player(configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024));
  late final _controller = VideoController(_player);
  // Silence before either a source opens or audio selection can unmute it.
  late final _ready = _player.setVolume(0);
  @override
  Widget get video => Video(controller: _controller, controls: NoVideoControls, fit: BoxFit.contain);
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
    await _player.open(Media(source.url, httpHeaders: source.headers), play: play);
  }
  @override
  Future<void> volume(double value) async { await _ready; await _player.setVolume(value); }
  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> dispose() => _player.dispose();
}

class LiveTile extends ChangeNotifier {
  LiveTile(this.event, this.client, this.player) {
    _subscriptions.addAll([
      player.errors.listen((message) { if (message.isNotEmpty) _fail('Playback failed. Retry or choose another server.'); }),
      player.buffering.listen((value) { if (!_closed) { buffering = value; notifyListeners(); } }),
      player.completed.listen((value) { if (value) _fail('This live stream stopped. Retry or choose another server.'); }),
    ]);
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

  void _fail(String message) {
    if (_closed) return;
    error = message;
    buffering = false;
    notifyListeners();
  }

  Future<void> start([LiveChannel? target]) async {
    if (_closed || busy) return;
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
    _generation++;
    // Invalidate startup immediately, even while disposal waits for an audio handoff.
    _stop = client.stop();
    _stop!.ignore();
  }

  Future<void> _close() async {
    cancel();
    for (final subscription in _subscriptions) { await subscription.cancel(); }
    try { await player.dispose(); }
    finally { try { await _stop; } finally { super.dispose(); } }
  }
}

class LiveMultiview extends ChangeNotifier {
  LiveMultiview({LiveClient Function(String)? client, MultiviewPlayer Function()? player})
      : _client = client ?? ((id) => LiveClient(session: id)), _player = player ?? NativeMultiviewPlayer.new;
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
    if (selected == null) select(tile);
    tile.start();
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
    for (final tile in tiles) { tile.setBackground(value); }
  }

  Future<void> close() => _shutdown ??= _close();

  Future<void> _close() async {
    _closed = true;
    for (final tile in tiles) { tile.cancel(); }
    await _audio;
    await Future.wait([..._removals, for (final tile in tiles) tile.close()]);
    tiles.clear();
    super.dispose();
  }
}
