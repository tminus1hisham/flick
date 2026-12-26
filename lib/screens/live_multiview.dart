import 'dart:async';

import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../kit/live_loading.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/queue_controls.dart';
import '../live.dart';
import '../multiview.dart';
import '../state.dart';
import '../theme.dart';
import 'live.dart';

class LiveMultiviewScreen extends StatefulWidget {
  const LiveMultiviewScreen({this.controller, this.client, this.managePriority = true, super.key});
  final LiveMultiview? controller;
  final LiveClient? client;
  final bool managePriority;
  @override
  State<LiveMultiviewScreen> createState() => _LiveMultiviewScreenState();
}

class _LiveMultiviewScreenState extends State<LiveMultiviewScreen> with WidgetsBindingObserver {
  late final _view = widget.controller ?? LiveMultiview();
  late final _downloads = downloads;
  final _owner = Object();
  final _chosen = <LiveEvent>[];
  final _addFocus = FocusNode(debugLabel: 'Multiview add');
  int _limit = 2;
  bool _priority = false, _picking = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _view.addListener(_changed);
  }

  void _changed() { if (mounted) setState(() {}); }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final limit = multiviewLimit(MediaQuery.sizeOf(context), tv: context.tv);
    _limit = limit;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _view.resize(_limit);
      if (_chosen.length > _limit) setState(() => _chosen.removeRange(_limit, _chosen.length));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!device.desktop) _view.background(state != AppLifecycleState.resumed);
  }

  void _start() {
    if (_chosen.length < 2) return;
    if (widget.managePriority && !_priority) {
      _priority = true;
      _downloads.beginPlayback(_owner).catchError((Object _) {
        if (mounted) setState(() => _notice = 'Could not prioritize playback. Refresh Downloads to retry.');
      });
    }
    for (final event in _chosen) { _view.add(event, _limit); }
    _chosen.clear();
  }

  Future<void> _add() async {
    if (_picking || _view.tiles.length >= _limit) return;
    _picking = true;
    final event = await Navigator.push<LiveEvent>(context, MaterialPageRoute(builder: (context) => Scaffold(
      appBar: AppBar(title: const Text('Add live stream')),
      body: LiveTab(showHeading: false, client: widget.client, selectedEvents: _view.tiles.map((t) => t.event).toList(), onSelect: (event) {
        if (!_view.contains(event)) Navigator.pop(context, event);
      }),
    )));
    _picking = false;
    if (!mounted) return;
    if (event != null) _view.add(event, _limit);
    _addFocus.requestFocus();
  }

  Future<void> _remove(LiveTile tile) async {
    try { await _view.remove(tile); }
    catch (_) { if (mounted) setState(() => _notice = 'Could not fully close this stream. Leave Multiview and retry.'); }
    if (!mounted) return;
    if (_view.tiles.isEmpty && _priority) {
      _priority = false;
      _downloads.endPlayback(_owner).catchError((Object _) {});
    }
    _addFocus.requestFocus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _view.removeListener(_changed);
    _view.close().catchError((Object _) {}).whenComplete(() {
      if (_priority) _downloads.endPlayback(_owner).catchError((Object _) {});
    });
    _addFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    minimum: context.tv && !device.desktop
      ? const EdgeInsets.symmetric(horizontal: FlickTv.insetH, vertical: FlickTv.insetV) : EdgeInsets.zero,
    child: Scaffold(
    backgroundColor: FlickTokens.background,
    appBar: AppBar(toolbarHeight: 56, title: Text('Multiview · ${_view.tiles.isEmpty ? _chosen.length : _view.tiles.length}/$_limit', style: context.tv ? FlickTv.page : FlickText.cardTitle), actions: [
      if (_view.tiles.isNotEmpty) QueueIconButton(focusNode: _addFocus, tooltip: 'Add live stream',
        onPressed: _view.tiles.length < _limit ? _add : null, icon: const Icon(Icons.add)),
    ]),
    body: SafeArea(child: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
      child: Column(children: [
        if (_notice != null || _view.notice != null) Semantics(liveRegion: true, child: Padding(
          padding: const EdgeInsets.all(8), child: Text(_notice ?? _view.notice!, style: FlickText.metadata))),
        Expanded(key: const ValueKey('multiview-body'), child: _view.tiles.isEmpty ? Column(children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
            Expanded(child: Text('Choose 2–$_limit games', style: FlickText.body)),
            QueueTextButton(onPressed: _chosen.length >= 2 ? _start : null, kind: FlickButtonKind.primary, label: 'Watch ${_chosen.length}'),
          ])),
          Expanded(child: LiveTab(showHeading: false, client: widget.client, selectedEvents: List.of(_chosen), onSelect: (event) => setState(() {
            final index = _chosen.indexWhere((e) => e.id == event.id && e.sport == event.sport);
            if (index >= 0) { _chosen.removeAt(index); } else if (_chosen.length < _limit) { _chosen.add(event); }
          }))),
        ]) : LayoutBuilder(builder: (context, box) {
          final columns = multiviewColumns(_view.tiles.length, box.biggest);
          final rows = (_view.tiles.length / columns).ceil();
          final width = box.maxWidth / columns, height = box.maxHeight / rows;
          // One stable parent and keyed children keep decoders alive on rotation.
          return Stack(children: [for (final (index, tile) in _view.tiles.indexed) Positioned(
            key: ObjectKey(tile), left: index % columns * width, top: index ~/ columns * height,
            width: width, height: height,
            child: _Tile(tile: tile, selected: _view.selected == tile,
              onSelect: () => _view.select(tile), onRemove: () => _remove(tile)),
          )]);
        })),
      ]),
    )),
  ));
}

class _Tile extends StatefulWidget {
  const _Tile({required this.tile, required this.selected, required this.onSelect, required this.onRemove});
  final LiveTile tile;
  final bool selected;
  final VoidCallback onSelect, onRemove;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  final _serverFocus = FocusNode(debugLabel: 'Tile servers');
  final _closeFocus = FocusNode(debugLabel: 'Close tile servers');
  LocalHistoryEntry? _servers;
  bool _hover = false, _focused = false, _touch = false;
  Timer? _hide;
  bool get _shown => _hover || _focused || _touch || MediaQuery.accessibleNavigationOf(context);
  void _reveal() {
    _hide?.cancel();
    if (!_touch) setState(() => _touch = true);
    _hide = Timer(const Duration(seconds: 3), () { if (mounted) setState(() => _touch = false); });
  }
  LiveTile get tile => widget.tile;

  void _openServers() {
    if (_servers != null) return;
    late final LocalHistoryEntry entry;
    entry = LocalHistoryEntry(onRemove: () {
      if (!mounted || _servers != entry) return;
      setState(() => _servers = null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _servers == null) _serverFocus.requestFocus();
      });
    });
    setState(() => _servers = entry);
    ModalRoute.of(context)!.addLocalHistoryEntry(entry);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _servers == entry) _closeFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    final entry = _servers;
    _servers = null;
    entry?.remove();
    _serverFocus.dispose();
    _closeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: tile, builder: (context, _) =>
    MouseRegion(onEnter: (_) => setState(() => _hover = true), onExit: (_) => setState(() => _hover = false),
      child: Focus(canRequestFocus: false, skipTraversal: true,
        onFocusChange: (value) => setState(() => _focused = value),
        child: Padding(padding: const EdgeInsets.all(4), child: DecoratedBox(
          decoration: BoxDecoration(border: Border.all(color: widget.selected ? FlickTokens.accent : FlickTokens.outline,
            width: widget.selected ? 2 : 1), borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
          child: Stack(fit: StackFit.expand, children: [
            ExcludeFocus(excluding: _servers != null, child: ExcludeSemantics(excluding: _servers != null,
              child: IgnorePointer(ignoring: _servers != null, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Row(children: [
                  if (widget.selected) ...[const Icon(Icons.volume_up, size: 16), const SizedBox(width: 8)],
                  Expanded(child: Text('${tile.event.name}${tile.channel == null ? '' : ' · ${tile.channel!.name}'}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tv ? FlickTv.meta : FlickText.metadata)),
                ])),
                Expanded(child: Stack(fit: StackFit.expand, children: [
                  tile.player.video,
                  Semantics(selected: widget.selected, child: FocusFrame(
                    onActivate: () { if (_shown) { widget.onSelect(); } _reveal(); },
                    child: Pressable(enabled: true, child: GestureDetector(behavior: HitTestBehavior.opaque,
                      onTap: () { if (_shown) { widget.onSelect(); } _reveal(); },
                      child: Semantics(label: 'Listen to ${tile.event.name}', onTap: widget.onSelect,
                        child: const SizedBox.expand()))))),
                  if (tile.busy || tile.buffering) IgnorePointer(child: Center(child: LiveLoading(
                    sport: tile.event.sport, label: tile.busy ? 'Opening stream…' : 'Buffering…', compact: true))),
                  if (tile.error != null) Material(color: FlickTokens.background, child: SingleChildScrollView(
                    padding: const EdgeInsets.all(8), child: Column(children: [
                      FlickNotice(sentence: tile.error!, glyph: LedgerGlyph.source, layout: NoticeLayout.inline, actions: [
                        FlickButton('Retry', kind: FlickButtonKind.secondary, notice: true,
                          onPressed: tile.busy ? null : () => tile.start())]),
                    ]))),
                  Positioned(left: 0, right: 0, bottom: 0, child: IgnorePointer(ignoring: !_shown,
                    child: AnimatedOpacity(opacity: _shown ? 1 : 0, alwaysIncludeSemantics: true,
                      duration: MediaQuery.disableAnimationsOf(context) || _focused ? Duration.zero : FlickTokens.stateDuration,
                      child: ColoredBox(color: FlickTokens.surface1.withValues(alpha: .85),
                        child: Listener(onPointerDown: (_) => _reveal(), child: SingleChildScrollView(scrollDirection: Axis.horizontal,
                          child: IconTheme.merge(data: IconThemeData(size: device.desktop ? 20 : 22), child: Row(children: [for (final control in <Widget>[
                            QueueIconButton(onAccessibilityFocus: _reveal, tooltip: '${widget.selected ? 'Listening to' : 'Listen to'} ${tile.event.name}',
                              onPressed: widget.onSelect, icon: Icon(widget.selected ? Icons.volume_up : Icons.volume_off)),
                            QueueIconButton(onAccessibilityFocus: _reveal, tooltip: '${tile.paused ? 'Resume' : 'Pause'} ${tile.event.name}',
                              onPressed: tile.busy ? null : tile.toggle, icon: Icon(tile.paused ? Icons.play_arrow : Icons.pause)),
                            for (final back in [true, false]) QueueIconButton(onAccessibilityFocus: _reveal,
                              tooltip: '${back ? 'Back' : 'Forward'} 10 seconds in ${tile.event.name}',
                              onPressed: tile.busy || tile.error != null || !tile.seekable ? null : () => tile.nudge(back ? -10 : 10),
                              icon: Icon(back ? Icons.replay_10 : Icons.forward_10)),
                            QueueIconButton(onAccessibilityFocus: _reveal, focusNode: _serverFocus, tooltip: 'Servers for ${tile.event.name}',
                              onPressed: tile.channels.isEmpty ? null : _openServers, icon: const Icon(Icons.dns_outlined)),
                            QueueIconButton(onAccessibilityFocus: _reveal, tooltip: 'Return ${tile.event.name} to live', onPressed: tile.busy ? null : tile.live,
                              icon: const Icon(Icons.live_tv)),
                            QueueIconButton(onAccessibilityFocus: _reveal, tooltip: 'Remove ${tile.event.name}', onPressed: widget.onRemove, icon: const Icon(Icons.close)),
                          ]) control]))))),
                    ))),
                ])),
              ])))),
            if (_servers != null) Positioned.fill(child: Material(
              key: ValueKey('servers-${tile.event.sport}-${tile.event.id}'),
              color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
              child: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal), child: Column(children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Row(children: [
                  Expanded(child: Text('Servers', style: context.tv ? FlickTv.card : FlickText.cardTitle)),
                  QueueIconButton(focusNode: _closeFocus, tooltip: 'Close servers for ${tile.event.name}',
                    onPressed: () => _servers?.remove(), icon: const Icon(Icons.close)),
                ])),
                Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), children: [
                  for (final channel in tile.channels) Semantics(selected: channel == tile.channel,
                    child: FlickButton('${channel.name}${channel.available ? '' : ' · Unavailable'}',
                      onPressed: !channel.available || tile.busy ? null : () {
                        _servers?.remove(); tile.start(channel);
                      })),
                ])),
              ])),
            )),
          ]),
        ))),
    ));
}
