import 'package:flutter/material.dart';

import '../history.dart';
import '../kit/focus.dart';
import '../kit/queue_controls.dart';
import '../kit/progress.dart';
import '../kit/refresh.dart';
import '../theme.dart';
import '../widgets.dart';

/// Local unfinished-video checkpoints; removing one also removes its automatic resume position.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen(this.history, {super.key});
  final ViewingHistory history;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _back = FocusNode(debugLabel: 'History Back');
  bool _confirm = false, _busy = false;
  Future<void> Function()? _retry;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _confirm = false; _retry = null; });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _retry = action);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (context.tv) tvReveal(_back);
      }
    }
  }

  Widget _action(String label, VoidCallback onTap, {FocusNode? node, bool autofocus = false}) {
    if (!context.tv) return TextButton(onPressed: _busy ? null : onTap, child: Text(label));
    return FocusFrame.button(
      focusNode: node, autofocus: autofocus, semanticLabel: label,
      onActivate: _busy ? null : onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(label, style: FlickTv.body)),
      ),
    );
  }

  String _time(Duration value) {
    final minutes = value.inMinutes;
    return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _entry(WatchProgress progress) => RevealArea(key: ValueKey(progress.key), child: Padding(
    padding: const EdgeInsets.symmetric(vertical: FlickTokens.railGap),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExcludeSemantics(child: ClipRRect(
        borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
        child: SizedBox(width: context.tv ? 72 : 56, height: context.tv ? 108 : 84,
          child: progress.poster != null ? NetImage(progress.poster!) : const ColoredBox(
            color: FlickTokens.surface1, child: Center(child: Icon(Icons.movie_outlined, color: FlickTokens.textSecondary)))),
      )),
      const SizedBox(width: FlickTokens.railGap),
      Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(progress.title, style: context.tv ? FlickTv.body.copyWith(fontWeight: FontWeight.w700) : FlickText.cardTitle),
          if (progress.subtitle != null) ...[
            const SizedBox(height: 4),
            Text(progress.subtitle!, style: context.tv ? FlickTv.meta : FlickText.body),
          ],
          const SizedBox(height: 8),
          Text(progress.isNext ? 'Next episode'
              : '${_time(progress.position)}${progress.duration > Duration.zero ? ' / ${_time(progress.duration)}' : ''}',
            style: context.tv ? FlickTv.meta : FlickText.metadata),
          if (!progress.isNext && progress.duration > Duration.zero) ...[
            const SizedBox(height: 8),
            FlickProgress(
              value: (progress.position.inMilliseconds / progress.duration.inMilliseconds).clamp(0.0, 1.0),
              color: FlickTokens.progress,
            ),
          ],
        ]),
      )),
      const SizedBox(width: 8),
      QueueIconButton(tooltip: 'Remove ${progress.title} from history',
        onPressed: _busy ? null : () => _change(() => widget.history.remove(progress.type, progress.videoId, scope: progress.scope)),
        icon: const Icon(Icons.close, size: 20)),
    ]),
  ));

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 960), child: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(context.tv ? FlickTv.insetH : FlickTokens.pageGutter,
            context.tv ? FlickTv.insetV : 0, context.tv ? FlickTv.insetH : FlickTokens.pageGutter, 0),
          child: Row(children: [
            _action('Back', () => Navigator.pop(context), node: _back, autofocus: context.tv),
            const SizedBox(width: FlickTokens.railGap),
            Expanded(child: Text('Viewing history', style: context.tv ? FlickTv.railHeading : FlickText.pageTitle)),
          ]),
        ),
        Expanded(child: FlickRefresh(onRefresh: () async { setState(() {}); },
          child: ListenableBuilder(listenable: widget.history, builder: (context, _) {
        final entries = widget.history.entries;
        return ListView(
          padding: EdgeInsets.fromLTRB(context.tv ? FlickTv.insetH : FlickTokens.pageGutter,
            FlickTokens.railGap, context.tv ? FlickTv.insetH : FlickTokens.pageGutter, FlickTokens.sectionGap),
          children: [
            Text('Saved on this device. Removing a video clears its resume position.',
              style: context.tv ? FlickTv.meta : FlickText.body),
            if (_retry != null) ...[
              const SizedBox(height: FlickTokens.railGap),
              Semantics(liveRegion: true, child: Text('Could not save the history change. Retry to keep it after restart.',
                style: context.tv ? FlickTv.body : FlickText.body)),
              Align(alignment: Alignment.centerLeft, child: _action('Retry', () => _change(_retry!))),
            ],
            // Marks outlive the entries, and clearing has to stay reachable for them.
            if (entries.isNotEmpty || widget.history.hasWatched) ...[
              const SizedBox(height: FlickTokens.railGap),
              if (_confirm) ...[
                Text('Clear all viewing history? Saved resume positions, next episodes and watched marks will be removed.',
                  style: context.tv ? FlickTv.body : FlickText.body),
                Wrap(spacing: FlickTokens.railGap, children: [
                  _action('Cancel', () => setState(() => _confirm = false)),
                  _action('Clear history', () => _change(widget.history.clear)),
                ]),
              ] else Align(alignment: Alignment.centerLeft,
                child: _action('Clear all', () => setState(() => _confirm = true))),
              for (final entry in entries) ...[
                _entry(entry),
                const Divider(height: 1, color: FlickTokens.surface2),
              ],
            ],
            if (entries.isEmpty) ...[
              const SizedBox(height: FlickTokens.sectionGap),
              Padding(padding: const EdgeInsets.symmetric(vertical: FlickTokens.sectionGap),
                child: Column(children: [
                  const ExcludeSemantics(child: Icon(Icons.history, size: 40, color: FlickTokens.textSecondary)),
                  const SizedBox(height: FlickTokens.railGap),
                  Text('No unfinished videos', style: context.tv ? FlickTv.railHeading : FlickText.railHeading,
                    textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text('Videos you pause and next episodes will appear here.',
                    style: context.tv ? FlickTv.meta : FlickText.metadata, textAlign: TextAlign.center),
                ])),
            ],
          ],
        );
      }))),
      ]),
    )))),
  );
}
