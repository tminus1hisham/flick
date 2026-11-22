import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'focus.dart';

/// An undimmed, input-blocking route on the active navigator, including fullscreen.
Future<T?> showFlickPopover<T>(BuildContext anchor, WidgetBuilder builder,
    {String label = 'Close panel', double? maxWidth, double maxHeightFraction = .7,
    Offset? position}) async {
  final navigator = Navigator.of(anchor);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final box = anchor.findRenderObject()! as RenderBox;
  final rect = position == null
    ? box.localToGlobal(Offset.zero, ancestor: overlay) & box.size
    : overlay.globalToLocal(position) & Size.zero;
  final focus = FocusManager.instance.primaryFocus;
  try {
    return await navigator.push<T>(_PopoverRoute<T>(anchor: rect,
      padding: MediaQuery.paddingOf(anchor),
      themes: InheritedTheme.capture(from: anchor, to: navigator.context),
      builder: builder, label: label, width: maxWidth ?? FlickTv.tracksPanel,
      fraction: maxHeightFraction));
  } finally {
    if (focus?.context != null) focus!.requestFocus();
  }
}

class _PopoverRoute<T> extends PopupRoute<T> {
  _PopoverRoute({required this.anchor, required this.padding, required this.themes,
    required this.builder, required this.label, required this.width, required this.fraction});
  final Rect anchor;
  final EdgeInsets padding;
  final CapturedThemes themes;
  final WidgetBuilder builder;
  final String label;
  final double width, fraction;
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => label;
  @override
  Widget buildModalBarrier() => ModalBarrier(dismissible: true,
    semanticsLabel: label, onDismiss: () => navigator?.pop());
  @override
  Duration get transitionDuration => FocusManager.instance.highlightMode == FocusHighlightMode.traditional ||
      navigator != null && MediaQuery.disableAnimationsOf(navigator!.context)
    ? Duration.zero : FlickTokens.stateDuration;
  @override
  Duration get reverseTransitionDuration => transitionDuration;
  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (MediaQuery.disableAnimationsOf(context) ||
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional) { return child; }
    return FadeTransition(opacity: CurvedAnimation(parent: animation, curve: FlickTokens.curveIn), child: child);
  }
  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
    themes.wrap(Shortcuts(shortcuts: const {
      SingleActivator(LogicalKeyboardKey.escape): BackIntent(),
    }, child: Actions(actions: {
      BackIntent: CallbackAction<BackIntent>(onInvoke: (_) { navigator?.maybePop(); return null; }),
    }, child: CustomSingleChildLayout(delegate: _PopoverPosition(anchor, padding, width, fraction),
      child: Material(color: FlickTokens.surface1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
          side: const BorderSide(color: FlickTokens.outline)), clipBehavior: Clip.antiAlias,
        child: Builder(builder: builder))))));
}

class _PopoverPosition extends SingleChildLayoutDelegate {
  _PopoverPosition(this.anchor, this.padding, this.width, this.fraction);
  final Rect anchor;
  final EdgeInsets padding;
  final double width, fraction;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
    maxWidth: math.min(width, math.max(0, constraints.maxWidth - padding.horizontal - 24)),
    maxHeight: math.max(0, constraints.maxHeight - padding.vertical - 24) * fraction);
  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = padding.left + 12, top = padding.top + 12;
    final right = math.max(left, size.width - padding.right - 12 - childSize.width);
    final bottom = math.max(top, size.height - padding.bottom - 12 - childSize.height);
    final above = anchor.top - childSize.height - 8;
    final y = above >= top ? above : anchor.bottom + 8;
    return Offset((anchor.right - childSize.width).clamp(left, right), y.clamp(top, bottom));
  }
  @override
  bool shouldRelayout(_PopoverPosition old) =>
    anchor != old.anchor || padding != old.padding || width != old.width || fraction != old.fraction;
}
