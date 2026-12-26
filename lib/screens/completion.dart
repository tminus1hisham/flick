import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../addons.dart';
import '../kit/focus.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../playback.dart';
import '../state.dart';
import '../suggestions.dart';
import '../theme.dart';
import '../widgets.dart';
import 'replay.dart';
import 'watch_now.dart' show videoToWatch;

class ReplayCurrent { const ReplayCurrent(); }

Future<Object?> showCompletion(BuildContext context, WidgetBuilder builder) => Navigator.of(context).push<Object>(
  PageRouteBuilder(pageBuilder: (context, _, _) => Shortcuts(shortcuts: const {
      SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): BackIntent(),
    }, child: Actions(actions: {BackIntent: CallbackAction<BackIntent>(onInvoke: (_) => Navigator.maybePop(context))}, child: builder(context))),
    transitionDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.artworkFadeDuration,
    reverseTransitionDuration: Duration.zero,
    transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child)));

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
  final _posters = ScrollController();
  final _content = ScrollController();

  @override
  void dispose() { _posters.dispose(); _content.dispose(); super.dispose(); }

  Future<void> _select(MetaPreview preview) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final meta = await addons.scopedMeta(preview.type, preview.id, preview.scope);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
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

  Widget _art(MetaPreview title, double width) => ExcludeSemantics(child: ClipRRect(
    borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
    child: SizedBox(width: width, height: width * 1.5, child: ColoredBox(color: FlickTokens.surface2,
      child: title.poster == null ? const Icon(Icons.movie_outlined, color: FlickTokens.textSecondary) : NetImage(title.poster!)))));

  Widget _suggestion(MetaPreview title, {bool featured = false}) {
    final watched = titleWatched(title, history);
    final format = title.type == 'series' ? 'Series' : 'Movie';
    final text = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title.name, maxLines: featured ? 4 : 2, overflow: TextOverflow.ellipsis,
        style: featured ? FlickText.railHeading : context.tv ? FlickTv.card : FlickText.cardTitle),
      const SizedBox(height: FlickTokens.grid),
      Text([format, ?title.releaseInfo, if (watched) 'Watched'].join(' · '), style: context.tv ? FlickTv.meta : FlickText.metadata),
      if (featured) ...[
        const SizedBox(height: FlickTokens.railGap),
        DecoratedBox(decoration: BoxDecoration(color: FlickTokens.playBg, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.play_arrow_rounded, color: FlickTokens.playFg), const SizedBox(width: 8),
              Text('Play', style: FlickText.button.copyWith(color: FlickTokens.playFg)),
            ]))),
      ],
    ]);
    return Builder(builder: (itemContext) => Focus(skipTraversal: true,
      onFocusChange: (focused) { if (focused) Scrollable.ensureVisible(itemContext, duration: Duration.zero); },
      child: FocusFrame.button(outline: true, key: ValueKey(previewKey(title)), compact: false,  // stock:allow card
        semanticLabel: 'Play ${title.name}, $format${title.releaseInfo == null ? '' : ', ${title.releaseInfo}'}${watched ? ', Watched' : ''}',
        onActivate: _busy ? null : () => _select(title),
        child: ExcludeSemantics(child: Padding(padding: const EdgeInsets.all(8), child: featured
          ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              _art(title, context.tv ? 112 : 84), const SizedBox(width: FlickTokens.railGap), Expanded(child: text)])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _art(title, context.tv && !device.desktop ? 144 : 112), const SizedBox(height: 8), text]))),
      )));
  }

  @override
  Widget build(BuildContext context) => InitialFocus(child: FutureBuilder<TitleSuggestions>(future: widget.suggestions,
    builder: (context, snapshot) {
      final suggestions = snapshot.data ?? noSuggestions;
      final featured = suggestions.story ?? suggestions.others.firstOrNull;
      final others = suggestions.story == null ? suggestions.others.skip(1).take(12).toList() : suggestions.others.take(12).toList();
      final series = widget.playback.type == 'series';
      final futureEpisodes = widget.meta?.videos.any((v) => v.released?.isAfter(DateTime.now()) == true) == true;
      final heading = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(series && widget.downloadedOnly ? 'Episode finished' : series && futureEpisodes ? 'You’re caught up' : 'Finished watching',
          style: (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary))),
        const SizedBox(height: FlickTokens.railGap),
        Semantics(header: true, child: Text(widget.playback.title, style: context.tv ? FlickTv.hero : FlickText.heroTitle)),
      ]);
      final pick = featured == null ? null : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(suggestions.story == null ? 'Your next watch' : 'Next in this story', style: context.tv ? FlickTv.meta : FlickText.metadata),
        const SizedBox(height: 8), _suggestion(featured, featured: true),
      ]);
      return Scaffold(backgroundColor: FlickTokens.background, body: Stack(fit: StackFit.expand, children: [
        if (widget.meta?.background case final background?) ExcludeSemantics(child: NetImage(background)),
        DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [FlickTokens.background.withValues(alpha: .65), FlickTokens.background.withValues(alpha: .92), FlickTokens.background],
          stops: const [0, .65, 1]))),
        SafeArea(child: Padding(padding: EdgeInsets.symmetric(horizontal: context.tv ? FlickTv.insetH : FlickTokens.pageGutter,
          vertical: context.tv ? FlickTv.insetV : FlickTokens.pageGutter), child: Column(children: [
          Expanded(child: Scrollbar(controller: _content, thumbVisibility: true,
            notificationPredicate: (notification) => notification.depth == 0,
            child: SingleChildScrollView(controller: _content, child: LayoutBuilder(builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: FlickTokens.railGap),
              if (constraints.maxWidth >= 720 && pick != null) Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(child: heading), const SizedBox(width: FlickTokens.sectionGap), Expanded(child: pick),
              ]) else ...[heading, const SizedBox(height: FlickTokens.sectionGap), ?pick],
              const SizedBox(height: FlickTokens.sectionGap),
              if (!snapshot.hasData && !snapshot.hasError) ...[
                Text('Finding your next watch…', style: FlickText.metadata), const SizedBox(height: FlickTokens.railGap),
                Row(children: [for (var n = 0; n < 2; n++) const Padding(padding: EdgeInsets.only(right: 12), child: SizedBox(width: 112, child: Skeleton(height: 168)))]),
              ],
              if (others.isNotEmpty) ...[
                Semantics(header: true, child: Text('Because you watched ${widget.playback.title}', style: FlickText.railHeading)),
                const SizedBox(height: FlickTokens.railGap),
                Scrollbar(controller: _posters, thumbVisibility: true, notificationPredicate: (notification) => notification.depth == 0,
                  child: SingleChildScrollView(controller: _posters, scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(FlickTv.gridPad), child: Row(crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final title in others) Padding(padding: const EdgeInsets.only(right: FlickTokens.railGap),
                        child: SizedBox(width: context.tv && !device.desktop ? 160 : 128, child: _suggestion(title)))]))),
              ],
              if (snapshot.connectionState == ConnectionState.done && featured == null)
                const FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.empty, sentence: 'No recommendations right now. You can watch again or head back.'),
              const SizedBox(height: FlickTokens.railGap),
            ]))))),
          if (_error != null) FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.source, sentence: _error!),
          if (_busy) Semantics(liveRegion: true, child: Text('Opening title…', style: FlickText.body)),
          const SizedBox(height: FlickTokens.railGap),
          Wrap(spacing: FlickTokens.railGap, children: [
            replayAction(context, series ? 'Restart' : 'Rewatch', _busy || series && widget.meta == null ? null : _restart),
            replayAction(context, 'Back', () => Navigator.pop(context), autofocus: true, kind: FlickButtonKind.quiet),
          ]),
        ]))),
      ]));
    }));
}
