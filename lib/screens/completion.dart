import 'package:flutter/material.dart';

import '../addons.dart';
import '../kit/focus.dart';
import '../kit/task_panel.dart';
import '../playback.dart';
import '../state.dart';
import '../suggestions.dart';
import '../theme.dart';
import '../widgets.dart';
import 'replay.dart';
import 'watch_now.dart' show videoToWatch;

class ReplayCurrent { const ReplayCurrent(); }

class CompletionPanel extends StatefulWidget {
  const CompletionPanel({required this.playback, required this.meta, required this.suggestions, this.downloadedOnly = false, super.key});
  final Playback playback;
  final Meta? meta;
  final Future<TitleSuggestions> suggestions;
  final bool downloadedOnly;
  @override
  State<CompletionPanel> createState() => _CompletionPanelState();
}

class _CompletionPanelState extends State<CompletionPanel> {
  bool _busy = false;
  String? _error;

  Future<void> _select(MetaPreview preview) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final meta = await addons.scopedMeta(preview.type, preview.id, preview.scope);
      final video = meta.type == 'movie' ? null : videoToWatch(meta, history.entries, watched: history.watchedLatestFirst);
      if (meta.type != 'movie' && video == null) throw StateError('No available episode');
      if (mounted) Navigator.pop(context, TitleNext(video == null ? titlePlayback(meta) : episodePlayback(meta, video)));
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = 'Could not open this title. Try again.'; });
    }
  }

  Future<void> _restart() async {
    if (_busy) return;
    final meta = widget.meta;
    if (widget.playback.type == 'movie') { Navigator.pop(context, const ReplayCurrent()); return; }
    if (meta == null) return;
    setState(() => _busy = true);
    final video = await chooseRestartVideo(context, meta, downloadedOnly: widget.downloadedOnly);
    if (!mounted) return;
    if (video == null) { setState(() => _busy = false); return; }
    Navigator.pop(context, TitleNext(episodePlayback(meta, video), restart: true, partialMeta: widget.downloadedOnly));
  }

  Widget _suggestion(MetaPreview title, {bool story = false}) {
    final watched = titleWatched(title, history);
    final label = 'Play ${title.name}${watched ? ', Watched' : ''}';
    return Padding(padding: const EdgeInsets.all(FlickTokens.grid * 2), child: FocusFrame.button(
      semanticLabel: label, onActivate: _busy ? null : () => _select(title),
      child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
        if (story) ExcludeSemantics(child: ClipRRect(borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
          child: SizedBox(width: 48, height: 72, child: title.poster == null ? const Icon(Icons.movie_outlined) : NetImage(title.poster!)))),
        if (!story) const ExcludeSemantics(child: Icon(Icons.play_arrow_rounded, color: FlickTokens.accent)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.name, style: context.tv ? FlickTv.body : story ? FlickText.cardTitle : FlickText.body),
          Text([?title.releaseInfo, if (watched) 'Watched'].join(' · '), style: FlickText.metadata),
          if (story) Text('Play', style: FlickText.button.copyWith(color: FlickTokens.accent)),
        ])),
      ])),
    ));
  }

  @override
  Widget build(BuildContext context) => InitialFocus(child: FutureBuilder<TitleSuggestions>(future: widget.suggestions,
    builder: (context, snapshot) {
      final suggestions = snapshot.data ?? noSuggestions;
      final series = widget.playback.type == 'series';
      final futureEpisodes = widget.meta?.videos.any((v) => v.released?.isAfter(DateTime.now()) == true) == true;
      return FlickTaskPanel(title: series && widget.downloadedOnly ? 'Episode finished' : series && futureEpisodes ? 'You’re caught up' : 'Finished watching', details: [
        Text(widget.playback.title, style: context.tv ? FlickTv.body : FlickText.body),
        const SizedBox(height: 16),
        if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: FlickText.body.copyWith(color: context.flick.danger))),
        if (_busy) Semantics(liveRegion: true, child: Text('Opening title…', style: FlickText.body)),
        if (suggestions.story case final title?) ...[
          Text('Next in this story', style: FlickText.railHeading),
          const SizedBox(height: 8), _suggestion(title, story: true),
        ],
        if (suggestions.others.isNotEmpty) ...[
          Text('You might also like', style: FlickText.railHeading),
          const SizedBox(height: 8),
          for (final title in suggestions.others) _suggestion(title),
        ],
        if (!snapshot.hasData && !snapshot.hasError) const Skeleton(height: 72),
      ], actions: [
        replayAction(context, series ? 'Restart' : 'Rewatch', _busy || series && widget.meta == null ? null : _restart),
        replayAction(context, 'Back', () => Navigator.pop(context), autofocus: true),
      ]);
    }));
}
