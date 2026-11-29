import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/hover_icon.dart';
import '../kit/focus.dart';
import '../kit/choice.dart';
import '../kit/refresh.dart';
import '../kit/live_loading.dart';
import '../kit/queue_controls.dart';
import '../live.dart';
import '../playback.dart';
import '../theme.dart';
import 'discover.dart';
import 'live_multiview.dart';

typedef LivePlayerLauncher = Future<void> Function(BuildContext context, String title,
  LiveSource source, Future<LiveSource> Function() resolve,
  {LiveEvent? event, LiveChannel? channel, LiveClient? client});

enum _PresetField { league, name, either }

class _LivePreset {
  const _LivePreset(this.label, {this.aliases = const [], this.field = _PresetField.league});
  final String label;
  final List<String> aliases;
  final _PresetField field;

  static String _normalize(String text) => text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  bool matches(LiveEvent event) {
    final fields = switch (field) {
      _PresetField.league => [event.league],
      _PresetField.name => [event.name],
      _PresetField.either => [event.league, event.name],
    };
    return fields.any((text) => [label, ...aliases].any((term) =>
      ' ${_normalize(text)} '.contains(' ${_normalize(term)} ')));
  }
}

const _livePresets = <int, List<_LivePreset>>{
  1: [_LivePreset('EPL', aliases: ['Premier League', 'English Premier League']),
    _LivePreset('La Liga', aliases: ['LaLiga']), _LivePreset('Champions League'),
    _LivePreset('Man United', aliases: ['Manchester United', 'Man Utd'], field: _PresetField.name),
    _LivePreset('Arsenal', field: _PresetField.name), _LivePreset('Liverpool', field: _PresetField.name)],
  2: [_LivePreset('NBA'), _LivePreset('WNBA'), _LivePreset('EuroLeague', aliases: ['Euro League'])],
  3: [_LivePreset('ATP'), _LivePreset('WTA'), _LivePreset('Wimbledon', field: _PresetField.either)],
  4: [_LivePreset('MLB'), _LivePreset('NPB')],
  6: [_LivePreset('IPL', aliases: ['Indian Premier League']), _LivePreset('Test', aliases: ['Tests'], field: _PresetField.either),
    _LivePreset('ODI', aliases: ['One Day International'], field: _PresetField.either),
    _LivePreset('T20', aliases: ['Twenty20', 'T20I'], field: _PresetField.either)],
  7: [_LivePreset('Formula 1', aliases: ['Formula One', 'F1'], field: _PresetField.either),
    _LivePreset('MotoGP', aliases: ['Moto GP'], field: _PresetField.either), _LivePreset('NASCAR', field: _PresetField.either)],
  8: [_LivePreset('Six Nations', aliases: ['6 Nations']), _LivePreset('Premiership'), _LivePreset('NRL')],
  9: [_LivePreset('NFL'), _LivePreset('College football', aliases: ['NCAA'])],
  10: [_LivePreset('AFL'), _LivePreset('AFLW')],
  11: [_LivePreset('NHL'), _LivePreset('KHL')],
  12: [_LivePreset('BWF'), _LivePreset('All England', field: _PresetField.either)],
  13: [_LivePreset('Nations League', aliases: ['VNL']), _LivePreset('SuperLega', aliases: ['Super Lega'])],
  14: [_LivePreset('UFC', field: _PresetField.either), _LivePreset('Boxing', field: _PresetField.either),
    _LivePreset('WWE', field: _PresetField.either)],
  15: [_LivePreset('Tour de France', field: _PresetField.either), _LivePreset('Giro', field: _PresetField.either),
    _LivePreset('Vuelta', field: _PresetField.either)],
  16: [_LivePreset('Bundesliga'), _LivePreset('Champions League')],
  17: [_LivePreset('PGA Tour'), _LivePreset('LPGA'), _LivePreset('DP World Tour')],
  18: [_LivePreset('PDC'), _LivePreset('Premier League')],
  19: [_LivePreset('Diamond League'), _LivePreset('World Championships', field: _PresetField.either)],
  90: [_LivePreset('Snooker', field: _PresetField.either), _LivePreset('Table tennis', field: _PresetField.either),
    _LivePreset('Esports', aliases: ['E sports'], field: _PresetField.either)],
};

class LiveTab extends StatefulWidget {
  const LiveTab({this.active = true, this.client, this.openPlayer = playLive,
    this.onSelect, this.selectedEvents = const [], this.showHeading = true, super.key});
  final bool active;
  final bool showHeading;
  final LiveClient? client;
  final LivePlayerLauncher openPlayer;
  final ValueChanged<LiveEvent>? onSelect;
  final List<LiveEvent> selectedEvents;
  @override
  State<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends State<LiveTab> {
  late final _client = widget.client ?? LiveClient();
  final _search = TextEditingController();
  late final _searchFocus = FocusNode(onKeyEvent: (node, event) {
    if (context.tv && event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowDown) {
      node.focusInDirection(TraversalDirection.down);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  });
  int _sport = 1, _generation = 0;
  _LivePreset? _preset;
  bool _loaded = false, _busy = false;
  List<LiveEvent> _events = [];
  String? _error;
  bool _openingEvent = false;

  Future<void> _openEvent(LiveEvent event) async {
    if (widget.onSelect != null) { widget.onSelect!(event); return; }
    if (_openingEvent) return;
    _openingEvent = true;
    try {
      await Navigator.push(context, MaterialPageRoute<void>(
        builder: (_) => _Channels(event, _client, widget.openPlayer)));
    } finally { _openingEvent = false; }
  }

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(LiveTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_loaded) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _search.clear();
    setState(() {});
  }

  void _clearFilters() {
    _preset = null;
    _clearSearch();
  }

  void _selectSport(int sport) {
    if (_sport == sport) return;
    _sport = sport;
    _preset = null;
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    final token = ++_generation;
    setState(() { _loaded = true; _busy = true; _error = null; if (!refresh) { _events = []; } });
    try {
      final events = await _client.events(_sport);
      if (mounted && token == _generation) setState(() => _events = events);
    } catch (e) {
      if (mounted && token == _generation) setState(() => _error = liveError(e));
    } finally {
      if (mounted && token == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final events = _events.where((event) => (_preset == null || _preset!.matches(event)) &&
      (event.name.toLowerCase().contains(query) || event.league.toLowerCase().contains(query))).toList();
    final header = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.showHeading) Row(children: [
        Expanded(child: Text('Live', style: context.tv ? FlickTv.page : FlickText.detailTitle)),
        if (widget.onSelect == null) QueueTextButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LiveMultiviewScreen())),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.grid_view_rounded, size: 20), SizedBox(width: 8), Text('Multiview')])),
        HoverIcon(child: IconButton(tooltip: 'Refresh events', onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh))),
      ]),
      const SizedBox(height: 8),
      SingleChildScrollView(scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(vertical: 6, horizontal: context.tv ? 6 : 0),
        child: Row(children: [for (final sport in liveSports.entries) Padding(
          padding: const EdgeInsets.only(right: 8),
          child: context.tv ? InitialFocus(child: TvChoice(sport.value, selected: _sport == sport.key,
            onActivate: () => _selectSport(sport.key)))
            : FlickChoice(label: Text(sport.value), selected: _sport == sport.key,
              onSelected: (_) => _selectSport(sport.key)),
        )]),
      ),
      SingleChildScrollView(key: ValueKey('live-presets-$_sport'), scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(vertical: 6, horizontal: context.tv ? 6 : 0),
        child: Row(children: [for (final preset in <_LivePreset?>[null, ..._livePresets[_sport]!]) Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FlickChoice(label: Text(preset?.label ?? 'All'), selected: _preset == preset,
            onSelected: (_) => setState(() => _preset = preset)),
        )]),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _search,
        focusNode: _searchFocus,
        style: context.tv ? FlickTv.body : FlickText.body,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) { if (context.tv) _searchFocus.focusInDirection(TraversalDirection.down); },
        decoration: InputDecoration(
          labelText: 'Search games',
          hintText: 'Team, game or league',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _search.text.isEmpty ? null : HoverIcon(child: IconButton(
            tooltip: 'Clear search', onPressed: _clearSearch, icon: const Icon(Icons.close))),
        ),
      ),
      const SizedBox(height: 12),
    ]);
    return TickerMode(enabled: widget.active, child: Material(color: FlickTokens.background, child: SafeArea(bottom: false,
      child: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
        child: Padding(padding: EdgeInsets.fromLTRB(
          context.tv ? FlickTv.gridPad : FlickTokens.pageGutter, context.tv ? FlickTv.insetV : 8,
          context.tv ? FlickTv.gridPad : FlickTokens.pageGutter, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            header,
            Expanded(child: FlickRefresh(onRefresh: () => _load(refresh: true),
              feedback: _busy ? const SizedBox.shrink() : LiveLoading(sport: _sport, label: 'Refreshing events…', compact: true),
              child: _busy && _events.isEmpty ? ListView(children: [LiveLoading(sport: _sport, label: 'Loading events…')])
              : _error != null ? _LiveNotice(_error!, retry: _load)
              : _events.isEmpty && _preset == null && query.isEmpty ? _LiveNotice('No events for ${liveSports[_sport]}.', retry: _load)
              : events.isEmpty ? _LiveNotice('No games match your filters.', retry: _clearFilters, actionLabel: 'Clear filters')
              : ListView.separated(
                itemCount: events.length, separatorBuilder: (_, _) => const SizedBox(height: 8),
                padding: EdgeInsets.fromLTRB(context.tv ? 6 : 0, 6, context.tv ? 6 : 0, 24),
                itemBuilder: (_, i) {
                  final event = events[i];
                  final selected = widget.selectedEvents.any((e) => e.sport == event.sport && e.id == event.id);
                  return Semantics(selected: widget.onSelect == null ? null : selected, child: _LiveRow(title: '${selected ? '✓ ' : ''}${event.name}', detail: [event.league, _eventTime(event)].where((s) => s.isNotEmpty).join(' · '),
                    onTap: () => _openEvent(event)));
                },
              ))),
          ]),
        ),
      ),
    )));
  }
}

String _eventTime(LiveEvent event) {
  final d = event.start;
  final time = '${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  final status = switch (event.status) {
    >= 10 && < 10000 => 'Live',
    10000 => 'Ended',
    10001 => 'Cancelled',
    10002 => 'Interrupted',
    10101 => 'Time to be confirmed',
    10102 => 'Suspended',
    10103 => 'Postponed',
    _ => '',
  };
  return status.isEmpty ? time : '$status · $time';
}

class _Channels extends StatefulWidget {
  const _Channels(this.event, this.client, this.openPlayer);
  final LiveEvent event;
  final LiveClient client;
  final LivePlayerLauncher openPlayer;
  @override
  State<_Channels> createState() => _ChannelsState();
}

class _ChannelsState extends State<_Channels> {
  List<LiveChannel> _channels = [];
  bool _busy = true;
  int? _resolving;
  String? _error, _notice;
  LiveChannel? _failedChannel;
  bool _sessionActive = false;
  bool _leaving = false;
  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load({bool autoplay = true}) async {
    setState(() { _busy = true; _error = null; _notice = null; });
    try {
      final channels = await widget.client.channels(widget.event);
      if (!mounted || _leaving) return;
      setState(() { _channels = channels; _busy = false; });
      final first = channels.where((channel) => channel.available).firstOrNull;
      if (autoplay && first != null) await _play(first);
    } catch (e) {
      if (mounted) setState(() => _error = liveError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _play(LiveChannel channel) async {
    if (_resolving != null || _leaving) return;
    setState(() { _resolving = channel.id; _notice = null; });
    _sessionActive = true;
    try {
      final source = await widget.client.resolve(channel);
      if (!mounted || _leaving) return;
      await widget.openPlayer(context, '${widget.event.name} · ${channel.name}', source, () => widget.client.resolve(channel),
        event: widget.event, channel: channel, client: widget.client);
      if (mounted && !_leaving) {
        await _stop();
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) setState(() { _notice = liveError(e); _failedChannel = channel; });
    } finally {
      if (mounted && !_leaving) await _stop();
      if (mounted) setState(() => _resolving = null);
    }
  }

  Future<void> _stop() async {
    if (!_sessionActive) return;
    _sessionActive = false;
    try { await widget.client.stop(); } catch (_) {}
  }

  @override
  void dispose() { _stop(); super.dispose(); }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) { _leaving = true; _stop(); }
    },
    child: Scaffold(
    appBar: AppBar(title: Text(widget.event.name)),
    body: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: FlickRefresh(onRefresh: () async { if (!_busy && _resolving == null) await _load(autoplay: false); },
        feedback: _busy || _resolving != null ? const SizedBox.shrink()
          : LiveLoading(sport: widget.event.sport, label: 'Refreshing servers…', compact: true),
        scrollable: !_busy && _resolving == null,
        child: _busy || _resolving != null ? LiveLoading(sport: widget.event.sport,
          label: _busy ? 'Loading servers…' : 'Opening live stream…')
        : _error != null ? _LiveNotice(_error!, retry: _load)
        : _channels.isEmpty ? _LiveNotice('No channels are available for this event yet.', retry: _load)
        : ListView(padding: EdgeInsets.all(context.tv ? FlickTv.insetV : FlickTokens.pageGutter), children: [
          if (_notice != null) Padding(padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(liveRegion: true, child: Text(_notice!, style: FlickText.body)),
              TextButton(onPressed: () => _play(_failedChannel!),
                child: const Text('Retry')),
            ])),
          if (!_channels.any((channel) => channel.available))
            _LiveNotice('No servers are available for this event yet.', retry: _load),
          for (final (i, channel) in _channels.indexed) Padding(padding: const EdgeInsets.only(bottom: 8),
            child: InitialFocus(child: _LiveRow(title: channel.name,
              detail: !channel.available ? 'Unavailable' : _resolving == channel.id ? 'Opening live stream…' : 'Watch live',
              onTap: channel.available ? () => _play(channel) : null, autofocus: i == 0))),
        ])),
    ),
  ));
}

class _LiveRow extends StatelessWidget {
  const _LiveRow({required this.title, required this.detail, required this.onTap, this.autofocus = false});
  final String title, detail;
  final VoidCallback? onTap;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => RevealArea(child: FocusFrame.button(
    semanticLabel: '$title, $detail', onActivate: onTap, autofocus: context.tv && autofocus,
    child: Container(constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: context.tv ? FlickTv.body : FlickText.button),
        const SizedBox(height: 4),
        Text(detail, style: context.tv ? FlickTv.meta : FlickText.metadata),
      ])),
  ));
}

class _LiveNotice extends StatelessWidget {
  const _LiveNotice(this.message, {required this.retry, this.actionLabel = 'Try again'});
  final String message, actionLabel;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(liveRegion: true, child: Text(message, style: context.tv ? FlickTv.body : FlickText.body)),
      const SizedBox(height: 16),
      InitialFocus(child: TextButton(onPressed: retry, child: Text(actionLabel))),
    ]),
  ));
}
