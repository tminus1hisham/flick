import 'dart:io' show SocketException;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import 'package:http/http.dart' show ClientException;

import '../theme.dart';
import '../widgets.dart' show Skeleton;
import 'focus.dart';
import 'notice.dart';

/// Visible pull feedback shares page loading scenes and supports reduced motion.
class FlickRefresh extends StatefulWidget {
  const FlickRefresh({required this.onRefresh, required this.child, this.scrollable = true, this.feedback, super.key});
  final Future<void> Function() onRefresh;
  final Widget child;
  final bool scrollable;
  final Widget? feedback;

  @override
  State<FlickRefresh> createState() => _FlickRefreshState();
}

class _FlickRefreshState extends State<FlickRefresh> {
  final _indicator = GlobalKey<RefreshIndicatorState>();
  RefreshIndicatorStatus? _status;
  String? _error;
  Future<void>? _refreshing;
  double _pull = 0;
  bool _offline = false;

  Future<void> _refresh() => _refreshing ??= _runRefresh().whenComplete(() => _refreshing = null);

  Future<void> _runRefresh() async {
    setState(() => _error = null);
    try {
      await widget.onRefresh();
    } catch (e) {
      if (mounted) setState(() { _offline = e is SocketException || e is ClientException; _error = "Couldn't refresh. Pull down to try again."; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (context.tv) return widget.child;
    final child = widget.scrollable ? widget.child : CustomScrollView(slivers: [
      SliverFillRemaining(hasScrollBody: false, child: widget.child),
    ]);
    return Semantics(container: true, explicitChildNodes: true,
      customSemanticsActions: {const CustomSemanticsAction(label: 'Refresh'): () { _indicator.currentState?.show(); }},
      child: Column(children: [
      if (_error != null) FlickNotice(layout: NoticeLayout.inline, glyph: _offline ? LedgerGlyph.offline : LedgerGlyph.source, sentence: _error!),
      Expanded(key: const ValueKey('refresh-content'), child: Stack(children: [
        Positioned.fill(child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 && notification.metrics.axis == Axis.vertical &&
                notification.metrics.extentBefore == 0 && _refreshing == null) {
              final delta = switch (notification) {
                OverscrollNotification(:final dragDetails) => dragDetails?.delta.dy,
                ScrollUpdateNotification(:final dragDetails) => dragDetails?.delta.dy,
                _ => null,
              };
              if (delta != null) { setState(() => _pull = (_pull + delta).clamp(0, 150)); }
            }
            return false;
          },
          child: ScrollConfiguration(behavior: const _RefreshScrollBehavior(),
          child: RefreshIndicator.noSpinner(
            key: _indicator,
            onRefresh: _refresh,
            onStatusChange: (status) { if (mounted) { setState(() {
              _status = status;
              if (status == null) _pull = 0;
            }); } },
            child: child,
          )))),
        Positioned(top: FlickTokens.railGap, left: FlickTokens.pageGutter, right: FlickTokens.pageGutter,
          child: IgnorePointer(child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration,
            child: _status == null || _status == RefreshIndicatorStatus.canceled || _status == RefreshIndicatorStatus.done
              ? const SizedBox.shrink() : Transform.translate(
              offset: Offset(0, _status == RefreshIndicatorStatus.drag ? -FlickTokens.minTouchTarget * (1 - _pull / 150) : 0),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              ExcludeSemantics(child: Container(
                width: FlickTokens.minTouchTarget, height: FlickTokens.minTouchTarget,
                decoration: BoxDecoration(color: FlickTokens.surface2, shape: BoxShape.circle,
                  border: Border.all(color: FlickTokens.outline)),
                child: const Icon(Icons.refresh, color: FlickTokens.textPrimary),
              )),
              widget.feedback ?? Semantics(liveRegion: true, label: 'Refreshing',
                child: const ExcludeSemantics(child: Skeleton(height: 4))),
            ])),
          ))),
      ])),
    ]));
  }
}

class _RefreshScrollBehavior extends MaterialScrollBehavior {
  const _RefreshScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
    AlwaysScrollableScrollPhysics(parent: super.getScrollPhysics(context));
}
