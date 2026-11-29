import 'dart:async';

import 'package:flutter/material.dart';

import '../addons.dart';
import '../drama_feed.dart';
import '../playback.dart';
import '../state.dart';
import '../sleep_timer.dart';
import '../stream_start.dart';
import '../theme.dart';
import '../touch_lock.dart';
import '../upnext.dart';
import 'player.dart';

/// Keeps the feed route in place while individual shared-player pages are replaced.
class DramaFeedScreen extends StatefulWidget {
  const DramaFeedScreen({required this.starter, this.start, this.restart = false,
    this.companionRequest, super.key});
  final StreamStarter starter;
  final Duration? start;
  final bool restart;
  final String? companionRequest;

  @override
  State<DramaFeedScreen> createState() => _DramaFeedScreenState();
}

class _DramaFeedScreenState extends State<DramaFeedScreen> with WidgetsBindingObserver {
  late DramaFeedSession _active = DramaFeedSession(widget.starter);
  final _lock = TouchLock();
  DramaFeedSession? _standby;
  Future<DramaFeedSession?>? _preparing;
  String? _attempted;
  int _generation = 0, _direction = 1;
  bool _busy = false, _moved = false, _foreground = true;
  double? _volume, _rate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _cancelPreparation() {
    _generation++;
    final standby = _standby;
    _standby = null;
    _preparing = null;
    if (standby != null) unawaited(standby.close());
  }

  Future<DramaFeedSession?> _prepare(Video video) {
    if (_standby?.playback.videoId == video.id && _preparing != null) return _preparing!;
    final active = _active;
    final generation = ++_generation;
    _attempted = video.id;
    return _preparing = () async {
      DramaFeedSession? session;
      try {
        final next = await resolveEpisode(active.starter, video);
        if (!mounted || generation != _generation) return null;
        session = DramaFeedSession(StreamStarter(next.playback, first: next.stream,
          addon: next.addon, sameAddon: true));
        _standby = session;
        await session.prepare();
        if (!mounted || generation != _generation || session.closed) {
          await session.close();
          return null;
        }
        return session;
      } catch (_) {
        if (session != null) await session.close();
        if (generation == _generation) { _standby = null; _preparing = null; }
        return null; // A speculative failure must never interrupt the current page.
      }
    }();
  }

  void _progress(Duration position, bool allowed) {
    if (!settings.autoplayNext) { _cancelPreparation(); return; }
    if (!allowed || !_foreground || _busy) return;
    final video = adjacentDramaVideo(_active.playback, 1);
    if (video == null || _attempted == video.id ||
        addons.dramaWave.access(video.id) != DramaWaveAccess.free ||
        !prepareDramaNext(position, _active.engine.state.duration)) { return; }
    unawaited(_prepare(video));
  }

  Future<void> _move(int direction, {NextStream? selected}) async {
    if (_busy || !_foreground || !mounted) return;
    final video = selected == null ? adjacentDramaVideo(_active.playback, direction)
      : _active.playback.meta!.videos.firstWhere((v) => v.id == selected.playback.videoId);
    if (video == null) { throw StateError(direction > 0 ? 'This is the last episode.' : 'This is the first episode.'); }
    _busy = true;
    final old = _active;
    DramaFeedSession? next;
    try {
      if (_attempted == video.id && _preparing != null) next = await _preparing;
      if (!mounted || !_foreground) return;
      final addon = old.starter.current?.addon ?? old.starter.addon;
      if (addon == null || !addons.isEnabled(addon)) throw StateError('Source unavailable');
      if (next?.error != null || next?.closed == true) { await next?.close(); next = null; }
      if (next == null) {
        _cancelPreparation();
        final resolved = selected ?? await resolveEpisode(old.starter, video);
        if (!mounted || !_foreground) return;
        next = DramaFeedSession(StreamStarter(resolved.playback, first: resolved.stream,
          addon: resolved.addon, sameAddon: true));
      }
      if (!mounted || !_foreground) { await next.close(); return; }
      _volume = old.engine.state.volume;
      _rate = old.engine.state.rate;
      await old.engine.pause();
      if (!mounted || !_foreground) { await next.close(); return; }
      _generation++;
      _standby = null;
      _preparing = null;
      _attempted = null;
      final index = old.playback.meta!.videos.indexWhere((v) => v.id == video.id);
      final current = old.playback.meta!.videos.indexWhere((v) => v.id == old.playback.videoId);
      sleepTimer.handOff();
      setState(() {
        _direction = index >= current ? 1 : -1;
        _active = next!;
        _moved = true;
      });
      // The outgoing PlayerScreen saves its checkpoint during disposal first.
      WidgetsBinding.instance.addPostFrameCallback((_) { unawaited(old.close()); });
    } catch (_) {
      if (next != null && !identical(next, _active)) {
        if (identical(next, _standby)) { _cancelPreparation(); }
        await next.close();
      }
      rethrow;
    } finally {
      _busy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) { _cancelPreparation(); _attempted = null; }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelPreparation();
    final active = _active;
    // Descendants dispose after this host; their final history save still needs the engine state.
    scheduleMicrotask(() { unawaited(active.close()); });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _active;
    final following = adjacentDramaVideo(session.playback, 1);
    return TweenAnimationBuilder<double>(
      key: ValueKey(session),
      tween: Tween(begin: _moved ? _direction.toDouble() : 0, end: 0),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.sheetDuration,
      curve: FlickTokens.curveOut,
      builder: (_, value, child) => ClipRect(child: FractionalTranslation(
        translation: Offset(0, value), child: child)),
      child: PlayerScreen(
        key: ValueKey(session.playback.videoId), title: session.playback.title,
        starter: session.starter, playback: session.playback,
        engine: session.engine, prepared: session.opened,
        start: _moved ? Duration.zero : widget.start,
        restart: !_moved && widget.restart, touchLock: _lock,
        companionRequest: _moved ? null : widget.companionRequest,
        initialVolume: _volume, initialRate: _rate,
        onFeedProgress: _progress, onFeedNext: _move,
        onFeedSuspend: () { _cancelPreparation(); _attempted = null; },
        onFeedSelect: (next) => _move(1, selected: next),
        next: following == null ? null : Future<NextUp?>.value((
          episode: (label: episodeLabel(following.season, following.episode),
            title: following.title, thumbnail: following.thumbnail),
          resolve: () async => null,
        )),
        resolveEpisode: (video) => resolveEpisode(session.starter, video),
      ),
    );
  }
}
