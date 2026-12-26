import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../kit/choice.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/queue_controls.dart';
import '../kit/live_loading.dart';
import '../live.dart';
import '../state.dart';
import '../theme.dart';

class LiveQueuePanel extends StatefulWidget {
  const LiveQueuePanel({required this.client, required this.event, required this.channel,
    required this.onSwitch, this.embedded = false, super.key});
  final bool embedded;
  final LiveClient client;
  final LiveEvent event;
  final LiveChannel channel;
  final Future<bool> Function(LiveEvent event, LiveChannel channel) onSwitch;
  @override
  State<LiveQueuePanel> createState() => _LiveQueuePanelState();
}

class _LiveQueuePanelState extends State<LiveQueuePanel> {
  final _close = FocusNode(debugLabel: 'Live queue Close');
  void _restoreFocus() { if (context.tv) _close.requestFocus(); }
  // TV focus targets, owned here so focus can follow the user's action instead of jumping to Close.
  final _up = FocusNode(debugLabel: 'Live queue Move up');
  final _down = FocusNode(debugLabel: 'Live queue Move down');
  final _remove = FocusNode(debugLabel: 'Live queue Remove');
  final _firstServer = FocusNode(debugLabel: 'Live queue first server');
  final _firstSport = FocusNode(debugLabel: 'Live queue first sport');
  final _rowNodes = <FocusNode>[];
  /// Focus (and reveal) the first of [nodes] that is mounted, once the next frame has built it.
  void _focusAfterBuild(List<FocusNode> nodes) {
    if (!context.tv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final node in nodes) {
        if (node.context != null && node.canRequestFocus) { tvReveal(node); return; }
      }
    });
  }
  late LiveEvent _current = widget.event;
  late LiveChannel _channel = widget.channel;
  late int _sport = widget.event.sport;
  final _search = TextEditingController();
  List<LiveEvent> _events = [];
  List<LiveChannel> _channels = [];
  LiveEvent? _choosing;
  LiveEvent? _switchTarget;
  bool _server = false, _loading = false, _switching = false;
  String? _error, _notice;
  int _generation = 0;

  @override
  void initState() { super.initState(); _loadEvents(); }

  @override
  void didUpdateWidget(LiveQueuePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event != widget.event || oldWidget.channel != widget.channel) {
      _current = widget.event;
      _channel = widget.channel;
      if (_server) _loadChannels(_current);
    }
  }

  Future<void> _loadEvents() async {
    final token = ++_generation;
    setState(() { _loading = true; _error = null; _events = []; _choosing = null; });
    try {
      final events = await widget.client.events(_sport);
      if (mounted && token == _generation) setState(() => _events = events);
    } catch (e) {
      if (mounted && token == _generation) setState(() => _error = liveError(e));
    } finally {
      if (mounted && token == _generation) setState(() => _loading = false);
    }
  }

  Future<void> _loadChannels(LiveEvent event) async {
    final token = ++_generation;
    setState(() { _choosing = event; _loading = true; _error = null; _channels = []; });
    try {
      final channels = await widget.client.channels(event);
      if (mounted && token == _generation) {
        setState(() => _channels = channels);
        if (!_server) _focusAfterBuild([_firstServer, _down, _up, _remove]);
      }
    } catch (e) {
      if (mounted && token == _generation) setState(() => _error = liveError(e));
    } finally {
      if (mounted && token == _generation) setState(() => _loading = false);
    }
  }

  Future<void> _switch(LiveEvent event, LiveChannel channel) async {
    if (_switching) return;
    setState(() { _switching = true; _switchTarget = event; _error = null; });
    try {
      final ok = await widget.onSwitch(event, channel);
      if (!mounted) return;
      if (ok) {
        liveQueue.remove(event);
        setState(() { _current = event; _channel = channel; _notice = 'Playing ${event.name} · ${channel.name}'; });
      } else {
        setState(() => _error = 'Could not switch this source. Retry or choose another server.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = liveError(e));
    } finally {
      if (mounted) setState(() { _switching = false; _switchTarget = null; });
    }
  }

  @override
  void dispose() { _generation++; widget.client.cancelPrepared().catchError((_) {}); _search.dispose(); _close.dispose();
    for (final node in [_up, _down, _remove, _firstServer, _firstSport, ..._rowNodes]) { node.dispose(); }
    super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final events = _events.where((e) => e.name.toLowerCase().contains(query) || e.league.toLowerCase().contains(query));
    return PopScope(child: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: ListenableBuilder(listenable: liveQueue, builder: (context, _) => Column(children: [
        if (!widget.embedded) Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Row(children: [
          Expanded(child: Text('Live', style: context.tv ? FlickTv.railHeading : FlickText.cardTitle)),
          QueueIconButton(focusNode: _close, autofocus: context.tv, tooltip: 'Close live queue', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
        ])),
        _tabs(),
        if (_switching || _loading) Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LiveLoading(sport: _switchTarget?.sport ?? _choosing?.sport ?? _sport,
            label: _switching ? 'Switching live source…' : _choosing == null ? 'Loading events…' : 'Loading servers…', compact: true)),
        Expanded(key: const ValueKey('live-queue-list'), child: ListView(key: ValueKey(_server), primary: true, padding: const EdgeInsets.all(12), children: [
          if (_notice != null) Semantics(liveRegion: true, child: Padding(padding: const EdgeInsets.only(bottom: 12),
            child: Text(_notice!, style: FlickText.metadata.copyWith(color: FlickTokens.success)))),
          if (!_server) ...[
            _heading('Queued games', count: liveQueue.items.length),
            if (liveQueue.items.isEmpty) _empty('No games queued yet.', LedgerGlyph.empty),
            if (liveQueue.items.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Align(alignment: Alignment.centerLeft,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: QueueTextButton(
                onPressed: _switching ? null : () => _loadChannels(liveQueue.items.first),
                kind: FlickButtonKind.primary, icon: Icons.skip_next_rounded, label: 'Next game')))),
            for (final (i, event) in liveQueue.items.indexed) RevealArea(child: KeyedSubtree(
              key: ValueKey((event.sport, event.id)),
              child: _ledger(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _row(_switching ? null : () => _loadChannels(event), node: _rowNode(i), gutter: _ordinal(i + 1),
                  child: _titles(event.name, event.league), trailing: 'Servers'),
                // Touch has no stop cost; on TV these live in the game's server view.
                if (!context.tv) Padding(padding: const EdgeInsets.only(left: 8, right: 8, bottom: 4), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  QueueIconButton(tooltip: 'Move up ${event.name}', onPressed: i == 0 || _switching ? null : () { liveQueue.move(event, -1); _restoreFocus(); }, icon: const Icon(Icons.arrow_upward, size: 20)),
                  QueueIconButton(tooltip: 'Move down ${event.name}', onPressed: i == liveQueue.items.length - 1 || _switching ? null : () { liveQueue.move(event, 1); _restoreFocus(); }, icon: const Icon(Icons.arrow_downward, size: 20)),
                  QueueIconButton(tooltip: 'Remove ${event.name}', onPressed: _switching ? null : () { liveQueue.remove(event); _restoreFocus(); }, icon: const Icon(Icons.close, size: 20)),
                ])),
              ])))),
          ],
          if (_choosing != null) ...[
            _heading(_choosing!.name),
            if (context.tv && !_server && liveQueue.contains(_choosing!)) _queueActions(_choosing!),
            if (!_loading && _channels.isEmpty && _error == null) _empty('No channels are available for this game yet.', LedgerGlyph.noStreams),
            for (final (i, channel) in _channels.indexed) RevealArea(child: Builder(builder: (context) {
              final first = i == _channels.indexWhere((c) => c.available);
              final current = _current.id == _choosing!.id && _current.sport == _choosing!.sport &&
                _channel.id == channel.id && _channel.site == channel.site;
              return Semantics(selected: current, child: _ledger(_row(
                !channel.available || _switching ? null : () => _switch(_choosing!, channel),
                node: first ? _firstServer : null,
                gutter: current ? const SlashMarker() : _ordinal(i + 1),
                child: Text('${channel.name}${channel.available ? '' : ' · Unavailable'}',
                  style: FlickText.cardTitle.copyWith(color: current ? FlickTokens.accent : null)),
                trailing: current ? 'Now playing' : channel.available ? 'Play' : null, accent: current)));
            })),
          ],
          if (_error != null) ...[
            FlickNotice(sentence: _error!, glyph: LedgerGlyph.source, layout: NoticeLayout.inline, actions: [
              FlickButton('Retry', notice: true,
                onPressed: _switching ? null : () => _choosing == null ? _loadEvents() : _loadChannels(_choosing!)),
            ]),
          ],
          if (!_server) ...[
            const SizedBox(height: 20),
            _heading('Find another game'),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              for (final sport in liveSports.entries) Padding(padding: const EdgeInsets.only(right: 8),
                child: FlickChoice(focusNode: sport.key == liveSports.keys.first ? _firstSport : null,
                  selected: sport.key == _sport, label: Text(sport.value),
                  onSelected: _switching ? null : (_) { _sport = sport.key; _loadEvents(); })),
            ])),
            const SizedBox(height: 12),
            TextField(controller: _search, onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Search games', hintText: 'Team, game or league')),
            const SizedBox(height: 12),
            if (!_loading && events.isEmpty) FlickNotice(sentence: 'No games match your search.', resultCount: 0, layout: NoticeLayout.inline),
            for (final event in events) RevealArea(child: _ledger(Padding(padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _titles(event.name, event.league),
                Align(alignment: Alignment.centerRight, child: QueueTextButton(
                  onPressed: _switching ? null : () {
                    final added = liveQueue.add(event);
                    setState(() => _notice = added ? 'Added ${event.name} to queue.' : '${event.name} is already queued.');
                  },
                  kind: liveQueue.contains(event) ? FlickButtonKind.quiet : FlickButtonKind.secondary,
                  icon: liveQueue.contains(event) ? Icons.check : Icons.playlist_add,
                  label: liveQueue.contains(event) ? 'Already queued' : 'Add to queue')),
              ])))),
          ],
        ])),
      ])),
    ));
  }

  /// A ledger row's bottom rule: square, 1 dp, no card.
  Widget _ledger(Widget child) => DecoratedBox(
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))), child: child);

  FocusNode _rowNode(int i) {
    while (_rowNodes.length <= i) { _rowNodes.add(FocusNode(debugLabel: 'Live queue row ${_rowNodes.length}')); }
    return _rowNodes[i];
  }

  Widget _ordinal(int n) => Text(n.toString().padLeft(2, '0'), style: monoStyle.copyWith(color: FlickTokens.textSecondary));

  /// A full-width row: [gutter], [child], and a trailing action word that names what Select does.
  Widget _row(VoidCallback? onTap, {FocusNode? node, required Widget gutter, required Widget child, String? trailing, bool accent = false}) => ExcludeFocus(
    excluding: onTap == null,
    child: FocusFrame(
      radius: 0, onActivate: onTap, focusNode: node,
      child: Pressable(enabled: onTap != null, child: GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: onTap,
        child: Opacity(opacity: onTap == null ? 0.38 : 1, child: Container(
          constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(children: [
            SizedBox(width: 32, child: Align(alignment: Alignment.centerLeft, child: gutter)),
            Expanded(child: child),
            if (trailing != null) Padding(padding: const EdgeInsets.only(left: 12), child: ExcludeSemantics(child: Text(trailing,
              style: (context.tv ? FlickTv.body : FlickText.button).copyWith(fontWeight: FontWeight.w700,
                color: accent ? FlickTokens.accent : FlickTokens.textPrimary)))),
          ]),
        )),
      )),
    ),
  );

  /// TV only: the queue actions for a queued game, moved here from the list so each game is one remote stop.
  Widget _queueActions(LiveEvent event) {
    final i = liveQueue.items.indexOf(event);
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: Wrap(spacing: 8, runSpacing: 8, children: [
      FlickButton('Move up', focusNode: _up, kind: FlickButtonKind.quiet,
        onPressed: i <= 0 || _switching ? null : () { liveQueue.move(event, -1); _focusAfterBuild(i - 1 == 0 ? [_down, _up] : [_up, _down]); }),
      FlickButton('Move down', focusNode: _down, kind: FlickButtonKind.quiet,
        onPressed: i == liveQueue.items.length - 1 || _switching ? null : () {
          liveQueue.move(event, 1);
          _focusAfterBuild(i + 1 == liveQueue.items.length - 1 ? [_up, _down] : [_down, _up]);
        }),
      FlickButton('Remove from queue', focusNode: _remove, kind: FlickButtonKind.dangerQuiet, onPressed: _switching ? null : () {
        liveQueue.remove(event);
        setState(() { _choosing = null; _channels = []; _error = null; });
        final left = liveQueue.items.length;
        _focusAfterBuild(left == 0 ? [_firstSport] : [_rowNode(i < left ? i : left - 1)]);
      }),
    ]));
  }

  Widget _titles(String title, String subtitle) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: FlickText.cardTitle),
    if (subtitle.isNotEmpty) Text(subtitle, style: FlickText.metadata.copyWith(color: FlickTokens.textSecondary)),
  ]);

  Widget _heading(String text, {int? count}) => Padding(padding: const EdgeInsets.only(bottom: 10),
    child: Row(children: [
      Flexible(child: Text(text, style: FlickText.railHeading)),
      if (count != null && count > 0) Padding(padding: const EdgeInsets.only(left: 8),
        child: Text('$count', style: FlickText.metadata.copyWith(color: FlickTokens.textSecondary))),
    ]));

  Widget _empty(String text, LedgerGlyph glyph) =>
    FlickNotice(sentence: text, glyph: glyph, layout: NoticeLayout.inline);

  /// Queue / Server switch: two choices, the selected one marked with the slash.
  Widget _tabs() => Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 8, runSpacing: 4, children: [
      FlickChoice(selected: !_server, label: const Text('Queue'),
        onSelected: _switching ? null : (_) { setState(() => _server = false); _loadEvents(); }),
      FlickChoice(selected: _server, label: const Text('Server'),
        onSelected: _switching ? null : (_) { FocusScope.of(context).unfocus(); setState(() => _server = true); _loadChannels(_current); }),
    ])));
}
