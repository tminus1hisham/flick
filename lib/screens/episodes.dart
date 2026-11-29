import 'package:flutter/material.dart';

import '../addons.dart';
import '../kit/focus.dart';
import '../state.dart' show device;
import '../theme.dart';
import '../upnext.dart' show episodeLabel;
import 'player_tools.dart' show ToolChoices;

class EpisodesPanel extends StatefulWidget {
  const EpisodesPanel({required this.meta, required this.current, required this.resolve, super.key});
  final Meta meta;
  final String current;
  final Future<Object?> Function(Video) resolve;

  @override
  State<EpisodesPanel> createState() => _EpisodesPanelState();
}

class _EpisodesPanelState extends State<EpisodesPanel> {
  late int _season = widget.meta.videos.where((v) => v.id == widget.current).firstOrNull?.season ??
    widget.meta.videos.first.season ?? 0;
  String? _opening, _error;
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _current.currentContext;
      if (context != null) Scrollable.ensureVisible(context, alignment: .5);
    });
  }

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

  @override
  Widget build(BuildContext context) {
    final seasons = widget.meta.videos.map((v) => v.season ?? 0).toSet().toList()..sort();
    final videos = widget.meta.videos.where((v) => (v.season ?? 0) == _season).toList()
      ..sort((a, b) => (a.episode ?? 0).compareTo(b.episode ?? 0));
    final text = context.tv && !device.desktop ? FlickTv.body : FlickText.button;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.all(12), child: Row(children: [
        Expanded(child: Text('Episodes', style: context.tv ? FlickTv.railHeading : FlickText.railHeading)),
        Tooltip(message: 'Close episodes', child: FocusFrame.button(iconOnly: true, semanticLabel: 'Close episodes',
          onActivate: () => Navigator.pop(context),
          child: const SizedBox.square(dimension: 48, child: Icon(Icons.close, size: 20)))),
      ])),
      if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Semantics(liveRegion: true, child: Text(_error!, style: text.copyWith(color: context.flick.danger)))),
      Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (seasons.length > 1) ...[
            ToolChoices<int>(label: 'Season', options: [for (final s in seasons) (s, s == 0 ? 'Specials' : 'Season $s')],
              value: _season, onChanged: _opening != null ? null : (s) => setState(() { _season = s; _error = null; })),
            const SizedBox(height: 12),
          ],
          for (final video in videos) ...[
            Builder(builder: (context) {
              final current = video.id == widget.current;
              final future = video.released?.isAfter(DateTime.now()) == true;
              final label = '${episodeLabel(video.season, video.episode)} · ${video.title}';
              return Semantics(selected: current, child: FocusFrame.button(outline: true, compact: false,
                key: current ? _current : ValueKey(video.id), autofocus: current && context.tv,
                semanticLabel: '$label${current ? ', Playing' : future ? ', Not released' : ''}',
                onActivate: future || _opening != null ? null : () => _select(video),
                child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                  Icon(current ? Icons.play_arrow_rounded : Icons.play_circle_outline, size: 20,
                    color: future ? FlickTokens.textSecondary : current ? FlickTokens.accent : FlickTokens.textPrimary),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_opening == video.id ? 'Opening episode…' : label,
                    style: text.copyWith(color: future ? FlickTokens.textSecondary : FlickTokens.textPrimary))),
                ]))));
            }),
            const SizedBox(height: 4),
          ],
        ]))),
    ]);
  }
}
