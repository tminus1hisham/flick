import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/focus.dart';
import '../kit/tv_surface.dart';
import '../theme.dart';

String speedLabel(double rate) =>
    '${rate == rate.roundToDouble() ? rate.toInt() : rate}×';

Future<void> showSpeedPopover(BuildContext anchor, {required double rate,
    required Future<void> Function(double) onChanged}) async {
  final navigator = Navigator.of(anchor);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final box = anchor.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  final focus = FocusManager.instance.primaryFocus;
  await navigator.push<void>(_SpeedRoute(anchor: rect, padding: MediaQuery.paddingOf(anchor),
    themes: InheritedTheme.capture(from: anchor, to: navigator.context),
    rate: rate, onChanged: onChanged));
  if (focus?.context != null) focus!.requestFocus();
}

class _SpeedRoute extends PopupRoute<void> {
  _SpeedRoute({required this.anchor, required this.padding, required this.themes,
    required this.rate, required this.onChanged});
  final Rect anchor;
  final EdgeInsets padding;
  final CapturedThemes themes;
  final double rate;
  final Future<void> Function(double) onChanged;
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => 'Close playback speed';
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
    themes.wrap(Actions(actions: {
      BackIntent: CallbackAction<BackIntent>(onInvoke: (_) { navigator?.pop(); return null; }),
    }, child: Shortcuts(shortcuts: const {
      SingleActivator(LogicalKeyboardKey.escape): BackIntent(),
    }, child: CustomSingleChildLayout(delegate: _SpeedPosition(anchor, padding),
      child: Material(color: FlickTokens.surface1,
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius), clipBehavior: Clip.antiAlias,
        child: SpeedPanel(rate: rate, onChanged: onChanged))))));
}

class _SpeedPosition extends SingleChildLayoutDelegate {
  _SpeedPosition(this.anchor, this.padding);
  final Rect anchor;
  final EdgeInsets padding;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
    maxWidth: math.min(360, math.max(0, constraints.maxWidth - padding.horizontal - 24)),
    maxHeight: math.max(0, constraints.maxHeight - padding.vertical - 24));
  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = padding.left + 12, top = padding.top + 12;
    final right = math.max(left, size.width - padding.right - 12 - childSize.width);
    final bottom = math.max(top, size.height - padding.bottom - 12 - childSize.height);
    return Offset((anchor.right - childSize.width).clamp(left, right),
      (anchor.top - childSize.height - 8).clamp(top, bottom));
  }
  @override
  bool shouldRelayout(_SpeedPosition oldDelegate) => anchor != oldDelegate.anchor || padding != oldDelegate.padding;
}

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
  bool _changing = false;
  String? _error;
  late final _sliderFocus = FocusNode(debugLabel: 'Playback speed slider', onKeyEvent: (_, event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      FocusScope.of(context).focusInDirection(TraversalDirection.up);
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowLeft && key != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    _change((_wanted + (key == LogicalKeyboardKey.arrowRight ? 0.25 : -0.25)).clamp(0.25, 4));
    return KeyEventResult.handled;
  });

  @override
  void dispose() { _sliderFocus.dispose(); super.dispose(); }

  Future<void> _change(double value) async {
    _wanted = value;
    if (_changing) return;
    _changing = true;
    while (_wanted != _rate) {
      final next = _wanted;
      try {
        await widget.onChanged(next);
        _rate = next;
        _error = null;
      } catch (_) {
        _wanted = _rate;
        _error = 'Could not change playback speed. Try again.';
      }
      if (mounted) setState(() {});
    }
    _changing = false;
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(FlickTokens.railGap),
    child: SizedBox(width: 336, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: Text('Playback speed', style: context.tv ? FlickTv.meta : FlickText.button)),
        Text(speedLabel(_rate), style: monoStyle),
        const SizedBox(width: FlickTokens.grid),
        FocusFrame.button(semanticLabel: 'Close playback speed', onActivate: () => Navigator.pop(context),
          child: const SizedBox(width: 48, height: 48, child: Icon(Icons.close, size: 20))),
      ]),
      SliderTheme(data: SliderTheme.of(context).copyWith(
        activeTrackColor: FlickTokens.accent, inactiveTrackColor: FlickTokens.outline,
        thumbColor: FlickTokens.textPrimary, overlayColor: FlickTokens.accent.withValues(alpha: 0.15),
        showValueIndicator: ShowValueIndicator.never,
      ), child: Semantics(label: 'Playback speed', child: SizedBox(height: FlickTokens.minTouchTarget,
        child: TvControl(child: Slider(autofocus: true, focusNode: _sliderFocus, min: 0.25, max: 4, divisions: 15, value: _rate,
          semanticFormatterCallback: speedLabel, onChanged: _change))))),
      if (_error != null) Semantics(liveRegion: true,
        child: Text(_error!, style: FlickText.metadata.copyWith(color: context.flick.danger))),
    ])),
  );
}
