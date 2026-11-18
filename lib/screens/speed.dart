import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../kit/focus.dart';
import '../kit/tv_surface.dart';
import '../kit/popover.dart';
import '../kit/calibration.dart';
import '../theme.dart';

String speedLabel(double rate) =>
    '${rate == rate.roundToDouble() ? rate.toInt() : rate}×';

Future<void> showSpeedPopover(BuildContext anchor, {required double rate,
    required Future<void> Function(double) onChanged}) =>
  showFlickPopover<void>(anchor, (_) => SpeedPanel(rate: rate, onChanged: onChanged),
    label: 'Close playback speed', maxWidth: 360, maxHeightFraction: .7);

class SpeedPanel extends StatefulWidget {
  const SpeedPanel({required this.rate, required this.onChanged, super.key});
  final double rate;
  final Future<void> Function(double) onChanged;
  @override
  State<SpeedPanel> createState() => _SpeedPanelState();
}

class _SpeedPanelState extends State<SpeedPanel> {
  late double _rate = widget.rate;
  late double _wanted = widget.rate;
  late var _pages = PageController(initialPage: (widget.rate * 4).round() - 1, viewportFraction: .2);
  final _retiredPages = <PageController>[];
  bool _changing = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fraction = MediaQuery.textScalerOf(context).scale(16) > 24 ? 1 / 3 : .2;
    if (_pages.viewportFraction != fraction) {
      _retiredPages.add(_pages);
      _pages = PageController(initialPage: (_wanted * 4).round() - 1, viewportFraction: fraction);
    }
  }
  String? _error;
  late final _reelFocus = FocusNode(debugLabel: 'Playback speed reel', onKeyEvent: (_, event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      FocusScope.of(context).focusInDirection(TraversalDirection.up);
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowLeft && key != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    _select(_wanted + (key == LogicalKeyboardKey.arrowRight ? .25 : -.25), animate: false);
    return KeyEventResult.handled;
  });

  @override
  void dispose() { _pages.dispose(); for (final controller in _retiredPages) { controller.dispose(); } _reelFocus.dispose(); super.dispose(); }

  void _select(double value, {bool animate = true}) {
    final next = (value * 4).round().clamp(1, 16) / 4;
    _change(next);
    final index = (next * 4).round() - 1;
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      _pages.animateToPage(index, duration: FlickTokens.stateDuration, curve: FlickTokens.curveIn);
    } else {
      _pages.jumpToPage(index);
    }
  }

  Future<void> _change(double value) async {
    if (!mounted) return;
    setState(() => _wanted = value);
    if (_changing) return;
    _changing = true;
    while (mounted && _wanted != _rate) {
      final next = _wanted;
      try {
        await widget.onChanged(next);
        if (!mounted) break;
        _rate = next;
        _error = null;
      } catch (_) {
        if (!mounted) break;
        if (_wanted == next) {
          _wanted = _rate;
          _pages.jumpToPage((_rate * 4).round() - 1);
          _error = 'Could not change playback speed. Try again.';
        }
      }
      if (mounted) setState(() {});
    }
    _changing = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(FlickTokens.railGap),
    child: SizedBox(width: 336, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: Text('Playback speed', style: context.tv ? FlickTv.meta : FlickText.button)),
        FocusFrame.button(iconOnly: true, semanticLabel: 'Close playback speed', onActivate: () => Navigator.pop(context),
          child: const SizedBox(width: 48, height: 48, child: Icon(Icons.close, size: 20))),
      ]),
      Semantics(label: 'Playback speed', value: _wanted == _rate ? speedLabel(_rate)
        : '${speedLabel(_wanted)}, applying; currently ${speedLabel(_rate)}',
        increasedValue: _wanted < 4 ? speedLabel(_wanted + .25) : null,
        decreasedValue: _wanted > .25 ? speedLabel(_wanted - .25) : null,
        onIncrease: _wanted < 4 ? () => _select(_wanted + .25, animate: false) : null,
        onDecrease: _wanted > .25 ? () => _select(_wanted - .25, animate: false) : null,
        child: TvControl(child: Focus(autofocus: true, focusNode: _reelFocus,
          child: ExcludeSemantics(child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                GestureBinding.instance.pointerSignalResolver.register(event, (_) {
                  _select(_wanted + (event.scrollDelta.dy > 0 || event.scrollDelta.dx > 0 ? .25 : -.25), animate: false);
                });
              }
            },
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(height: MediaQuery.textScalerOf(context).scale(24) + 24,
                child: AnimatedBuilder(animation: _pages, builder: (context, _) {
                  final page = _pages.hasClients && _pages.position.hasContentDimensions
                    ? _pages.page ?? _pages.initialPage.toDouble() : _pages.initialPage.toDouble();
                  return PageView.builder(key: ValueKey(_pages.viewportFraction), controller: _pages, itemCount: 16,
                    onPageChanged: (index) => _change((index + 1) / 4),
                    itemBuilder: (context, index) {
                      final distance = (index - page).abs();
                      final opacity = distance <= 1 ? 1 - distance * .25 : (.75 - (distance - 1) * .55).clamp(0.0, 1.0);
                      return GestureDetector(behavior: HitTestBehavior.opaque,
                        onTap: distance <= 1.1 ? () => _select((index + 1) / 4) : null,
                        child: Center(child: Opacity(opacity: opacity,
                          child: Text(speedLabel((index + 1) / 4), maxLines: 1, softWrap: false, style: monoStyle.copyWith(
                            fontSize: 16 - distance.clamp(0, 1) * 2,
                            fontWeight: distance < .5 ? FontWeight.w700 : FontWeight.w500)))));
                    });
                })),
              const CalibrationRail(value: .5, centered: true),
            ]),
          ))))),
      if (_changing && _wanted != _rate) Padding(padding: const EdgeInsets.only(top: 8),
        child: Text('Applying ${speedLabel(_wanted)} · playing ${speedLabel(_rate)}', style: context.tv ? FlickTv.meta : FlickText.metadata)),
      if (_error != null) Semantics(liveRegion: true,
        child: Text(_error!, style: FlickText.metadata.copyWith(color: context.flick.danger))),
    ])),
  );
}
