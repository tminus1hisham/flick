import 'package:flutter/material.dart';

import '../addons.dart';
import '../history.dart';
import '../kit/focus.dart';
import '../playback.dart';
import '../stall.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'buffering.dart';
import 'title.dart';

/// The episode Watch Now opens: the latest unfinished one, otherwise the first of the show. History keeps unfinished
/// videos only, so a fully watched episode can't lead to the one after it.
Video? videoToWatch(Meta meta, Iterable<WatchProgress> entries) {
  for (final e in entries) {
    if (e.type != meta.type) continue;
    for (final v in meta.videos) {
      if (v.id == e.videoId && videoScope(v.id, meta.scope) == videoScope(e.videoId, e.scope)) return v;
    }
  }
  final regular = meta.videos.where((v) => (v.season ?? 0) >= 1);
  final videos = (regular.isEmpty ? meta.videos : regular).toList()..sort((a, b) {
    final s = (a.season ?? 0).compareTo(b.season ?? 0);
    return s != 0 ? s : (a.episode ?? 0).compareTo(b.episode ?? 0);
  });
  return videos.firstOrNull;
}

Future<void> _fadeToPlayer(BuildContext context, AddonStream? stream, Playback playback) =>
    play(context, stream, playback, fade: true);

/// Watch Now: the loading panel while the title resolves, then the player, which chooses the stream.
class WatchNowScreen extends StatefulWidget {
  const WatchNowScreen(this.preview, {this.player = _fadeToPlayer, super.key});
  final MetaPreview preview;
  final Future<void> Function(BuildContext, AddonStream?, Playback) player;

  @override
  State<WatchNowScreen> createState() => _WatchNowScreenState();
}

class _WatchNowScreenState extends State<WatchNowScreen> {
  Object? _error;
  bool _covered = false;
  String? _logo, _poster;

  @override
  void initState() {
    super.initState();
    _poster = widget.preview.poster;
    _run();
  }

  void _openTitle() => Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => TitleScreen(widget.preview)));

  Future<void> _run() async {
    final p = widget.preview;
    try {
      final meta = await addons.scopedMeta(p.type, p.id, p.scope);
      if (!mounted) return;
      setState(() {
        _logo = meta.logo;
        _poster = meta.poster ?? p.poster;
      });
      final series = p.type != 'movie';
      final video = series ? videoToWatch(meta, history.entries) : null;
      final Playback? playback = !series
          ? (title: meta.name, subtitle: null, logo: meta.logo, poster: meta.poster ?? p.poster, type: meta.type,
              videoId: meta.id, season: null, episode: null, scope: videoScope(meta.id, meta.scope), meta: meta)
          : video == null ? null : episodePlayback(meta, video);
      // The title page explains what's missing: no episodes yet, or no stream source switched on.
      if (playback == null || addons.streamSources(playback.type, playback.videoId).isEmpty) return _openTitle();
      final played = widget.player(context, null, playback);
      // Once the player has faded in, leaving it shows nothing here but the way back.
      await Future<void>.delayed(FlickTokens.artworkFadeDuration * 2);
      if (mounted) setState(() => _covered = true);
      await played;
      if (!mounted) return;
      // play() may have opened the next episode's stream list above this page.
      final route = ModalRoute.of(context)!;
      if (route.isCurrent) {
        Navigator.pop(context);
      } else {
        Navigator.removeRoute(context, route);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _run();
  }

  Widget _action(String label, VoidCallback action, {bool primary = false}) => context.tv
    ? FocusFrame.button(semanticLabel: label, autofocus: primary, onActivate: action,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: primary ? FlickTokens.accent : FlickTokens.surface2,
            borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
          ),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter, vertical: 12),
            child: Text(label, style: FlickTv.body.copyWith(color: primary ? FlickTokens.onAccent : FlickTokens.textPrimary)))))
    : primary
        ? FilledButton(onPressed: action, child: Text(label))
        : TextButton(onPressed: action, child: Text(label));

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      backgroundColor: FlickTokens.background,
      body: error != null
        ? Center(child: SingleChildScrollView(padding: const EdgeInsets.all(FlickTokens.pageGutter), child: InitialFocus(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.report_outlined, size: 32, color: context.flick.danger),
              const SizedBox(height: 12),
              Semantics(liveRegion: true, child: Text(
                error is AddonException ? friendlyError(error) : "Couldn't open this title. Check your connection and try again.",
                textAlign: TextAlign.center, style: context.tv ? FlickTv.body : FlickText.body)),
              const SizedBox(height: 16),
              Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
                _action('Retry', _retry, primary: true),
                _action('More Info', _openTitle),
                _action('Back', () => Navigator.pop(context)),
              ]),
            ]))))
        : _covered
            ? const SizedBox.expand()
            : BufferingPanel(view: const (phase: BufferPhase.starting, progress: null),
                title: widget.preview.name, logo: _logo, poster: _poster, waiting: true),
    );
  }
}
