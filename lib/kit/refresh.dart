import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../theme.dart';
import '../widgets.dart' show Skeleton;
import 'focus.dart';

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

  Future<void> _refresh() async {
    setState(() => _error = null);
    try {
      await widget.onRefresh();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not refresh. Pull down to try again.');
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
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: FlickText.body)),
      Expanded(key: const ValueKey('refresh-content'), child: Stack(children: [
        Positioned.fill(child: ScrollConfiguration(behavior: const _RefreshScrollBehavior(),
          child: RefreshIndicator.noSpinner(
            key: _indicator,
            onRefresh: _refresh,
            onStatusChange: (status) { if (mounted) setState(() => _status = status); },
            child: child,
          ))),
        if (_status == RefreshIndicatorStatus.drag || _status == RefreshIndicatorStatus.armed ||
            _status == RefreshIndicatorStatus.refresh || _status == RefreshIndicatorStatus.snap)
          Positioned(top: FlickTokens.railGap, left: FlickTokens.pageGutter, right: FlickTokens.pageGutter,
            child: IgnorePointer(child: Column(mainAxisSize: MainAxisSize.min, children: [
              ExcludeSemantics(child: Container(
                width: FlickTokens.minTouchTarget, height: FlickTokens.minTouchTarget,
                decoration: BoxDecoration(color: FlickTokens.surface2, shape: BoxShape.circle,
                  border: Border.all(color: FlickTokens.outline)),
                child: const Icon(Icons.refresh, color: FlickTokens.textPrimary),
              )),
              widget.feedback ?? Semantics(liveRegion: true, label: 'Refreshing',
                child: const ExcludeSemantics(child: Skeleton(height: 4))),
            ]))),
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
