import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chapters.dart';
import '../desktop_fullscreen.dart';
import '../kit/bar_button.dart';
import '../kit/focus.dart';
import '../kit/live_loading.dart';
import '../kit/popover.dart';
import '../kit/pressable.dart';
import '../player_keys.dart';
import '../stall.dart';
import '../state.dart' show device;
import '../theme.dart';
import 'buffering.dart';
import 'playback_failure.dart';

/// Whether Up would take the Skip button. Anything open over the video takes Up for itself, and the button must not
/// offer what the remote won't do.
bool tvSkipOpen({required bool panel, required bool modal, required bool upNext, required bool failed}) =>
    !panel && !modal && !upNext && !failed;

/// Remote controls, independent of libmpv so the complete key/focus contract is widget-testable.
class TvPlayerControls extends StatefulWidget {
  const TvPlayerControls({required this.title, this.subtitle, required this.position, required this.duration,
    required this.buffer, required this.playing, required this.panel, required this.tracks,
    required this.buffering, required this.onToggle, required this.onSeek, required this.onExit,
    required this.muted, required this.onVolume, this.onVolumeStep, this.onMute, this.onToggleCaptions, this.now, this.onBar, this.onSpeed, this.onTools, this.onFullscreen, this.onPip, this.chapters = const [],
    required this.onTracks, required this.onCloseTracks, required this.onRetry, this.onRefresh,
    this.logo, this.poster, this.waiting = false, this.live = false, this.liveSport, this.liveRange, this.onLive, this.error, this.failureEpisode, this.failureContext, this.retrying = false, this.subtitlesOn = false, this.onNext, this.onQueue, this.onEpisodes, this.episodesOpen = false, this.onChooseSource, this.onSkip, this.skip, this.panelShown = false, this.panelHeld = false, this.modal = false, this.upNext, this.upNextVisible = false, super.key});
  final String title;
  final String? subtitle, error, logo, poster, failureEpisode, failureContext;
  final bool waiting;
  final bool live;
  final int? liveSport;
  final bool modal;
  final LiveSeekRange? liveRange;
  final Duration position, duration, buffer;

  /// Where playback is right now. [position] and [liveRange] stand still while the bar is hidden, and a key can seek then.
  final ({Duration position, LiveSeekRange? range}) Function()? now;

  /// Told when the bar comes or goes, during builds too: it must only take note.
  final ValueChanged<bool>? onBar;
  final bool playing, panel, retrying, upNextVisible, subtitlesOn, muted;

  /// The Episodes panel is open: its button carries a short slash.
  final bool episodesOpen;
  final Widget tracks;
  final Widget? upNext;
  final BufferView buffering;
  final VoidCallback onToggle, onExit, onTracks, onCloseTracks, onRetry;
  final VoidCallback? onRefresh;
  final Future<void> Function(BuildContext) onVolume;
  final Future<void> Function(BuildContext)? onSpeed;
  final Future<void> Function(BuildContext)? onTools;
  final VoidCallback? onFullscreen;

  /// Desktop only: the small always-on-top player window.
  final VoidCallback? onPip;
  final VoidCallback? onToggleCaptions, onMute;
  final ValueChanged<double>? onVolumeStep;
  final List<Chapter> chapters;
  final VoidCallback? onNext, onQueue, onEpisodes, onChooseSource, onLive;

  /// Up takes the Skip button, while it shows.
  final VoidCallback? onSkip;
  final Widget? skip;

  /// See [BufferingPanel.initiallyShown].
  final bool panelShown;

  /// See [BufferingPanel.held].
  final bool panelHeld;
  final ValueChanged<Duration> onSeek;
  @override
  State<TvPlayerControls> createState() => _TvPlayerControlsState();
}

class _TvPlayerControlsState extends State<TvPlayerControls> {
  final _keys = FocusNode(debugLabel: 'Player keys');
  final _play = FocusNode(debugLabel: 'Play pause');
  final _tracks = FocusNode(debugLabel: 'Subtitles');
  final _speed = FocusNode(debugLabel: 'Speed');
  final _next = FocusNode(debugLabel: 'Next episode');
  final _retry = FocusNode(debugLabel: 'Retry playback');
  final _card = FocusScopeNode(debugLabel: 'Up Next', directionalTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope);
  final _panel = FocusScopeNode(debugLabel: 'Tracks', directionalTraversalEdgeBehavior: TraversalEdgeBehavior.stop);
  Timer? _timer, _hintTimer;
  bool _barUp = false;
  bool get _bar => _barUp;
  set _bar(bool value) {
    // A tooltip left up after its button is gone breaks the page for Narrator until restart, so it goes first: the bar
    // keeps its semantics while it fades, which outlasts the tooltip (75 ms). The system's reduced motion shortens both.
    if (!value) Tooltip.dismissAllToolTips();
    _barUp = value;
    widget.onBar?.call(value);
  }

  Duration get _position => widget.now?.call().position ?? widget.position;
  LiveSeekRange? get _liveRange => widget.now == null ? widget.liveRange : widget.now!().range;
  Duration? _scrub, _hover;
  Duration? _hint, _heldAt;
  LogicalKeyboardKey? _heldKey;

  void _arm() {
    _timer?.cancel();
    if (widget.modal || !_bar || !widget.playing || widget.panel || _scrub != null || _card.hasFocus || widget.error != null) return;
    _timer = Timer(const Duration(seconds: 1), _hide);
  }

  void _show({bool focus = true}) {
    if (!_bar) setState(() => _bar = true);
    if (focus) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !widget.modal && !widget.panel) _play.requestFocus(); });
    _arm();
  }

  void _pointerShow() {
    if (!widget.modal && !widget.panel && widget.error == null) _show(focus: false);
  }

  void _pointerTap() {
    if (widget.modal || widget.error != null) return;
    if (widget.panel) {
      widget.onCloseTracks();
      return;
    }
    widget.onToggle();
    _show(focus: false);
  }

  void _hide() {
    _timer?.cancel();
    if (!mounted || widget.modal || widget.panel || widget.error != null) return;
    setState(() => _bar = false);
    // A popover (the Refresh menu) keeps its focus.
    if (ModalRoute.of(context)?.isCurrent ?? true) _keys.requestFocus();
  }

  void _panelFocus() {
    if (_panel.hasPrimaryFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.modal && widget.panel && _panel.hasPrimaryFocus) enterScope(_panel);
      });
    }
  }

  void _cardFocus() => _arm();

  KeyEventResult _desktopKey(KeyEvent event) {
    if (!device.desktop) return KeyEventResult.ignored;
    final route = ModalRoute.of(context);
    final focusedContext = FocusManager.instance.primaryFocus?.context;
    if ((route != null && !route.isCurrent) || (!_keys.hasFocus &&
        (route == null || focusedContext == null || ModalRoute.of(focusedContext) != route))) {
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) {
      if (event.logicalKey == _heldKey) { _heldAt = null; _heldKey = null; }
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.keyR && keyboard.isControlPressed &&
        !keyboard.isAltPressed && !keyboard.isMetaPressed && !keyboard.isShiftPressed &&
        !widget.modal && !widget.panel &&
        focusedContext?.findAncestorStateOfType<EditableTextState>() == null) {
      if (event is KeyDownEvent) widget.onRefresh?.call();
      return KeyEventResult.handled;
    }
    if (widget.modal || widget.panel || widget.error != null || _card.hasFocus ||
        keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed || keyboard.isShiftPressed ||
        FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null) {
      return KeyEventResult.ignored;
    }
    // Shortcuts act without revealing the bar; one already showing stays up.
    _arm();
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyC) {
      if (event is KeyDownEvent) widget.onToggleCaptions?.call();
    } else if (key == LogicalKeyboardKey.keyM) {
      if (event is KeyDownEvent) widget.onMute?.call();
    } else if (key == LogicalKeyboardKey.keyF) {
      if (event is KeyDownEvent) widget.onFullscreen?.call();
    } else if (key == LogicalKeyboardKey.keyP) {
      if (event is KeyDownEvent) widget.onPip?.call();
    } else if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      widget.onVolumeStep?.call(key == LogicalKeyboardKey.arrowUp ? 5 : -5);
    } else if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      _seek(key == LogicalKeyboardKey.arrowRight, event);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The mouse wheel over the video changes the volume; a list or panel on top keeps its own scrolling.
  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0 ||
        widget.modal || widget.panel || widget.error != null || widget.onVolumeStep == null) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) => widget.onVolumeStep!(event.scrollDelta.dy < 0 ? 5 : -5));
  }

  Future<void> _refreshMenu(TapDownDetails details) async {
    if (widget.modal || widget.panel || widget.onRefresh == null) return;
    final refresh = await showFlickPopover<bool>(context, (context) => Shortcuts(
      shortcuts: const {SingleActivator(LogicalKeyboardKey.keyR, control: true, includeRepeats: false): ActivateIntent()},
      child: Actions(actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) { Navigator.pop(context, true); return null; }),
      }, child: FocusFrame.button(autofocus: true,  // stock:allow row
        onActivate: () => Navigator.pop(context, true),
        child: const Padding(padding: EdgeInsets.all(16),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.refresh, size: 20), SizedBox(width: 12),
            Flexible(child: Text('Refresh', style: FlickText.button)),
            SizedBox(width: 32), Text('Ctrl+R', style: FlickText.metadata),
          ])),
      )),
    ), label: 'Close refresh menu', position: details.globalPosition, maxWidth: 280);
    if (mounted && refresh == true) widget.onRefresh?.call();
  }

  void _seek(bool forward, KeyEvent event) {
    final range = _liveRange;
    if (widget.live && range == null) { _show(); return; }
    if (event is! KeyRepeatEvent || _heldKey != event.logicalKey) {
      _heldAt = event.timeStamp;
      _heldKey = event.logicalKey;
    }
    _seekStep(forward, held: event.timeStamp - (_heldAt ?? event.timeStamp));
  }

  void _seekStep(bool forward, {Duration held = Duration.zero}) {
    final range = _liveRange;
    if (widget.live && range == null) return;
    final start = widget.live ? range!.start : Duration.zero;
    final end = widget.live ? range!.end : widget.duration;
    final offset = tvSeek((_hint ?? _position) - start, end - start, forward: forward,
      held: held);
    if (offset == null) { _show(); return; }
    final target = offset + start;
    setState(() => _hint = target);
    widget.onSeek(target);
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(seconds: 1), () { if (mounted && !widget.modal) setState(() => _hint = null); });
    _arm();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) {
      if (event.logicalKey == _heldKey) { _heldAt = null; _heldKey = null; }
      return KeyEventResult.ignored;
    }
    // Android also sends popRoute for Back; PopScope owns that press once.
    if (event.logicalKey == LogicalKeyboardKey.goBack && defaultTargetPlatform == TargetPlatform.android) {
      return KeyEventResult.ignored;
    }
    _arm();
    if (widget.modal) return KeyEventResult.ignored;
    if (device.desktop && (HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed || HardwareKeyboard.instance.isShiftPressed)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (device.desktop && !widget.panel && _keys.hasPrimaryFocus && key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) widget.onToggle();
      return KeyEventResult.handled;
    }
    if (widget.error != null && !widget.panel) {
      if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
        widget.onExit(); return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // Shortcuts no longer reveal the bar, so a keyboard needs a key that does.
    if (!_bar && !widget.panel && key == LogicalKeyboardKey.tab) {
      _show();
      return KeyEventResult.handled;
    }
    // Down only: holding Up must not run on into the next segment's button.
    if (key == LogicalKeyboardKey.arrowUp && event is KeyDownEvent && !_card.hasFocus && widget.onSkip != null &&
        tvSkipOpen(panel: widget.panel, modal: widget.modal, upNext: widget.upNextVisible, failed: widget.error != null)) {
      widget.onSkip!();
      return KeyEventResult.handled;
    }
    if (_bar && !widget.panel && key == LogicalKeyboardKey.arrowUp && widget.upNextVisible &&
        (_tracks.hasFocus || _next.hasFocus)) {
      enterScope(_card);
      return KeyEventResult.handled;
    }
    // Down from the card returns to the bar; its own controls still receive Left/Right and Select.
    if (_card.hasFocus && key == LogicalKeyboardKey.arrowDown) {
      _play.requestFocus();
      return KeyEventResult.handled;
    }
    final command = tvPlayerKey(key, bar: _bar || _card.hasFocus, panel: widget.panel, repeat: event is KeyRepeatEvent);
    switch (command) {
      case TvPlayerCommand.toggle:
        widget.onToggle();
        if (!widget.panel && !_bar && key != LogicalKeyboardKey.mediaPlayPause) _show();
      case TvPlayerCommand.play:
        if (!widget.playing) widget.onToggle();
      case TvPlayerCommand.pause:
        if (widget.playing) widget.onToggle();
      case TvPlayerCommand.backward: _seek(false, event);
      case TvPlayerCommand.forward: _seek(true, event);
      case TvPlayerCommand.show: _show();
      case TvPlayerCommand.hide: _hide();
      case TvPlayerCommand.closeTracks: widget.onCloseTracks();
      case TvPlayerCommand.exit: widget.onExit();
      case TvPlayerCommand.none: return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    // Toolbar focus handlers consume arrows, so desktop playback shortcuts run first.
    FocusManager.instance.addEarlyKeyEventHandler(_desktopKey);
    _panel.addListener(_panelFocus);
    _card.addListener(_cardFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.error != null) { _retry.requestFocus(); }
      else if (widget.panel) { enterScope(_panel); }
    });
  }

  @override
  void didUpdateWidget(TvPlayerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.modal) { _timer?.cancel(); return; }
    if (oldWidget.modal) _arm();
    if (oldWidget.playing != widget.playing) _arm();
    if (device.desktop && oldWidget.playing && !widget.playing && !_bar) {
      _bar = true;
    }
    if (oldWidget.panel != widget.panel) {
      _timer?.cancel();
      if (widget.panel) _bar = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.modal) return;
        if (widget.panel) { enterScope(_panel); }
        else if (widget.error != null) { _retry.requestFocus(); }
        else { _tracks.requestFocus(); _arm(); }
      });
    }
    if (oldWidget.error == null && widget.error != null && !widget.panel) {
      _timer?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !widget.modal) _retry.requestFocus(); });
    } else if (oldWidget.error != null && widget.error == null && !widget.panel) {
      _bar = false;
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !widget.modal) _keys.requestFocus(); });
    }
    if (oldWidget.upNextVisible && !widget.upNextVisible && _card.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !widget.modal) _play.requestFocus(); });
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_desktopKey);
    _timer?.cancel(); _hintTimer?.cancel();
    _panel.removeListener(_panelFocus); _card.removeListener(_cardFocus);
    for (final node in [_keys, _play, _tracks, _speed, _next, _retry, _card, _panel]) { node.dispose(); }
    super.dispose();
  }

  Widget _button(IconData icon, String label, VoidCallback? action, {FocusNode? node, bool disc = false, bool iconOnly = false, bool selected = false, bool open = false}) {
    final activate = action == null ? null : () {
      action();
      if (device.desktop) _arm();
    };
    return FlickTooltip(message: label, child: MergeSemantics(child: Semantics(enabled: action != null, toggled: selected ? true : null,
      child: disc || iconOnly
        ? PlayerBarButton(icon: icon, label: label, onPressed: activate, focusNode: node, disc: disc, selected: selected, open: open)
        : FlickButton(label, icon: icon, kind: FlickButtonKind.quiet, focusNode: node, onPressed: activate))));
  }

  Duration _timelineAt(double x, double width) {
    final end = (widget.duration - const Duration(seconds: 1)).inMicroseconds.clamp(0, widget.duration.inMicroseconds);
    return Duration(microseconds: ((x / width).clamp(0.0, 1.0) * end).round());
  }

  Widget _timeline() => Semantics(
    label: '${playerTime(_scrub ?? _position)} of ${playerTime(widget.duration)}',
    value: playerTime(_scrub ?? _position),
    increasedValue: widget.duration > Duration.zero ? playerTime(tvSeek(_position, widget.duration, forward: true)!) : null,
    decreasedValue: widget.duration > Duration.zero ? playerTime(tvSeek(_position, widget.duration, forward: false)!) : null,
    onIncrease: widget.duration > Duration.zero ? () => widget.onSeek(tvSeek(_position, widget.duration, forward: true)!) : null,
    onDecrease: widget.duration > Duration.zero ? () => widget.onSeek(tvSeek(_position, widget.duration, forward: false)!) : null,
    child: LayoutBuilder(builder: (context, box) => MouseRegion(
      onHover: device.desktop && widget.duration > Duration.zero
        ? (e) => setState(() => _hover = _timelineAt(e.localPosition.dx, box.maxWidth)) : null,
      onExit: (_) { if (_hover != null) setState(() => _hover = null); },
      child: GestureDetector(
      key: const ValueKey('player-timeline'), behavior: HitTestBehavior.opaque,
      onTapUp: widget.duration > Duration.zero ? (d) { widget.onSeek(_timelineAt(d.localPosition.dx, box.maxWidth)); _arm(); } : null,
      onHorizontalDragStart: widget.duration > Duration.zero ? (d) {
        _timer?.cancel();
        setState(() => _scrub = _timelineAt(d.localPosition.dx, box.maxWidth));
      } : null,
      onHorizontalDragUpdate: widget.duration > Duration.zero ? (d) => setState(() => _scrub = _timelineAt(d.localPosition.dx, box.maxWidth)) : null,
      onHorizontalDragEnd: widget.duration > Duration.zero ? (_) {
        final target = _scrub;
        setState(() => _scrub = null);
        if (target != null) widget.onSeek(target);
        _arm();
      } : null,
      onHorizontalDragCancel: () { setState(() => _scrub = null); _arm(); },
      child: SizedBox(height: FlickTokens.minTouchTarget, child: Stack(clipBehavior: Clip.none, children: [Center(child: SizedBox(height: 4,
        child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: FlickTokens.outline)),
          Align(alignment: Alignment.centerLeft, child: SizedBox(width: box.maxWidth * _fraction(widget.buffer), height: 4,
            child: const ColoredBox(color: FlickTokens.textSecondary))),
          Align(alignment: Alignment.centerLeft, child: SizedBox(width: box.maxWidth * _fraction(_scrub ?? _position), height: 4,
            child: const ColoredBox(color: FlickTokens.activeMarker))),
          if (hasChapterList(widget.chapters))
            for (final chapter in widget.chapters)
              if (chapter.start > Duration.zero && chapter.start < widget.duration)
                Positioned(left: box.maxWidth * _fraction(chapter.start) - 1, top: 0, bottom: 0, width: 2,
                  child: const ColoredBox(color: FlickTokens.background)),
        ]),
      )),
      // The time a click would go to, centred on the pointer and kept inside the bar.
      if ((_scrub ?? _hover) case final at?) Positioned(left: box.maxWidth * _fraction(at), bottom: 30,
        child: FractionalTranslation(translation: Offset(-_fraction(at), 0),
          child: ExcludeSemantics(child: Container(key: const ValueKey('timeline-time'),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
            child: Text(playerTime(at), style: monoStyle.copyWith(fontSize: 14)))))),
      ])),
    ))),
  );

  Widget _barView() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    if (!widget.live) _timeline(),
    Row(children: [
      _button(widget.playing ? Icons.pause : Icons.play_arrow_rounded, widget.playing ? 'Pause' : 'Play',
        () { widget.onToggle(); _arm(); }, node: _play, disc: true),
      if (device.desktop) ...[
        const SizedBox(width: 8),
        _button(Icons.replay_10, 'Back 10 seconds',
          (widget.live ? _liveRange != null : widget.duration > Duration.zero) ? () => _seekStep(false) : null, iconOnly: true),
        const SizedBox(width: 8),
        _button(Icons.forward_10, 'Forward 10 seconds',
          (widget.live ? _liveRange != null : widget.duration > Duration.zero) ? () => _seekStep(true) : null, iconOnly: true),
      ],
      const SizedBox(width: 8),
      Expanded(child: widget.live && widget.onLive != null
        ? Align(alignment: Alignment.centerLeft, child: _button(Icons.live_tv, 'Live', () { widget.onLive!(); _arm(); }))
        : Text(widget.live ? 'Live' : '${playerTime(_scrub ?? _position)} / ${playerTime(widget.duration)}',
          style: monoStyle.copyWith(fontSize: 16, height: 22 / 16))),
      _button(widget.subtitlesOn ? Icons.closed_caption : Icons.closed_caption_outlined, 'Subtitles', widget.onTracks, node: _tracks, iconOnly: true, selected: widget.subtitlesOn),
      if (widget.onSpeed != null) ...[
        const SizedBox(width: 8),
        Builder(builder: (context) => _button(Icons.speed, 'Speed', () async {
          _timer?.cancel();
          await widget.onSpeed!(context);
          if (mounted) { _speed.requestFocus(); _arm(); }
        }, node: _speed, iconOnly: true)),
      ],
      if (widget.onTools != null) ...[
        const SizedBox(width: 8),
        Builder(builder: (anchor) => _button(Icons.tune, 'Player tools', () async {
          _timer?.cancel();
          await widget.onTools!(anchor);
          if (mounted && !widget.modal) _arm();
        }, iconOnly: true)),
      ],
      if (widget.onQueue != null) ...[
        const SizedBox(width: 8), _button(Icons.playlist_play, widget.live ? 'Live queue and servers' : 'Playback queue', () {
          _timer?.cancel();
          widget.onQueue!();
        }, iconOnly: true),
      ],
      if (widget.onNext != null) ...[
        const SizedBox(width: 8), _button(Icons.skip_next, 'Next episode', widget.onNext, node: _next, iconOnly: true),
      ],
      if (widget.onEpisodes != null) ...[
        const SizedBox(width: 8), _button(Icons.video_library_outlined, 'Episodes', () {
          _timer?.cancel();
          widget.onEpisodes!();
        }, iconOnly: true, open: widget.episodesOpen),
      ],
      const SizedBox(width: 8),
      Builder(builder: (anchor) => _button(widget.muted ? Icons.volume_off : Icons.volume_up,
        widget.muted ? 'Volume (muted)' : 'Volume', () async {
          _timer?.cancel();
          await widget.onVolume(anchor);
          if (mounted && !widget.modal) _arm();
        }, iconOnly: true)),
      if (widget.onPip != null) ...[
        const SizedBox(width: 8), _button(Icons.picture_in_picture_alt, 'Picture-in-picture', widget.onPip, iconOnly: true),
      ],
      if (widget.onFullscreen != null) ...[
        const SizedBox(width: 8), ValueListenableBuilder(valueListenable: desktopFullscreen,
          builder: (_, fullscreen, _) => _button(fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            fullscreen ? 'Exit fullscreen' : 'Enter fullscreen', widget.onFullscreen, iconOnly: true)),
      ],
    ]),
  ]);

  double _fraction(Duration duration) => widget.duration > Duration.zero
      ? (duration.inMilliseconds / widget.duration.inMilliseconds).clamp(0.0, 1.0) : 0;

  Widget _chrome(Widget child) => TweenAnimationBuilder<double>(
    tween: Tween(end: _bar ? 1.0 : 0.0),
    duration: device.desktop ? FlickTokens.stateDuration : Duration.zero,
    builder: (_, opacity, chrome) => opacity == 0 && !_bar ? const SizedBox.shrink() : Opacity(opacity: opacity, child: chrome),
    child: IgnorePointer(ignoring: !_bar,
      child: ExcludeFocus(excluding: !_bar, child: child)),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.panel && (widget.error != null || !_bar),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) { widget.panel ? widget.onCloseTracks() : _hide(); }
    },
    child: MouseRegion(onHover: device.desktop ? (_) => _pointerShow() : null,
      // The pointer leaves with the toolbar.
      cursor: device.desktop && !_bar && !widget.modal && !widget.panel && widget.error == null
          ? SystemMouseCursors.none : MouseCursor.defer,
      child: Listener(behavior: HitTestBehavior.translucent, onPointerSignal: device.desktop ? _wheel : null,
      child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: device.desktop ? _pointerTap : null,
      onSecondaryTapDown: device.desktop ? _refreshMenu : null,
      child: Focus(focusNode: _keys, autofocus: true, skipTraversal: true, onKeyEvent: _key,
      child: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
        child: Stack(children: [
          if (widget.error == null) Positioned.fill(child: _chrome(IgnorePointer(child: DecoratedBox(
            decoration: BoxDecoration(gradient: context.flick.scrimTop))))),
          // The scrims use the established transparent middle so the video stays visible.
          if (widget.error == null) Positioned.fill(child: _chrome(IgnorePointer(child: DecoratedBox(
            decoration: BoxDecoration(gradient: context.flick.scrimBottom))))),
          if (widget.error == null) ExcludeFocus(excluding: widget.panel, child: ExcludeSemantics(excluding: widget.panel,
            child: Stack(children: [
              Positioned(left: FlickTv.insetH, right: FlickTv.insetH, top: FlickTv.insetV,
                child: _chrome(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _button(Icons.arrow_back, 'Back', widget.onExit, iconOnly: true),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: FlickTv.page),
                      if (widget.subtitle != null) Text(widget.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: FlickTv.body),
                    ])),
                  ]))),
              Positioned.fill(child: TickerMode(enabled: !widget.panel, child: BufferingPanel(view: widget.buffering, title: widget.title, logo: widget.logo, poster: widget.poster, liveSport: widget.liveSport,
                waiting: widget.waiting, initiallyShown: widget.panelShown, held: widget.panelHeld))),
              if (widget.upNext != null) Positioned(right: FlickTv.insetH + FlickTv.gridPad,
                bottom: FlickTv.insetV + (device.desktop && !_bar ? FlickTv.gridPad : FlickTv.barClearance),
                child: FocusScope(node: _card, child: widget.upNext!)),
              Positioned(left: FlickTv.insetH + FlickTv.gridPad, right: FlickTv.insetH + FlickTv.gridPad,
                bottom: FlickTv.insetV + FlickTv.gridPad, child: _chrome(
                  GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, child: _barView()))),
              if (_hint != null) Positioned(left: FlickTv.insetH, right: FlickTv.insetH, bottom: FlickTv.insetV + 40,
                child: Center(child: Semantics(liveRegion: true, child: Text('Seeking ${playerTime(_hint!)}',
                  style: monoStyle.copyWith(fontSize: 18, backgroundColor: FlickTokens.surface1))))),
              // Just above the bar, at 1.3x text too.
              if (widget.skip != null) Positioned(key: const ValueKey('skip'), right: FlickTv.insetH + FlickTv.gridPad,
                bottom: FlickTv.insetV + (device.desktop && !_bar ? FlickTv.gridPad : 108), child: widget.skip!),
            ]))),
          // Keyed: the slot outlives the error (exit fade) while siblings before it come and go.
          Positioned.fill(key: const ValueKey('failure-slot'), child: ExcludeFocus(excluding: widget.panel,
            child: FailureSlot(show: widget.error != null, failure: () => PlaybackFailure(
              cause: "The source didn't respond or the file can't be played.",
              retrying: widget.retrying, onRetry: widget.onRetry, retryFocus: _retry,
              escapeLabel: widget.onChooseSource == null ? 'Back' : widget.live ? 'Choose another source' : 'Choose another server',
              onEscape: widget.onChooseSource ?? widget.onExit, poster: widget.poster,
              episode: widget.failureEpisode, context: widget.failureContext,
              live: widget.live && widget.retrying
                  ? LiveLoading(sport: widget.liveSport ?? 90, label: 'Opening live stream…', compact: true) : null,
            )))),
          if (widget.panel) Positioned(top: 0, right: 0, bottom: FlickTv.barClearance,
            width: FlickTv.sidePanel(MediaQuery.sizeOf(context).width),
            child: Material(color: FlickTokens.surface1.withValues(alpha: 0.94),
              shape: const Border(left: BorderSide(color: FlickTokens.outline)), child: Padding(
              padding: EdgeInsets.fromLTRB(24, FlickTv.insetV, device.desktop ? 24 : FlickTv.insetH, 16),
              child: FocusScope(node: _panel, child: widget.tracks),
            ))),
        ]),
      ),
    )))),
  );
}
