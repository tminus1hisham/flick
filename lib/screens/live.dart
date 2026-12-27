import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/cached_image.dart';
import '../kit/focus.dart';
import '../kit/choice.dart';
import '../kit/refresh.dart';
import '../kit/live_loading.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../live.dart';
import '../playback.dart';
import '../team_badges.dart';
import '../theme.dart';
import 'discover.dart';
import 'live_multiview.dart';
import 'torrent_notice.dart' show allowStreaming;

typedef LivePlayerLauncher = Future<void> Function(BuildContext context, String title,
  LiveSource source, Future<LiveSource> Function() resolve,
  {LiveEvent? event, LiveChannel? channel, LiveClient? client});

enum _PresetField { league, name, either }

class _LivePreset {
  const _LivePreset(this.label, {this.aliases = const [], this.field = _PresetField.league, this.logo, this.onLight = false});
  final String label;
  final List<String> aliases;
  final _PresetField field;

  /// TheSportsDB badge (`league/badge/<file>` or `team/badge/<file>`), pinned 2026-11-30 from its lookup API.
  final String? logo;
  /// The badge is drawn for white paper (dark marks), so it sits on the light disc instead of the dark one.
  final bool onLight;
  String? get logoUrl => logo == null ? null : 'https://r2.thesportsdb.com/images/media/$logo.png/small';

  /// Shown while the badge loads, offline, or when there is none: the label's capitals (EPL, F1, TF) or its first letter.
  String get monogram {
    final caps = label.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return caps.length > 4 ? caps.substring(0, 3) : caps.length > 1 ? caps : label[0].toUpperCase();
  }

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
  1: [_LivePreset('EPL', aliases: ['Premier League', 'English Premier League'], logo: 'league/badge/gasy9d1737743125', onLight: true),
    _LivePreset('La Liga', aliases: ['LaLiga'], logo: 'league/badge/ja4it51687628717'),
    _LivePreset('Champions League', logo: 'league/badge/facv1u1742998896'),
    _LivePreset('Man United', aliases: ['Manchester United', 'Man Utd'], field: _PresetField.name, logo: 'team/badge/xzqdr11517660252'),
    _LivePreset('Arsenal', field: _PresetField.name, logo: 'team/badge/uyhbfe1612467038'),
    _LivePreset('Liverpool', field: _PresetField.name, logo: 'team/badge/kfaher1737969724')],
  2: [_LivePreset('NBA', logo: 'league/badge/frdjqy1536585083'), _LivePreset('WNBA', logo: 'league/badge/47llb31573154455'),
    _LivePreset('EuroLeague', aliases: ['Euro League'], logo: 'league/badge/7xjtuy1554397263')],
  3: [_LivePreset('ATP', logo: 'league/badge/q7aej51769857150'), _LivePreset('WTA', logo: 'league/badge/bddhun1768230678', onLight: true),
    _LivePreset('Wimbledon', field: _PresetField.either)],
  4: [_LivePreset('MLB', logo: 'league/badge/c5r83j1521893739'), _LivePreset('NPB', logo: 'league/badge/lk85rg1575038781')],
  6: [_LivePreset('IPL', aliases: ['Indian Premier League'], logo: 'league/badge/gaiti11741709844', onLight: true),
    _LivePreset('Test', aliases: ['Tests'], field: _PresetField.either),
    _LivePreset('ODI', aliases: ['One Day International'], field: _PresetField.either),
    _LivePreset('T20', aliases: ['Twenty20', 'T20I'], field: _PresetField.either)],
  7: [_LivePreset('Formula 1', aliases: ['Formula One', 'F1'], field: _PresetField.either, logo: 'league/badge/g8cofl1513623681'),
    _LivePreset('MotoGP', aliases: ['Moto GP'], field: _PresetField.either, logo: 'league/badge/gg3c201768486075'),
    _LivePreset('NASCAR', field: _PresetField.either, logo: 'league/badge/spqryk1581101437')],
  8: [_LivePreset('Six Nations', aliases: ['6 Nations'], logo: 'league/badge/7h1wr91738670253'),
    _LivePreset('Premiership', logo: 'league/badge/r59qxy1755025703'), _LivePreset('NRL', logo: 'league/badge/g5ocbs1777721333')],
  9: [_LivePreset('NFL', logo: 'league/badge/0z0j131793688031'),
    _LivePreset('College football', aliases: ['NCAA'], logo: 'league/badge/hm3cyr1758455622')],
  10: [_LivePreset('AFL', logo: 'league/badge/wvx4721525519372'), _LivePreset('AFLW', logo: 'league/badge/4grr341659039857')],
  11: [_LivePreset('NHL', logo: 'league/badge/4cem2k1619616539'), _LivePreset('KHL', logo: 'league/badge/tfmf8l1615492008')],
  12: [_LivePreset('BWF'), _LivePreset('All England', field: _PresetField.either)],
  13: [_LivePreset('Nations League', aliases: ['VNL']), _LivePreset('SuperLega', aliases: ['Super Lega'], logo: 'league/badge/vydgs81785498499')],
  14: [_LivePreset('UFC', field: _PresetField.either, logo: 'league/badge/bewnz31717531281'),
    _LivePreset('Boxing', field: _PresetField.either, logo: 'league/badge/j14hx41784791003'),
    _LivePreset('WWE', field: _PresetField.either, logo: 'league/badge/ywtxyv1453504109')],
  15: [_LivePreset('Tour de France', field: _PresetField.either), _LivePreset('Giro', field: _PresetField.either),
    _LivePreset('Vuelta', field: _PresetField.either)],
  // Handball: these are not the football competitions, so they keep monograms.
  16: [_LivePreset('Bundesliga'), _LivePreset('Champions League')],
  17: [_LivePreset('PGA Tour', logo: 'league/badge/quvqqr1423564787'), _LivePreset('LPGA'),
    _LivePreset('DP World Tour', logo: 'league/badge/3cj95h1778512316')],
  18: [_LivePreset('PDC', logo: 'league/badge/isf07m1555602216'), _LivePreset('Premier League')],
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
    final rows = [for (final section in liveSections(events, DateTime.now()))
      for (final (i, event) in section.events.indexed) (heading: i == 0 ? section.heading : null, event: event)];
    final header = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.showHeading) Row(children: [
        Expanded(child: Text('Live', style: context.tv ? FlickTv.page : FlickText.detailTitle)),
        if (widget.onSelect == null) FlickButton('Multiview', icon: Icons.grid_view_rounded,
          onPressed: () async {
            if (!await allowStreaming(context) || !context.mounted) return;
            await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LiveMultiviewScreen()));
          }),
        FlickButton.icon(Icons.refresh, label: 'Refresh events', tooltip: 'Refresh events', onPressed: _busy ? null : _load),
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
          child: LeagueChip(label: preset?.label ?? 'All', mark: _LeagueMark(preset), selected: _preset == preset,
            onSelected: () => setState(() => _preset = preset)),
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
          suffixIcon: _search.text.isEmpty ? null : FlickButton.icon(Icons.close,
            label: 'Clear search', tooltip: 'Clear search', onPressed: _clearSearch),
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
              : _error != null ? _pageNotice(_error!, LedgerGlyph.source, _load)
              : _events.isEmpty && _preset == null && query.isEmpty ? _pageNotice('No events for ${liveSports[_sport]}.', LedgerGlyph.empty, _load)
              : events.isEmpty ? _pageNotice('No games match your filters.', null, _clearFilters, label: 'Clear filters')
              : ListView.separated(
                itemCount: rows.length, separatorBuilder: (_, _) => const SizedBox(height: 8),
                padding: EdgeInsets.fromLTRB(context.tv ? 6 : 0, 6, context.tv ? 6 : 0, 24),
                itemBuilder: (_, i) {
                  final (:heading, :event) = rows[i];
                  final selected = widget.selectedEvents.any((e) => e.sport == event.sport && e.id == event.id);
                  return _LiveRow(heading: heading, first: i == 0, live: isLive(event),
                    selected: widget.onSelect == null ? null : selected, leading: TeamCrests(event.name),
                    title: '${selected ? '✓ ' : ''}${event.name}',
                    detail: [event.league, _eventTime(context, event)].where((s) => s.isNotEmpty).join(' · '),
                    onTap: () => _openEvent(event));
                },
              ))),
          ]),
        ),
      ),
    )));
  }
}

/// A league or club shortcut under the sport row: a pill with its badge and name. Selection fills the pill and adds
/// the house slash; the 48 dp target includes the space above and below the pill.
class LeagueChip extends StatelessWidget {
  const LeagueChip({required this.label, required this.mark, required this.selected, required this.onSelected, super.key});
  final String label;
  final Widget mark;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected, inMutuallyExclusiveGroup: true,
    child: RevealArea(child: FocusFrame.button(compact: false, radius: FlickTokens.pillRadius, onActivate: onSelected,  // stock:allow chip
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration,
        curve: FlickTokens.curveIn,
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsetsDirectional.fromSTEB(5, 5, 14, 5),
        decoration: BoxDecoration(
          color: selected ? FlickTokens.surface2 : FlickTokens.surface1,
          border: Border.all(color: selected ? FlickTokens.outline : FlickTokens.surface1),
          borderRadius: BorderRadius.circular(FlickTokens.pillRadius)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          mark, const SizedBox(width: 8),
          if (selected) ...[const SlashMarker(), const SizedBox(width: 6)],
          Text(label, style: (context.tv ? FlickTv.body : FlickText.button).copyWith(
            color: selected ? FlickTokens.textPrimary : FlickTokens.textSecondary)),
        ]),
      )),
    )),
  );
}

/// The round badge in a [LeagueChip]: the league's logo on a dark disc (light for [_LivePreset.onLight]), its
/// monogram until that loads or when offline, or a grid for All.
class _LeagueMark extends StatelessWidget {
  const _LeagueMark(this.preset);
  final _LivePreset? preset;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(context.tv ? 30 : 26);
    final preset = this.preset, url = preset?.logoUrl;
    final light = url != null && preset!.onLight;
    Widget monogram() => Padding(padding: EdgeInsets.all(size * .18), child: Center(child: FittedBox(fit: BoxFit.scaleDown,
      // RichText, so the chip's own label stays the only Text reading "NBA".
      child: RichText(text: TextSpan(text: preset!.monogram,
        style: FlickText.smallLabel.copyWith(fontWeight: FontWeight.w800, height: 1, color: light ? FlickTokens.background : FlickTokens.textPrimary))))));
    return ExcludeSemantics(child: Container(width: size, height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: preset == null ? FlickTokens.surface2 : light ? FlickTokens.logoTile : FlickTokens.background),
      child: preset == null ? Icon(Icons.apps_rounded, size: size * .58, color: FlickTokens.textSecondary)
        : url == null ? monogram()
        : Image(image: CachedImage(url), fit: BoxFit.contain,
          frameBuilder: (_, image, frame, sync) => frame == null && !sync ? monogram()
            : Padding(padding: EdgeInsets.all(size * .13), child: image),
          errorBuilder: (_, _, _) => monogram()),
    ));
  }
}

/// "Today, 18:00" in the device's own clock format, after what is unusual about the game. The LIVE label covers live ones.
String _eventTime(BuildContext context, LiveEvent event) {
  final day = liveDay(event.start, DateTime.now(), short: true);
  final time = '$day, ${TimeOfDay.fromDateTime(event.start).format(context)}';
  return switch (event.status) {
    10000 => 'Ended · $time',
    10001 => 'Cancelled · $time',
    10002 => 'Interrupted · $time',
    10101 => '$day · Time to be confirmed',
    10102 => 'Suspended · $time',
    10103 => 'Postponed · $time',
    _ => time,
  };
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
    appBar: AppBar(title: Row(children: [
      TeamCrests(widget.event.name, trailing: 12), Expanded(child: Text(widget.event.name, overflow: TextOverflow.ellipsis))])),
    body: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: FlickRefresh(onRefresh: () async { if (!_busy && _resolving == null) await _load(autoplay: false); },
        feedback: _busy || _resolving != null ? const SizedBox.shrink()
          : LiveLoading(sport: widget.event.sport, label: 'Refreshing servers…', compact: true),
        scrollable: !_busy && _resolving == null,
        child: _busy || _resolving != null ? LiveLoading(sport: widget.event.sport,
          label: _busy ? 'Loading servers…' : 'Opening live stream…')
        : _error != null ? _pageNotice(_error!, LedgerGlyph.source, _load)
        : _channels.isEmpty ? _pageNotice('No channels are available for this event yet.', LedgerGlyph.noStreams, _load)
        : ListView(padding: EdgeInsets.all(context.tv ? FlickTv.insetV : FlickTokens.pageGutter), children: [
          if (_notice != null) Padding(padding: const EdgeInsets.only(bottom: 16),
            child: FlickNotice(sentence: _notice!, glyph: LedgerGlyph.playback, layout: NoticeLayout.inline,
              actions: [FlickButton('Retry', kind: FlickButtonKind.secondary, notice: true, onPressed: () => _play(_failedChannel!))])),
          if (!_channels.any((channel) => channel.available))
            FlickNotice(sentence: 'No servers are available for this event yet.', glyph: LedgerGlyph.noStreams,
              layout: NoticeLayout.inline, actions: [_tryAgain(_load)]),
          for (final (i, channel) in _channels.indexed) Padding(padding: const EdgeInsets.only(bottom: 8),
            child: InitialFocus(child: _LiveRow(title: channel.name,
              detail: !channel.available ? 'Unavailable' : _resolving == channel.id ? 'Opening live stream…' : 'Watch live',
              onTap: channel.available ? () => _play(channel) : null, autofocus: i == 0))),
        ])),
    ),
  ));
}

class _LiveRow extends StatelessWidget {
  const _LiveRow({required this.title, required this.detail, required this.onTap, this.autofocus = false, this.leading,
    this.heading, this.first = false, this.live = false, this.selected});
  final String title, detail;
  final VoidCallback? onTap;
  final bool autofocus;
  final Widget? leading;

  /// The section this row opens. Part of the row, so moving up to it on TV brings the heading back into view.
  final String? heading;
  final bool first, live;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final meta = context.tv ? FlickTv.meta : FlickText.metadata;
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: context.tv ? FlickTv.body : FlickText.button),
      const SizedBox(height: 4),
      Text.rich(TextSpan(children: [
        if (live) const WidgetSpan(alignment: PlaceholderAlignment.middle,
          child: Padding(padding: EdgeInsetsDirectional.only(end: 8), child: _LiveLabel())),
        TextSpan(text: detail),
      ]), style: meta),
    ]);
    final row = Semantics(selected: selected, child: FocusFrame.button(  // stock:allow row
      semanticLabel: '$title, ${live ? 'live now, ' : ''}$detail', onActivate: onTap, autofocus: context.tv && autofocus,
      // The label already says all of it; without this, screen readers read each row twice.
      child: ExcludeSemantics(child: Container(constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
        child: leading == null ? text : Row(children: [leading!, Expanded(child: text)]))),
    ));
    return RevealArea(child: heading == null ? row : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: EdgeInsets.only(top: first ? 0 : 16, bottom: 8), child: Semantics(header: true, container: true,
        child: Text(heading!, style: context.tv ? FlickTv.railHeading : FlickText.railHeading))),
      row,
    ]));
  }
}

class _LiveLabel extends StatelessWidget {
  const _LiveLabel();
  @override
  // Inside a Text.rich, which already scales it with the text around it.
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(color: FlickTokens.accent, borderRadius: BorderRadius.circular(FlickTokens.grid)),
    child: Text('LIVE', style: FlickText.smallLabel.copyWith(color: FlickTokens.onAccent, fontWeight: FontWeight.w700)),
  ));
}

/// The two crests of a head-to-head game ("Arsenal vs Chelsea"), found by team name. A side without a known crest shows
/// its initial; a game with no crest at all, or no two sides, shows nothing.
class TeamCrests extends StatefulWidget {
  const TeamCrests(this.eventName, {this.trailing = 14, super.key});
  final String eventName;
  final double trailing;
  @override
  State<TeamCrests> createState() => _TeamCrestsState();
}

class _TeamCrestsState extends State<TeamCrests> {
  late List<String> _teams;
  List<String?>? _urls;

  @override
  void initState() { super.initState(); _find(); }

  @override
  void didUpdateWidget(TeamCrests old) {
    super.didUpdateWidget(old);
    if (old.eventName != widget.eventName) { _drop(); _find(); }
  }

  @override
  void dispose() { _drop(); super.dispose(); }

  void _drop() => _teams.forEach(TeamBadges.drop);

  void _find() {
    final name = widget.eventName;
    _teams = TeamBadges.teams(name);
    _urls = null;
    if (_teams.isEmpty) return;
    Future.wait(_teams.map(TeamBadges.badge)).then((urls) {
      if (mounted && name == widget.eventName) setState(() => _urls = urls);
    });
  }

  @override
  Widget build(BuildContext context) {
    // Initials hold the crests' place from the start, so the title never moves when they arrive.
    if (_teams.isEmpty || !TeamBadges.enabled) return const SizedBox.shrink();
    final urls = _urls ?? const [null, null];
    final size = MediaQuery.textScalerOf(context).scale(context.tv ? 36 : 30);
    return ExcludeSemantics(child: Padding(padding: EdgeInsetsDirectional.only(end: widget.trailing),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 2; i++) Padding(padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 6),
          child: _Crest(urls[i], _teams[i], size)),
      ])));
  }
}

class _Crest extends StatelessWidget {
  const _Crest(this.url, this.team, this.size);
  final String? url;
  final String team;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Crests are drawn for white paper, so they sit on the light disc like the league marks that need it.
    Widget initial() => Center(child: RichText(text: TextSpan(text: team[0].toUpperCase(),
      style: FlickText.smallLabel.copyWith(fontWeight: FontWeight.w800, color: FlickTokens.background))));
    return Container(width: size, height: size,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: FlickTokens.logoTile),
      child: url == null ? initial() : Padding(padding: EdgeInsets.all(size * .13),
        child: Image(image: CachedImage(url!), fit: BoxFit.contain, errorBuilder: (_, _, _) => initial())));
  }
}

FlickButton _tryAgain(VoidCallback onPressed, {String label = 'Retry', FlickButtonKind kind = FlickButtonKind.secondary}) =>
  FlickButton(label, kind: kind, notice: true, onPressed: onPressed);

/// A page-area notice that scrolls, so pull-to-refresh still works. No glyph means a zero-result search.
Widget _pageNotice(String sentence, LedgerGlyph? glyph, VoidCallback onPressed, {String label = 'Retry'}) =>
  SingleChildScrollView(padding: const EdgeInsets.all(24), child: FlickNotice(sentence: sentence, glyph: glyph,
    resultCount: glyph == null ? 0 : null, actions: [_tryAgain(onPressed, label: label, kind: FlickButtonKind.primary)]));
