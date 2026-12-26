import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../addons.dart';
import '../kit/focus.dart';
import '../player_keys.dart' show playerTime;
import '../state.dart' show device, history, settings;
import '../theme.dart';
import '../upnext.dart' show episodeLabel, nextVideo;
import '../widgets.dart' show NetImage;
import 'watched.dart' show NextMarker, ThumbnailProgress;

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The player's Episodes panel, built around jumping to the next episode and seeing where the viewer left off: Now
/// playing, a large Next, then the whole season in order. Spec:
/// docs/superpowers/specs/2026-12-04-player-episodes-resume-design.md.
class EpisodesPanel extends StatefulWidget {
  const EpisodesPanel({required this.meta, required this.current, required this.resolve, this.position, this.duration,
    super.key});
  final Meta meta;
  final String current;
  final Future<Object?> Function(Video) resolve;

  /// The playing episode's live position, fresher than its saved checkpoint.
  final Duration? position, duration;

  @override
  State<EpisodesPanel> createState() => _EpisodesPanelState();
}

class _EpisodesPanelState extends State<EpisodesPanel> {
  late final Video? _playing = widget.meta.videos.where((v) => v.id == widget.current).firstOrNull;
  late final Video? _next = nextVideo(widget.meta.videos, widget.current);
  late int _season = _playing?.season ?? widget.meta.videos.first.season ?? 0;
  bool _choosing = false;
  String? _opening, _error;

  bool get _tv => context.tv && !device.desktop;
  TextStyle get _meta => (_tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary);
  TextStyle get _label => _meta.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2);
  TextStyle get _number => monoStyle.copyWith(fontSize: _tv ? 14 : 12, height: 16 / 12, color: FlickTokens.textSecondary);

  Future<void> _select(Video video) async {
    if (_opening != null) return;
    if (video.id == widget.current) { Navigator.pop(context); return; }
    setState(() { _opening = video.id; _error = null; });
    try {
      final result = await widget.resolve(video);
      if (mounted) { Navigator.pop(context, result); }
    } catch (error) {
      if (mounted) {
        setState(() {
          _opening = null;
          _error = error is DramaWaveException ? error.toString()
              : 'Could not open this episode from the current source. Try again.';
        });
      }
    }
  }

  bool _future(Video v) => v.released?.isAfter(DateTime.now()) == true;
  String _airs(Video v) {
    final d = v.released!.toLocal();
    return 'Airs ${d.day} ${_months[d.month - 1]}${d.year == DateTime.now().year ? '' : ' ${d.year}'}';
  }
  bool _watched(Video v) => history.isWatched(widget.meta.type, v.id, scope: widget.meta.scope);

  /// Position and length while started: the live player for the playing episode, its checkpoint for the others.
  (Duration, Duration)? _progress(Video v) {
    if (v.id == widget.current && widget.position != null && (widget.duration ?? Duration.zero) > Duration.zero) {
      return (widget.position!, widget.duration!);
    }
    final entry = history.entry(widget.meta.type, v.id, scope: widget.meta.scope);
    return entry != null && !entry.isNext && entry.position > Duration.zero && entry.duration > Duration.zero
        ? (entry.position, entry.duration) : null;
  }

  String? _left((Duration, Duration)? p) =>
      p == null || p.$2 <= p.$1 ? null : '${playerTime(p.$2 - p.$1)} left';

  String _number2(Video v) => (v.episode ?? 0).toString().padLeft(2, '0');

  Widget _thumb(Video v, {required bool watched}) {
    final picture = v.thumbnail == null ? const ColoredBox(color: FlickTokens.surface2) : NetImage(v.thumbnail!, icon: false);
    // Pictures can give the story away, so unwatched ones blur on request; the playing episode is already seen.
    final hidden = settings.hideSpoilers && !watched && v.id != widget.current;
    final progress = _progress(v);
    return ClipRRect(borderRadius: BorderRadius.circular(FlickTokens.artworkRadius), child: Stack(fit: StackFit.expand, children: [
      Opacity(opacity: watched && progress == null ? 0.55 : 1,
        child: hidden ? ImageFiltered(key: const ValueKey('spoiler'), imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: picture)
          : picture),
      if (progress != null) ThumbnailProgress(value: progress.$1.inMilliseconds / progress.$2.inMilliseconds)
      else if (watched) const ThumbnailProgress(value: 1, watched: true),
    ]));
  }

  Widget _slashed(String text, TextStyle style) => Row(mainAxisSize: MainAxisSize.min, children: [
    const SlashMarker(), const SizedBox(width: FlickTokens.grid * 2), Text(text, style: style),
  ]);

  Widget _seasonPicker(List<int> seasons, int count) {
    String name(int s) => s == 0 ? 'Specials' : 'Season $s';
    final body = _tv ? FlickTv.body : FlickText.body;
    final field = Container(height: FlickTokens.minTouchTarget, padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: FlickTokens.surface2, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
      child: Row(children: [
        Expanded(child: Text(name(_season), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: body.copyWith(fontWeight: FontWeight.w700))),
        Text('$count ${count == 1 ? 'episode' : 'episodes'}', style: _meta),
        if (seasons.length > 1) ...[const SizedBox(width: 8),
          Icon(_choosing ? Icons.expand_less : Icons.expand_more, size: 20, color: FlickTokens.textSecondary)],
      ]));
    if (seasons.length < 2) return field;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FocusFrame.button(compact: false, semanticLabel: '${name(_season)}, choose season',
        onActivate: _opening != null ? null : () => setState(() => _choosing = !_choosing), child: field),
      if (_choosing) Padding(padding: const EdgeInsets.only(top: 4), child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 288),
        child: DecoratedBox(
          decoration: BoxDecoration(color: FlickTokens.surface2, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 4), children: [
            for (final s in seasons) Semantics(selected: s == _season, child: FocusFrame.button(compact: false,
              autofocus: s == _season, semanticLabel: name(s),
              onActivate: () => setState(() { _season = s; _choosing = false; _error = null; }),
              child: SizedBox(height: FlickTokens.minTouchTarget, child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  Visibility(visible: s == _season, maintainSize: true, maintainAnimation: true, maintainState: true,
                    child: const SlashMarker()),
                  const SizedBox(width: 8),
                  Expanded(child: Text(name(s), style: body.copyWith(fontWeight: s == _season ? FontWeight.w700 : null))),
                ]))))),
          ])))),
    ]);
  }

  Widget _nowPlaying(Video v) {
    final progress = _progress(v);
    final left = _left(progress);
    final title = '${_number2(v)} · ${v.title}';
    return Semantics(selected: true, child: FocusFrame.button(outline: true, compact: false,
      autofocus: _tv && (_next == null || _future(_next) || _next.season != _season),
      semanticLabel: 'Now playing, ${episodeLabel(v.season, v.episode)} · ${v.title}${left == null ? '' : ', $left'}',
      onActivate: () => Navigator.pop(context),
      child: Padding(padding: const EdgeInsets.all(8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _slashed('NOW PLAYING', _label),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: (_tv ? FlickTv.body : FlickText.cardTitle).copyWith(fontWeight: FontWeight.w700))),
          if (left != null) ...[const SizedBox(width: 12), Text(left, style: _number)],
        ]),
        if (progress != null) ...[
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(2), child: SizedBox(height: 4, child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: FlickTokens.outline),
            FractionallySizedBox(alignment: Alignment.centerLeft,
              widthFactor: (progress.$1.inMilliseconds / progress.$2.inMilliseconds).clamp(0.0, 1.0),
              child: const ColoredBox(color: FlickTokens.progress)),
          ]))),
        ],
      ]))));
  }

  Widget _nextBlock(Video v) {
    final future = _future(v);
    final watched = _watched(v);
    final opening = _opening == v.id;
    final line = opening ? 'Opening episode…' : future ? _airs(v) : null;
    return FocusFrame.button(outline: true, compact: false, autofocus: _tv && !future,
      semanticLabel: 'Next, ${episodeLabel(v.season, v.episode)} · ${v.title}${line == null ? '' : ', $line'}',
      onActivate: future || _opening != null ? null : () => _select(v),
      child: Padding(padding: const EdgeInsets.all(8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: _tv ? 104 : 88, child: _thumb(v, watched: watched)),
        const SizedBox(height: 8),
        Row(children: [
          const NextMarker(),
          const Spacer(),
          Icon(Icons.skip_next, size: 20, color: future ? FlickTokens.textSecondary : FlickTokens.textPrimary),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Text(_number2(v), style: _number),
          const SizedBox(width: 8),
          Expanded(child: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: (_tv ? FlickTv.body : FlickText.cardTitle).copyWith(fontWeight: FontWeight.w700))),
        ]),
        if (line != null) Padding(padding: const EdgeInsets.only(top: 2),
          child: Semantics(liveRegion: opening, child: Text(line,
            style: _meta.copyWith(color: future && !opening ? FlickTokens.warning : null)))),
      ])));
  }

  Widget _row(Video v) {
    final playing = v.id == widget.current;
    final next = v.id == _next?.id;
    final future = _future(v);
    final watched = _watched(v);
    final left = _left(_progress(v));
    final strong = _meta.copyWith(color: FlickTokens.textPrimary, fontWeight: FontWeight.w700);
    final Widget? status = _opening == v.id ? Semantics(liveRegion: true, child: Text('Opening episode…', style: _meta))
        : playing ? _slashed('Playing', strong)
        : next && !future ? const NextMarker()
        : future ? Text(_airs(v), style: _meta.copyWith(color: FlickTokens.warning))
        : left != null ? Text(left, style: _meta)
        : watched ? Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.check, size: 14, color: FlickTokens.success),
            const SizedBox(width: 4), Text('Watched', style: _meta)])
        : null;
    final words = playing ? 'Playing' : next && !future ? 'Next' : future ? _airs(v) : left ?? (watched ? 'Watched' : null);
    return Semantics(selected: playing, child: FocusFrame.button(outline: true, compact: false, key: ValueKey(v.id),
      semanticLabel: '${episodeLabel(v.season, v.episode)} · ${v.title}${words == null ? '' : ', $words'}',
      onActivate: future || _opening != null ? null : () => _select(v),
      child: ConstrainedBox(constraints: BoxConstraints(minHeight: _tv ? 72 : 64), child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(children: [
          SizedBox(width: 80, height: 45, child: _thumb(v, watched: watched)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Text(_number2(v), style: _number),
              const SizedBox(width: 8),
              Expanded(child: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: (_tv ? FlickTv.body : FlickText.body).copyWith(fontWeight: FontWeight.w600,
                  color: future ? FlickTokens.textSecondary : FlickTokens.textPrimary))),
            ]),
            if (status != null) Padding(padding: const EdgeInsets.only(top: 2), child: status),
          ])),
        ])))));
  }

  @override
  Widget build(BuildContext context) {
    final seasons = widget.meta.videos.map((v) => v.season ?? 0).toSet().toList()..sort();
    final videos = widget.meta.videos.where((v) => (v.season ?? 0) == _season).toList()
      ..sort((a, b) => (a.episode ?? 0).compareTo(b.episode ?? 0));
    final beside = context.tv || device.desktop;
    final left = beside ? 24.0 : 12.0;
    final right = _tv ? FlickTv.insetH : left;
    final playing = _playing != null && (_playing.season ?? 0) == _season ? _playing : null;
    final next = _next != null && (_next.season ?? 0) == _season ? _next : null;
    final divider = const ColoredBox(color: FlickTokens.surface2, child: SizedBox(height: 1, width: double.infinity));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: EdgeInsets.fromLTRB(left, beside ? FlickTv.insetV : 12, right, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: FlickTokens.minTouchTarget, child: Row(children: [
            Expanded(child: Text('Episodes', style: _tv ? FlickTv.railHeading : FlickText.railHeading)),
            Tooltip(message: 'Close episodes', child: FocusFrame.button(iconOnly: true, semanticLabel: 'Close episodes',
              onActivate: () => Navigator.pop(context),
              child: const SizedBox.square(dimension: 48, child: Icon(Icons.close, size: 20)))),
          ])),
          const SizedBox(height: 4),
          _seasonPicker(seasons, videos.length),
          if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(liveRegion: true, child: Text(_error!,
              style: (_tv ? FlickTv.body : FlickText.body).copyWith(color: context.flick.danger)))),
          const SizedBox(height: 12),
          divider,
        ])),
      Expanded(child: ListView(padding: EdgeInsets.fromLTRB(left - 8, 12, right - 8, 12), children: [
        if (playing != null) ...[_nowPlaying(playing), const SizedBox(height: 8)],
        if (next != null) ...[_nextBlock(next), const SizedBox(height: 16)],
        Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 4), child: Text(
          '${_season == 0 ? 'SPECIALS' : 'SEASON $_season'} · ${videos.length} ${videos.length == 1 ? 'EPISODE' : 'EPISODES'}',
          style: _label)),
        for (final (i, v) in videos.indexed) ...[
          if (i > 0) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: divider),
          _row(v),
        ],
      ])),
      if (settings.hideSpoilers || device.desktop) Padding(padding: EdgeInsets.fromLTRB(left, 8, right, 12), child: Row(children: [
        if (settings.hideSpoilers) Text('Spoilers hidden', style: _meta),
        const Spacer(),
        if (device.desktop) Text('Esc to close', style: _meta),
      ])),
    ]);
  }
}
