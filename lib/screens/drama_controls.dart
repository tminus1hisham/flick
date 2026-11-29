import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../theme.dart';

/// Controls stay in safe bands; only the unobstructed video owns feed gestures.
class DramaPortraitControls extends StatefulWidget {
  const DramaPortraitControls({required this.title, required this.subtitle,
    required this.playing, required this.enabled, required this.onToggle,
    required this.onPrevious, required this.onNext, required this.onBack,
    required this.onRewind, required this.onForward, required this.actions,
    required this.timeline, required this.position, this.companion, this.loading = false, super.key});
  final String title;
  final String? subtitle;
  final bool playing, enabled, loading;
  final VoidCallback onToggle, onPrevious, onNext, onBack, onRewind, onForward;
  final List<Widget> actions;
  final Widget timeline, position;
  final Widget? companion;

  @override
  State<DramaPortraitControls> createState() => _DramaPortraitControlsState();
}

class _DramaPortraitControlsState extends State<DramaPortraitControls> {
  double _drag = 0;

  Widget _button(String label, IconData icon, VoidCallback callback) => IconButton(
    tooltip: label, onPressed: widget.enabled ? callback : null,
    constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    icon: Icon(icon, color: FlickTokens.textPrimary));

  @override
  Widget build(BuildContext context) => SafeArea(child: Stack(children: [
    Positioned.fill(child: Semantics(
      label: widget.playing ? 'Pause video' : 'Play video', button: true,
      customSemanticsActions: widget.enabled ? {
        const CustomSemanticsAction(label: 'Previous episode'): widget.onPrevious,
        const CustomSemanticsAction(label: 'Next episode'): widget.onNext,
      } : null,
      child: GestureDetector(
        key: const ValueKey('drama-feed-gesture'), behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onToggle : null,
        onVerticalDragStart: widget.enabled ? (_) => _drag = 0 : null,
        onVerticalDragUpdate: widget.enabled ? (event) => _drag += event.primaryDelta ?? 0 : null,
        onVerticalDragCancel: () => _drag = 0,
        onVerticalDragEnd: widget.enabled ? (event) {
          final distance = _drag;
          _drag = 0;
          if (distance.abs() < 64 && (event.primaryVelocity ?? 0).abs() < 500) return;
          final direction = distance.abs() >= 64 ? distance : event.primaryVelocity!;
          (direction < 0 ? widget.onNext : widget.onPrevious)();
        } : null,
        child: widget.loading ? Center(child: Semantics(liveRegion: true,
          child: Text('Opening episode…', style: FlickText.button)))
          : !widget.playing ? Center(child: _button('Play', Icons.play_arrow_rounded, widget.onToggle))
          : const SizedBox.expand(),
      ),
    )),
    Positioned(top: 0, left: 0, right: 0, child: DecoratedBox(
      decoration: BoxDecoration(color: FlickTokens.background.withValues(alpha: .7)),
      child: Row(children: [
        IconButton(tooltip: 'Back', onPressed: widget.onBack,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          icon: const Icon(Icons.arrow_back, color: FlickTokens.textPrimary)),
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: FlickTokens.grid * 2),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: FlickText.button),
            if (widget.subtitle != null) Text(widget.subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: FlickText.metadata.copyWith(color: FlickTokens.textSecondary)),
          ]))),
        ?widget.companion,
      ]))),
    Positioned(right: FlickTokens.grid * 2, bottom: 144, child: DecoratedBox(
      decoration: BoxDecoration(color: FlickTokens.background.withValues(alpha: .7),
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
      child: Column(mainAxisSize: MainAxisSize.min, children: widget.actions))),
    Positioned(bottom: 0, left: 0, right: 0, child: DecoratedBox(
      decoration: BoxDecoration(color: FlickTokens.background.withValues(alpha: .7)),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: FlickTokens.railGap),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(height: 48, child: widget.timeline),
          Row(children: [
            _button('Back 10 seconds', Icons.replay_10, widget.onRewind),
            Expanded(child: Center(child: widget.position)),
            _button('Forward 10 seconds', Icons.forward_10, widget.onForward),
          ]),
        ])))),
  ]));
}
