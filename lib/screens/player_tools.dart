import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chapters.dart';
import '../kit/focus.dart';
import '../kit/calibration.dart';
import '../player_keys.dart';
import '../state.dart';
import '../theme.dart';
import 'sources.dart' show InlineFailure;

/// How long the lock chip must be held. A threshold, not a transition.
const unlockHold = Duration(milliseconds: 800);

enum GestureKind { brightness, volume }

/// Keep every action reachable when the phone toolbar needs more than one row.
class PortraitPlayerToolbar extends StatelessWidget {
  const PortraitPlayerToolbar({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    ),
  );
}

/// The same saved playback choices are available without leaving the video.
class PlaybackOptions extends StatefulWidget {
  const PlaybackOptions({required this.onChanged, super.key});
  final VoidCallback onChanged;
  @override
  State<PlaybackOptions> createState() => _PlaybackOptionsState();
}

class _PlaybackOptionsState extends State<PlaybackOptions> {
  bool _saving = false;
  String? _error;

  Future<void> _save(Future<void> Function() save) async {
    if (_saving) return;
    setState(() { _saving = true; _error = null; });
    try {
      await save();
      widget.onChanged();
    } catch (_) {
      await settings.restoreSaved();
      if (mounted) _error = 'Could not save playback options. Try again.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
    ToolRow(icon: Icons.skip_next, label: 'Autoplay next episode', value: settings.autoplayNext ? 'On' : 'Off',
      onTap: () => _save(() => settings.saveAutoplayNext(!settings.autoplayNext))),
    ToolRow(icon: Icons.fast_forward, label: 'Skip intro button', value: settings.skipSegments ? 'On' : 'Off',
      onTap: () => _save(() => settings.saveSkipSegments(!settings.skipSegments))),
    if (settings.skipSegments)
      ToolRow(icon: Icons.auto_awesome, label: 'Auto-skip intros and recaps', value: settings.autoSkip ? 'On' : 'Off',
        onTap: () => _save(() => settings.saveAutoSkip(!settings.autoSkip))),
    if (_error != null) Text(_error!, style: FlickText.metadata.copyWith(color: context.flick.danger)),
  ]);
}

/// The sheet behind the player's tune button. Spec: design/player-tools.md.
class PlayerToolsPanel extends StatefulWidget {
  const PlayerToolsPanel({required this.rows, this.title = 'Player tools', super.key});
  final List<Widget> rows;
  final String title;
  @override
  State<PlayerToolsPanel> createState() => _PlayerToolsPanelState();
}

class _PlayerToolsPanelState extends State<PlayerToolsPanel> {
  String? _detail;
  final _entries = <String, FocusNode>{};
  FocusNode _entry(String label) => _entries.putIfAbsent(label, () => FocusNode(debugLabel: label));
  void _back() {
    final old = _detail;
    setState(() => _detail = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _entries[old]?.requestFocus();
    });
  }
  @override
  void dispose() { for (final node in _entries.values) { node.dispose(); } super.dispose(); }
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _detail == null,
    onPopInvokedWithResult: (didPop, _) { if (!didPop && _detail != null) _back(); },
    child: _ToolsScope(detail: _detail, entry: _entry,
      open: (label) => setState(() => _detail = label),
      child: Padding(padding: const EdgeInsets.all(FlickTokens.railGap),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (_detail != null) FocusFrame.button(iconOnly: true, semanticLabel: 'Back to player tools', onActivate: _back,
              child: const SizedBox.square(dimension: 48, child: Icon(Icons.arrow_back, size: 20))),
            Expanded(child: Text(_detail ?? widget.title, style: context.tv ? FlickTv.railHeading : FlickText.cardTitle)),
            Tooltip(message: 'Close ${widget.title}', child: FocusFrame.button(iconOnly: true,
              semanticLabel: 'Close ${widget.title}', onActivate: () { setState(() => _detail = null); Navigator.pop(context); },
              child: const SizedBox.square(dimension: 48, child: Icon(Icons.close, size: 20)))),
          ]),
          Flexible(child: SingleChildScrollView(child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.rows)))),
        ])),
    ),
  );
}

class _ToolsScope extends InheritedWidget {
  const _ToolsScope({required this.detail, required this.open, required this.entry, this.body = false, required super.child});
  final String? detail;
  final bool body;
  final ValueChanged<String> open;
  final FocusNode Function(String) entry;
  static _ToolsScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_ToolsScope>();
  @override
  bool updateShouldNotify(_ToolsScope old) => detail != old.detail || body != old.body;
}

/// One tool: icon, label and value, with its controls underneath.
/// [onTap] makes the heading a button; [child] holds choices or a stepper.
class ToolRow extends StatelessWidget {
  const ToolRow({required this.icon, required this.label, this.value, this.onTap, this.child, this.failure, super.key});

  final IconData icon;
  final String label;
  final String? value;

  /// Why the row's change didn't happen, shown under it.
  final String? failure;
  final VoidCallback? onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final scope = _ToolsScope.of(context);
    if (scope?.detail != null && !scope!.body) {
      return scope.detail == label ? _ToolsScope(detail: scope.detail, open: scope.open, entry: scope.entry,
        body: true, child: child ?? const SizedBox.shrink()) : const SizedBox.shrink();
    }
    final activate = onTap ?? (child != null && scope != null ? () => scope.open(label) : null);
    final value = scope == null && child != null ? null : this.value;
    final heading = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
      child: Row(children: [
        Icon(icon, size: device.desktop ? 20 : 24, color: FlickTokens.textSecondary),
        const SizedBox(width: FlickTokens.railGap),
        Expanded(child: Text(label, style: tv ? FlickTv.body : FlickText.button)),
        if (value != null) ...[
          const SizedBox(width: FlickTokens.railGap),
          Flexible(child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: _figures(context).copyWith(color: FlickTokens.textSecondary))),
        ],
      ]),
    );
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      activate == null
          ? MergeSemantics(child: heading)
          : RevealArea(child: FocusFrame.button(compact: false,
              semanticLabel: value == null ? label : '$label, $value',
              focusNode: scope?.entry(label),
              onActivate: activate,
              // The label already says it; the text would be read a second time.
              child: ExcludeSemantics(child: heading),
            )),
      if (failure != null) InlineFailure(message: failure!, action: const SizedBox.shrink()),
      if (child != null && scope == null) ...[
        Padding(
          padding: const EdgeInsets.only(left: 24 + FlickTokens.railGap, bottom: FlickTokens.railGap),
          child: child,
        ),
      ],
    ]);
  }
}

/// A set of options with one selected, marked by the house slash as well as the outline.
class ToolChoices<T> extends StatelessWidget {
  const ToolChoices({required this.label, required this.options, required this.value, required this.onChanged, this.autofocus = false, super.key});

  final String label;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T>? onChanged;

  /// Lands the remote on the selected option when the sheet opens, as Speed does. For the sheet's first row.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final changed = onChanged;
    return Semantics(
      container: true,
      label: label,
      child: Wrap(spacing: FlickTokens.grid * 2, runSpacing: FlickTokens.grid * 2, children: [
        for (final (option, text) in options)
          _ToolButton(
            text,
            selected: option == value,
            autofocus: (autofocus || _ToolsScope.of(context)?.detail != null) && option == value,
            onPressed: changed == null ? null : () {
              if (option != value) {
                if (!context.tv) HapticFeedback.selectionClick();
                changed(option);
              }
            },
          ),
      ]),
    );
  }
}

/// A timing control: a spoken status, two steps and a reset, with an inline failure.
class ToolStepper extends StatelessWidget {
  const ToolStepper({required this.status, required this.earlierLabel, required this.laterLabel, this.onEarlier, this.onLater, this.onReset, this.error, this.onRetry, this.position, super.key});

  final String status;
  final double? position;
  final String earlierLabel, laterLabel;
  final VoidCallback? onEarlier, onLater, onReset;
  final String? error;
  final VoidCallback? onRetry;

  VoidCallback? _step(BuildContext context, VoidCallback? action) => action == null ? null : () {
    if (!context.tv) HapticFeedback.selectionClick();
    action();
  };

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(liveRegion: true, child: Text(status, style: _figures(context))),
      if (position != null) CalibrationRail(value: position!, centered: true),
      const SizedBox(height: FlickTokens.grid * 2),
      Wrap(spacing: FlickTokens.grid * 2, runSpacing: FlickTokens.grid * 2, children: [
        _ToolButton(earlierLabel, autofocus: _ToolsScope.of(context)?.detail != null, onPressed: _step(context, onEarlier)),
        _ToolButton(laterLabel, onPressed: _step(context, onLater)),
        _ToolButton('Reset', onPressed: _step(context, onReset)),
      ]),
      if (error != null) ...[
        const SizedBox(height: FlickTokens.grid * 2),
        Semantics(liveRegion: true, child: Text(error, style: (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.danger))),
        if (onRetry != null) ...[
          const SizedBox(height: FlickTokens.grid),
          _ToolButton('Retry', onPressed: onRetry),
        ],
      ],
    ]);
  }
}

class ChapterTile extends StatelessWidget {
  const ChapterTile({required this.title, required this.time, required this.current, required this.onTap, super.key});

  final String title, time;
  final bool current;
  final VoidCallback onTap;

  @override
  // FocusFrame makes its own node, so the state has to be merged into it to be read with the label.
  Widget build(BuildContext context) => MergeSemantics(child: Semantics(
    selected: current,
    child: RevealArea(child: FocusFrame.button(
      autofocus: current,
      semanticLabel: '$title, $time',
      onActivate: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: FlickTokens.grid * 2, vertical: FlickTokens.grid * 2),
          child: ExcludeSemantics(child: Row(children: [
            if (current) ...[const SlashMarker(), const SizedBox(width: FlickTokens.grid * 2)],
            Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: (context.tv ? FlickTv.body : FlickText.button).copyWith(fontWeight: current ? FontWeight.bold : null))),
            const SizedBox(width: FlickTokens.railGap),
            Text(time, style: _figures(context).copyWith(color: FlickTokens.textSecondary)),
          ])),
        ),
      ),
    )),
  ));
}

/// Follows the chapter playing while a sheet stays open; rebuilds only when it changes.
class _CurrentChapter extends StatelessWidget {
  const _CurrentChapter({required this.chapters, required this.positions, required this.position, required this.builder});

  final List<Chapter> chapters;
  final Stream<Duration> positions;
  final Duration position;
  final Widget Function(BuildContext, int?) builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<int?>(
    initialData: currentChapter(chapters, position),
    stream: positions.map((p) => currentChapter(chapters, p)).distinct(),
    builder: (context, current) => builder(context, current.data),
  );
}

/// The tools sheet's way into the chapter list, reading "3 of 12".
class ChapterRow extends StatelessWidget {
  const ChapterRow({required this.chapters, required this.positions, required this.position, required this.onTap, super.key});

  final List<Chapter> chapters;
  final Stream<Duration> positions;
  final Duration position;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _CurrentChapter(
    chapters: chapters,
    positions: positions,
    position: position,
    builder: (_, current) => ToolRow(
      icon: Icons.format_list_bulleted,
      label: 'Chapters',
      value: current == null ? '${chapters.length}' : '${current + 1} of ${chapters.length}',
      onTap: onTap,
    ),
  );
}

/// Every chapter with its start time. Opens with the current one in view.
class ChapterPanel extends StatefulWidget {
  const ChapterPanel({required this.chapters, required this.positions, required this.position, required this.onSelect, this.embedded = false, super.key});

  final List<Chapter> chapters;
  final Stream<Duration> positions;
  final Duration position;
  final ValueChanged<Duration> onSelect;
  final bool embedded;

  @override
  State<ChapterPanel> createState() => _ChapterPanelState();
}

class _ChapterPanelState extends State<ChapterPanel> {
  final _opening = GlobalKey();
  late final _openedOn = currentChapter(widget.chapters, widget.position);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tile = _opening.currentContext;
      if (tile != null) Scrollable.ensureVisible(tile, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) => _CurrentChapter(
    chapters: widget.chapters,
    positions: widget.positions,
    position: widget.position,
    builder: (_, current) {
      final rows = <Widget>[
      for (final (i, chapter) in widget.chapters.indexed)
        ChapterTile(
          key: i == _openedOn ? _opening : null,
          title: chapterLabel(widget.chapters, i),
          time: playerTime(chapter.start),
          current: i == current,
          onTap: () => widget.onSelect(chapter.start),
        ),
      ];
      return widget.embedded ? Column(mainAxisSize: MainAxisSize.min, children: rows) : PlayerToolsPanel(title: 'Chapters', rows: rows);
    },
  );
}

/// Takes every touch while the screen is locked. A touch asks the player to
/// show the chip; holding the chip for [unlockHold] unlocks. A screen reader's
/// activation unlocks at once: it is already deliberate and has no hold.
class LockOverlay extends StatefulWidget {
  const LockOverlay({required this.chipVisible, required this.onTouch, required this.onUnlock, super.key});

  final bool chipVisible;
  final VoidCallback onTouch, onUnlock;

  @override
  State<LockOverlay> createState() => _LockOverlayState();
}

class _LockOverlayState extends State<LockOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(vsync: this, duration: unlockHold)
    ..addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      final holding = _pointer != null;
      _pointer = null;
      if (holding) {
        HapticFeedback.mediumImpact();
        widget.onUnlock();
      }
    });

  /// The finger holding the chip. Any other finger is ignored until it lifts.
  int? _pointer;

  void _down(PointerDownEvent event) {
    if (_pointer != null) return;
    setState(() => _pointer = event.pointer);
    _hold.forward(from: 0);
  }

  void _up(int pointer) {
    if (pointer != _pointer) return;
    setState(() => _pointer = null);
    _hold.animateBack(0, duration: FlickTokens.stateDuration, curve: FlickTokens.curveIn);
  }

  void _move(PointerMoveEvent event) {
    final size = _chipKey.currentContext?.size;
    if (size == null) return;
    // Sliding off the chip cancels, as a button does.
    if (!(Offset.zero & size).inflate(FlickTokens.grid * 6).contains(event.localPosition)) _up(event.pointer);
  }

  final _chipKey = GlobalKey();

  @override
  void didUpdateWidget(LockOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.chipVisible && _pointer != null) _up(_pointer!);
  }

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(FlickTokens.controlRadius);
    final chip = Container(
      key: _chipKey,
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(minWidth: FlickTokens.minTouchTarget, minHeight: FlickTokens.minTouchTarget),
      decoration: BoxDecoration(color: FlickTokens.surface1.withValues(alpha: 0.85), borderRadius: radius),
      child: Stack(children: [
        if (!still)
          Positioned.fill(child: AnimatedBuilder(
            animation: _hold,
            builder: (_, _) => Transform.scale(
              scaleX: _hold.value,
              alignment: Alignment.centerLeft,
              child: const ColoredBox(color: FlickTokens.accent),
            ),
          )),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: FlickTokens.railGap, vertical: FlickTokens.railGap),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 20, color: FlickTokens.textPrimary),
            const SizedBox(width: FlickTokens.grid * 2),
            Text(still && _pointer != null ? 'Keep holding' : 'Hold to unlock',
              style: FlickText.button.copyWith(color: FlickTokens.textPrimary)),
          ]),
        ),
      ]),
    );
    return BlockSemantics(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => widget.onTouch(),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(FlickTokens.pageGutter),
            child: Align(
              alignment: Alignment.bottomRight,
              // Always in the tree: touch exploration sends no pointer to reveal it.
              child: Semantics(
                container: true,
                button: true,
                label: 'Unlock screen',
                onTap: widget.onUnlock,
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    ignoring: !widget.chipVisible,
                    child: AnimatedOpacity(
                      opacity: widget.chipVisible ? 1 : 0,
                      duration: still ? Duration.zero : FlickTokens.stateDuration,
                      curve: FlickTokens.curveIn,
                      child: Listener(
                        onPointerDown: _down,
                        onPointerMove: _move,
                        onPointerUp: (e) => _up(e.pointer),
                        onPointerCancel: (e) => _up(e.pointer),
                        child: chip,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The level while dragging, on the side the drag belongs to. Appears at once
/// and fades on release. The player announces the final level.
class GestureHud extends StatelessWidget {
  const GestureHud({required this.kind, required this.level, required this.visible, super.key});

  final GestureKind kind;
  final double level;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final amount = level.clamp(0.0, 1.0);
    final icon = kind == GestureKind.brightness
        ? (amount < 0.34 ? Icons.brightness_low : amount < 0.67 ? Icons.brightness_medium : Icons.brightness_high)
        : (amount == 0 ? Icons.volume_off : amount < 0.5 ? Icons.volume_down : Icons.volume_up);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: FlickTokens.sectionGap),
            child: Align(
              alignment: kind == GestureKind.brightness ? Alignment.centerLeft : Alignment.centerRight,
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: visible || still ? Duration.zero : FlickTokens.stateDuration,
                curve: FlickTokens.curveOut,
                child: Container(
                  width: FlickTokens.minTouchTarget,
                  padding: const EdgeInsets.symmetric(vertical: FlickTokens.railGap),
                  // Near-opaque: the level has to read over a bright frame.
                  decoration: BoxDecoration(
                    color: FlickTokens.surface1.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
                    border: Border.all(color: FlickTokens.outline),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      width: FlickTokens.grid * 2,
                      height: FlickTokens.grid * 30,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(FlickTokens.grid),
                        child: Stack(fit: StackFit.expand, children: [
                          const ColoredBox(color: FlickTokens.outline),
                          Transform.scale(
                            scaleY: amount,
                            alignment: Alignment.bottomCenter,
                            child: const ColoredBox(color: FlickTokens.textPrimary),
                          ),
                        ]),
                      ),
                    ),
                    const SizedBox(height: FlickTokens.railGap),
                    Icon(icon, size: device.desktop ? 20 : 24, color: FlickTokens.textPrimary),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton(this.label, {required this.onPressed, this.selected = false, this.autofocus = false});

  final String label;
  final VoidCallback? onPressed;
  final bool selected, autofocus;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final tv = context.tv;
    // FocusFrame makes its own node, so the state has to be merged into it to be read with the label.
    return MergeSemantics(child: Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      child: ExcludeFocus(
        excluding: !enabled,
        child: RevealArea(child: FocusFrame.button(
          autofocus: autofocus,
          semanticLabel: label,
          onActivate: onPressed,
          child: Opacity(
            opacity: enabled ? 1 : 0.5,
            child: Padding(padding: EdgeInsets.all(device.desktop ? 8 : 0), child: Container(
              constraints: BoxConstraints(minHeight: device.desktop ? 32 : FlickTokens.minTouchTarget),
              padding: device.desktop ? const EdgeInsets.all(6) : const EdgeInsets.symmetric(horizontal: FlickTokens.railGap, vertical: FlickTokens.grid * 2),
              decoration: BoxDecoration(
                color: selected ? FlickTokens.surface2 : null,
                borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
              ),
              child: ExcludeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: [
                Visibility(visible: selected, maintainSize: true, maintainAnimation: true, maintainState: true,
                  child: const SlashMarker()), const SizedBox(width: FlickTokens.grid * 2),
                Flexible(child: Text(label,
                    style: (tv ? FlickTv.body : FlickText.button).copyWith(fontWeight: selected ? FontWeight.bold : null))),
              ])),
            )),
          ),
        )),
      ),
    ));
  }
}

TextStyle _figures(BuildContext context) => monoStyle.copyWith(fontSize: context.tv ? 16 : 14, height: 22 / 16);
