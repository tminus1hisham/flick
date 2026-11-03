import 'package:flutter/material.dart';

import '../kit/focus.dart';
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
      if (mounted && token == _generation) setState(() => _channels = channels);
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
  void dispose() { _generation++; widget.client.cancelPrepared().catchError((_) {}); _search.dispose(); _close.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final events = _events.where((e) => e.name.toLowerCase().contains(query) || e.league.toLowerCase().contains(query));
    return PopScope(child: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: ListenableBuilder(listenable: liveQueue, builder: (context, _) => Column(children: [
        if (!widget.embedded) Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Row(children: [
          Expanded(child: Text('Live', style: FlickText.railHeading)),
          QueueIconButton(focusNode: _close, autofocus: context.tv, tooltip: 'Close live queue', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
        ])),
        _tabs(),
        if (_switching || _loading) Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LiveLoading(sport: _switchTarget?.sport ?? _choosing?.sport ?? _sport,
            label: _switching ? 'Switching live source…' : _choosing == null ? 'Loading events…' : 'Loading servers…', compact: true)),
        Expanded(key: const ValueKey('live-queue-list'), child: ListView(key: ValueKey(_server), primary: true, padding: const EdgeInsets.all(16), children: [
          if (_notice != null) Semantics(liveRegion: true, child: Padding(padding: const EdgeInsets.only(bottom: 12),
            child: Text(_notice!, style: FlickText.metadata.copyWith(color: FlickTokens.success)))),
          if (!_server) ...[
            _heading('Queued games', count: liveQueue.items.length),
            if (liveQueue.items.isEmpty) _empty(Icons.playlist_add, 'No games queued yet.'),
            if (liveQueue.items.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: QueueTextButton(
              onPressed: _switching ? null : () => _loadChannels(liveQueue.items.first),
              style: _pill(accent: true),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.skip_next_rounded, size: 20), SizedBox(width: 6), Flexible(child: Text('Next game'))]))),
            for (final (i, event) in liveQueue.items.indexed) RevealArea(child: Padding(
              key: ValueKey((event.sport, event.id)), padding: const EdgeInsets.only(bottom: 8),
              child: DecoratedBox(decoration: _card(), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                QueueTextButton(onPressed: _switching ? null : () => _loadChannels(event), style: _tile(),
                  child: Row(children: [
                    _badge('${i + 1}'), const SizedBox(width: 12),
                    Expanded(child: _titles(event.name, event.league)),
                    const Icon(Icons.chevron_right, color: FlickTokens.textSecondary),
                  ])),
                Padding(padding: const EdgeInsets.only(left: 8, right: 8, bottom: 4), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  QueueIconButton(tooltip: 'Move up ${event.name}', onPressed: i == 0 || _switching ? null : () { liveQueue.move(event, -1); _restoreFocus(); }, icon: const Icon(Icons.arrow_upward, size: 20)),
                  QueueIconButton(tooltip: 'Move down ${event.name}', onPressed: i == liveQueue.items.length - 1 || _switching ? null : () { liveQueue.move(event, 1); _restoreFocus(); }, icon: const Icon(Icons.arrow_downward, size: 20)),
                  QueueIconButton(tooltip: 'Remove ${event.name}', onPressed: _switching ? null : () { liveQueue.remove(event); _restoreFocus(); }, icon: const Icon(Icons.close, size: 20)),
                ])),
              ])))),
          ],
          if (_choosing != null) ...[
            _heading(_choosing!.name),
            if (!_loading && _channels.isEmpty && _error == null) _empty(Icons.live_tv_outlined, 'No channels are available for this game yet.'),
            for (final channel in _channels) RevealArea(child: Builder(builder: (context) {
              final current = _current.id == _choosing!.id && _current.sport == _choosing!.sport &&
                _channel.id == channel.id && _channel.site == channel.site;
              return Padding(padding: const EdgeInsets.only(bottom: 8), child: Semantics(selected: current,
                child: QueueTextButton(
                  onPressed: !channel.available || _switching ? null : () => _switch(_choosing!, channel),
                  style: _tile(current: current, card: true),
                  child: Row(children: [
                    _badge(null, icon: current ? Icons.check : Icons.play_arrow, hot: current), const SizedBox(width: 12),
                    Expanded(child: Text('${channel.name}${channel.available ? '' : ' · Unavailable'}', style: FlickText.cardTitle)),
                    if (current) Text('Now playing', style: FlickText.metadata.copyWith(color: FlickTokens.accent)),
                  ]))));
            })),
          ],
          if (_error != null) ...[
            Semantics(liveRegion: true, child: Text(_error!, style: FlickText.body.copyWith(color: FlickTokens.warning))),
            Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: QueueTextButton(
              onPressed: _switching ? null : () => _choosing == null ? _loadEvents() : _loadChannels(_choosing!),
              style: _pill(accent: true), child: const Text('Retry')))),
          ],
          if (!_server) ...[
            const SizedBox(height: 20),
            _heading('Find another game'),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              for (final sport in liveSports.entries) Padding(padding: const EdgeInsets.only(right: 8),
                child: Semantics(selected: sport.key == _sport, child: QueueTextButton(
                  onPressed: _switching ? null : () { _sport = sport.key; _loadEvents(); },
                  style: _pill(accent: sport.key == _sport, compact: true), child: Text(sport.value)))),
            ])),
            const SizedBox(height: 12),
            QueueFocus(child: TextField(controller: _search, onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Search games', hintText: 'Team, game or league',
                prefixIcon: Icon(Icons.search)))),
            const SizedBox(height: 12),
            if (!_loading && events.isEmpty) _empty(Icons.search_off, 'No games match your search.'),
            for (final event in events) RevealArea(child: Padding(padding: const EdgeInsets.only(bottom: 8),
              child: DecoratedBox(decoration: _card(), child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _titles(event.name, event.league),
                  Align(alignment: Alignment.centerRight, child: QueueTextButton(
                    onPressed: _switching ? null : () {
                      final added = liveQueue.add(event);
                      setState(() => _notice = added ? 'Added ${event.name} to queue.' : '${event.name} is already queued.');
                    },
                    style: _pill(done: liveQueue.contains(event), compact: true),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(liveQueue.contains(event) ? Icons.check : Icons.playlist_add, size: 16),
                      const SizedBox(width: 4),
                      Flexible(child: Text(liveQueue.contains(event) ? 'Already queued' : 'Add to queue')),
                    ]))),
                ]))))),
          ],
        ])),
      ])),
    ));
  }

  BoxDecoration _card({bool current = false}) => BoxDecoration(color: FlickTokens.surface2,
    borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
    border: Border.all(color: current ? FlickTokens.accent : FlickTokens.outline.withValues(alpha: 0.5), width: current ? 1.5 : 1));

  /// A full-width row button; with [card] it draws its own card (server rows), otherwise it sits inside one.
  ButtonStyle _tile({bool current = false, bool card = false}) => TextButton.styleFrom(
    foregroundColor: FlickTokens.textPrimary, disabledForegroundColor: FlickTokens.textSecondary,
    backgroundColor: card ? FlickTokens.surface2 : null, alignment: Alignment.centerLeft,
    minimumSize: const Size.fromHeight(FlickTokens.minTouchTarget + 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
      side: card ? BorderSide(color: current ? FlickTokens.accent : FlickTokens.outline.withValues(alpha: 0.5), width: current ? 1.5 : 1) : BorderSide.none));

  ButtonStyle _pill({bool accent = false, bool done = false, bool compact = false}) => TextButton.styleFrom(
    foregroundColor: accent ? FlickTokens.onAccent : done ? FlickTokens.success : FlickTokens.textPrimary,
    backgroundColor: accent ? FlickTokens.accent : done ? null : FlickTokens.surface2,
    minimumSize: Size(FlickTokens.minTouchTarget, compact ? 32 : FlickTokens.minTouchTarget),
    tapTargetSize: MaterialTapTargetSize.padded,
    padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16), textStyle: compact ? FlickText.metadata : FlickText.button,
    shape: StadiumBorder(side: accent ? BorderSide.none : BorderSide(color: done ? FlickTokens.success.withValues(alpha: 0.5) : FlickTokens.outline.withValues(alpha: 0.5))));

  Widget _badge(String? text, {IconData? icon, bool hot = false}) => Container(width: 32, height: 32, alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: hot ? FlickTokens.accent : FlickTokens.surface1),
    child: icon != null ? Icon(icon, size: 18, color: hot ? FlickTokens.onAccent : FlickTokens.textSecondary)
      : Text(text!, style: FlickText.button.copyWith(color: FlickTokens.textSecondary)));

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

  Widget _empty(IconData icon, String text) => Container(margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(16), decoration: _card(),
    child: Row(children: [
      Icon(icon, color: FlickTokens.textSecondary), const SizedBox(width: 12),
      Expanded(child: Text(text, style: FlickText.body.copyWith(color: FlickTokens.textSecondary))),
    ]));

  /// Queue / Server switch: one rounded track, the selected segment filled with the accent.
  Widget _tabs() => Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Container(padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: FlickTokens.surface2, borderRadius: BorderRadius.circular(FlickTokens.controlRadius + 4)),
      child: Row(children: [
        Expanded(child: _segment('Queue', Icons.queue_music, !_server, () { setState(() => _server = false); _loadEvents(); })),
        Expanded(child: _segment('Server', Icons.dns_outlined, _server, () { FocusScope.of(context).unfocus(); setState(() => _server = true); _loadChannels(_current); })),
      ])));

  Widget _segment(String label, IconData icon, bool selected, VoidCallback onPressed) => Semantics(selected: selected,
    child: QueueTextButton(onPressed: _switching ? null : onPressed,
      style: TextButton.styleFrom(
        foregroundColor: selected ? FlickTokens.onAccent : FlickTokens.textSecondary,
        backgroundColor: selected ? FlickTokens.accent : null, textStyle: FlickText.button,
        minimumSize: const Size(48, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FlickTokens.controlRadius))),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18), const SizedBox(width: 8), Flexible(child: Text(label)),
      ])));
}
