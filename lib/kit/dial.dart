import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'focus.dart';

const dialStopDegrees = 24.0;

const _radius = 300.0;
const _labelRadius = 270.0;
const _centreY = 306.0;
const _stripHeight = 84.0;
const _labelWidth = 108.0;
const _stopRadians = dialStopDegrees * math.pi / 180;

/// How much of the screen's foot the round dial covers. Panels pad their ends by it, since rows pass behind its curve.
const dialStripHeight = _stripHeight;

/// The dial falls back to flat tabs on TV, with TalkBack, when short or narrow, and above 1.6× text.
bool dialIsFlat(BuildContext context, double width) =>
    context.tv ||
    MediaQuery.accessibleNavigationOf(context) ||
    MediaQuery.sizeOf(context).height < 480 ||
    width < 360 ||
    MediaQuery.textScalerOf(context).scale(1) > 1.6;

/// A major tick marks a stop; the rim's other multiples of 24° have none to mark.
bool dialMajorTick(int tick, int stops) => tick % 12 == 0 && tick >= 0 && tick ~/ 12 < stops;

Offset dialLabelCentre(int index, double page, double width) {
  final angle = (index - page) * _stopRadians;
  return Offset(
    width / 2 + _labelRadius * math.sin(angle),
    _centreY - _labelRadius * math.cos(angle),
  );
}

class SettingsDial extends StatefulWidget {
  const SettingsDial({required this.controller, required this.labels, super.key});

  final PageController controller;
  final List<String> labels;

  @override
  State<SettingsDial> createState() => _SettingsDialState();
}

class _SettingsDialState extends State<SettingsDial> {
  Drag? _drag;
  double _dragScale = 1;

  double get _page => widget.controller.hasClients
      ? widget.controller.page ?? widget.controller.initialPage.toDouble()
      : widget.controller.initialPage.toDouble();

  void _select(int index) {
    if (!widget.controller.hasClients || _page == index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.controller.jumpToPage(index);
    } else {
      widget.controller.animateToPage(
        index,
        duration: FlickTokens.sheetDuration,
        curve: FlickTokens.curveIn,
      );
    }
  }

  void _start(DragStartDetails details) {
    _cancel();
    if (!widget.controller.hasClients) return;
    final position = widget.controller.position;
    if (!position.hasViewportDimension || position.viewportDimension <= 0) return;

    // Give ScrollPosition panel-sized movement while the finger follows the rim.
    _dragScale = position.viewportDimension * widget.controller.viewportFraction /
        (_radius * _stopRadians);
    _drag = position.drag(details, () => _drag = null);
  }

  void _update(DragUpdateDetails details) {
    final delta = details.delta.dx * _dragScale;
    _drag?.update(DragUpdateDetails(
      sourceTimeStamp: details.sourceTimeStamp,
      globalPosition: details.globalPosition,
      localPosition: details.localPosition,
      delta: Offset(delta, 0),
      primaryDelta: delta,
    ));
  }

  void _end(DragEndDetails details) {
    final drag = _drag;
    _drag = null;
    final velocity = (details.primaryVelocity ?? details.velocity.pixelsPerSecond.dx) * _dragScale;
    drag?.end(DragEndDetails(
      velocity: Velocity(pixelsPerSecond: Offset(velocity, 0)),
      primaryVelocity: velocity,
    ));
  }

  void _cancel() {
    final drag = _drag;
    _drag = null;
    drag?.cancel();
  }

  @override
  void didUpdateWidget(SettingsDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) _cancel();
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (dialIsFlat(context, width)) {
            // Flat drops the GestureDetector, and its cancel callback with it, so a drag in progress is ended here.
            if (_drag != null) WidgetsBinding.instance.addPostFrameCallback((_) => _cancel());
            return AnimatedBuilder(
              animation: widget.controller,
              builder: (context, _) => SettingsStops(
                labels: widget.labels,
                selected: _page.round(),
                onSelect: _select,
              ),
            );
          }

          // Clipped to the rim, which also limits touches to it: above the curve they reach the rows behind.
          return ClipPath(
            clipper: const _RimClip(),
            child: SizedBox(
              height: _stripHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onHorizontalDragStart: _start,
                onHorizontalDragUpdate: _update,
                onHorizontalDragEnd: _end,
                onHorizontalDragCancel: _cancel,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(painter: _DialRim(widget.controller, widget.labels.length)),
                    AnimatedBuilder(
                      animation: widget.controller,
                      builder: (context, _) {
                        final page = _page;
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            for (var i = 0; i < widget.labels.length; i++)
                              Positioned(
                                left: dialLabelCentre(i, page, width).dx - _labelWidth / 2,
                                top: dialLabelCentre(i, page, width).dy -
                                    FlickTokens.minTouchTarget / 2,
                                width: _labelWidth,
                                height: FlickTokens.minTouchTarget,
                                // Switch Access and Voice Access keep the dial, so its labels stay
                                // reachable. Beyond 1.5 stops a label is clipped off the strip.
                                child: ExcludeSemantics(
                                  excluding: (i - page).abs() > 1.5,
                                  child: Semantics(
                                    container: true,
                                    button: true,
                                    selected: i == page.round(),
                                    label: '${widget.labels[i]}, tab ${i + 1} of ${widget.labels.length}',
                                    onTap: () => _select(i),
                                    excludeSemantics: true,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      excludeFromSemantics: true,
                                      onTap: () => _select(i),
                                      child: Center(
                                        child: Text(
                                          widget.labels[i],
                                          textAlign: TextAlign.center,
                                          style: FlickText.button.copyWith(
                                            color: Color.lerp(
                                              FlickTokens.textPrimary,
                                              FlickTokens.textSecondary,
                                              (i - page).abs().clamp(0.0, 1.0),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: _DialSlash(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

class _DialRim extends CustomPainter {
  _DialRim(this.controller, this.stops) : super(repaint: controller);

  final PageController controller;
  final int stops;

  @override
  void paint(Canvas canvas, Size size) {
    final page = controller.hasClients
        ? controller.page ?? controller.initialPage.toDouble()
        : controller.initialPage.toDouble();
    final centre = Offset(size.width / 2, _centreY);
    final outline = Paint()
      ..color = FlickTokens.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // No background above the curve: the rows show there as they pass behind the dial.
    canvas.drawCircle(centre, _radius, Paint()..color = FlickTokens.surface1);
    canvas.drawCircle(centre, _radius, outline);

    for (var tick = -90; tick < 90; tick++) {
      final angle = tick * 2 * math.pi / 180 - page * _stopRadians;
      final major = dialMajorTick(tick, stops);
      final inward = major ? 8.0 : 4.0;
      final direction = Offset(math.sin(angle), -math.cos(angle));
      outline.strokeWidth = major ? 2 : 1;
      canvas.drawLine(
        centre + direction * _radius,
        centre + direction * (_radius - inward),
        outline,
      );
    }

    outline.strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      outline,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialRim oldDelegate) => oldDelegate.controller != controller || oldDelegate.stops != stops;
}

/// The strip within the rim's circle. Its 1 dp outline sits on the circle's edge, so the clip leaves it whole.
class _RimClip extends CustomClipper<Path> {
  const _RimClip();

  @override
  Path getClip(Size size) => Path.combine(PathOperation.intersect,
      Path()..addRect(Offset.zero & size),
      Path()..addOval(Rect.fromCircle(center: Offset(size.width / 2, _centreY), radius: _radius + 1)));

  @override
  bool shouldReclip(_RimClip oldClipper) => false;
}

class SettingsStops extends StatelessWidget {
  const SettingsStops({required this.labels, required this.selected, required this.onSelect, this.focusNodes, super.key});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  /// One per label, for a caller that sends focus to a tab; otherwise each tab owns its node.
  final List<FocusNode>? focusNodes;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    const tvPadding = EdgeInsets.all(FlickTv.gridPad);
    return LayoutBuilder(
      builder: (context, constraints) => DecoratedBox(
        decoration: const BoxDecoration(
          color: FlickTokens.background,
          border: Border(bottom: BorderSide(color: FlickTokens.outline)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: tv ? tvPadding : EdgeInsets.zero,
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                _SettingsStop(
                  label: labels[i],
                  index: i,
                  selected: selected == i,
                  count: labels.length,
                  minWidth: (constraints.maxWidth - (tv ? tvPadding.horizontal : 0)) / labels.length,
                  focusNode: focusNodes?[i],
                  onSelect: () => onSelect(i),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsStop extends StatefulWidget {
  const _SettingsStop({
    required this.label,
    required this.index,
    required this.count,
    required this.selected,
    required this.minWidth,
    required this.onSelect,
    this.focusNode,
  });

  final String label;
  final int index;
  final int count;
  final bool selected;
  final double minWidth;
  final VoidCallback onSelect;
  final FocusNode? focusNode;

  @override
  State<_SettingsStop> createState() => _SettingsStopState();
}

class _SettingsStopState extends State<_SettingsStop> {
  FocusNode? _own;

  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode(debugLabel: 'Settings tab'));

  @override
  void initState() {
    super.initState();
    _node.addListener(_focused);
    _revealIfSelected();
  }

  @override
  void didUpdateWidget(_SettingsStop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.selected) _revealIfSelected();
  }

  /// A swipe or TalkBack can select a tab that is scrolled out of view, with no input focus to reveal it.
  /// On TV, selection only follows focus, which has its own reveal.
  void _revealIfSelected() {
    if (!widget.selected || context.tv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal();
    });
  }

  void _reveal() {
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : FlickTokens.sheetDuration,
      curve: FlickTokens.curveIn,
    );
  }

  void _focused() {
    if (!_node.hasFocus) return;
    if (context.tv && !widget.selected) widget.onSelect();
    // Reveal after selection has rebuilt, keeping the focus ring inside the viewport.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_node.hasFocus) return;
      if (context.tv) {
        tvReveal(_node);
      } else {
        _reveal();
      }
    });
  }

  @override
  void dispose() {
    _node.removeListener(_focused);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: widget.minWidth,
        minHeight: FlickTokens.minTouchTarget,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FlickTokens.railGap,
          FlickTokens.railGap,
          FlickTokens.railGap,
          FlickTokens.grid,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              style: (tv ? FlickTv.body : FlickText.button).copyWith(
                color: widget.selected ? FlickTokens.textPrimary : FlickTokens.textSecondary,
              ),
            ),
            const SizedBox(height: FlickTokens.grid),
            SizedBox(
              height: tv
                  ? MediaQuery.textScalerOf(context).scale(FlickTv.slashHeight)
                  : 12,
              child: widget.selected
                  ? (tv ? const SlashMarker() : const _DialSlash())
                  : null,
            ),
          ],
        ),
      ),
    );

    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      label: '${widget.label}, tab ${widget.index + 1} of ${widget.count}',
      onTap: widget.onSelect,
      excludeSemantics: true,
      child: tv
          ? FocusFrame.button(
              focusNode: _node,
              onActivate: widget.onSelect,
              child: content,
            )
          : Material(
              type: MaterialType.transparency,
              child: InkWell( // stock:allow poster/row ripple, follow-up
                focusNode: _node,
                onTap: widget.onSelect,
                excludeFromSemantics: true,
                child: content,
              ),
            ),
    );
  }
}

class _DialSlash extends StatelessWidget {
  const _DialSlash();

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(3 + 12 * math.tan(FlickTv.slashLean * math.pi / 180), 12),
        painter: const _DialSlashPainter(),
      );
}

class _DialSlashPainter extends CustomPainter {
  const _DialSlashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final lean = size.width - 3;
    canvas.drawPath(
      Path()..addPolygon([
        Offset(0, size.height),
        Offset(3, size.height),
        Offset(size.width, 0),
        Offset(lean, 0),
      ], true),
      Paint()..color = FlickTokens.accent,
    );
  }

  @override
  bool shouldRepaint(_DialSlashPainter oldDelegate) => false;
}
