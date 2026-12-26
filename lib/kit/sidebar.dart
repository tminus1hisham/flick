import 'package:flutter/material.dart';

import '../state.dart' show device;
import '../theme.dart';
import 'focus.dart';
import 'sheet.dart';

/// A modal route owns focus and Back even above media_kit's fullscreen route.
Future<T?> showPlaybackSidebar<T>(BuildContext context, WidgetBuilder builder,
    {bool mobileSheet = true, String barrierLabel = 'Close playback queue', bool aboveBar = false}) {
  final focus = FocusManager.instance.primaryFocus;
  if (!context.tv && mobileSheet) {
    return showFlickSheet<T>(context, builder, draggable: true)
      .whenComplete(() { if (focus?.context != null) focus!.requestFocus(); });
  }
  final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.sheetDuration;
  return Navigator.of(context).push<T>(PageRouteBuilder<T>(
    opaque: false, barrierDismissible: true, barrierLabel: barrierLabel,
    barrierColor: FlickTokens.background.withValues(alpha: 0.25),
    transitionDuration: duration, reverseTransitionDuration: duration,
    pageBuilder: (context, _, _) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: aboveBar && (context.tv || device.desktop)
        // Beside the player: the shared side-panel frame, stopping above the bar so it stays in view.
        ? Stack(children: [Positioned(top: 0, right: 0, bottom: FlickTv.barClearance,
            width: FlickTv.sidePanel(MediaQuery.sizeOf(context).width),
            child: Material(color: FlickTokens.surface1.withValues(alpha: 0.94),
              shape: const Border(left: BorderSide(color: FlickTokens.outline)), child: builder(context)))])
        : Align(alignment: Alignment.centerRight,
        child: SizedBox(width: (MediaQuery.sizeOf(context).width - (context.tv ? 0 : 48)).clamp(0, 440).toDouble(),
          child: Material(color: FlickTokens.surface1.withValues(alpha: 0.94),
            child: SafeArea(child: builder(context)))))),
    transitionsBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
        CurvedAnimation(parent: animation, curve: FlickTokens.curveIn, reverseCurve: FlickTokens.curveOut)), child: child),
  )).whenComplete(() { if (focus?.context != null) focus!.requestFocus(); });
}
