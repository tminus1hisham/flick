import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'pressable.dart';

/// The six marks used in a notice gutter.
enum LedgerGlyph { search, source, offline, noStreams, empty, playback, local }

/// A bordered block or a ruled recovery row.
enum NoticeLayout { block, inline }

/// A shared ledger mark, excluded from spoken content.
class LedgerGlyphIcon extends StatelessWidget {
  const LedgerGlyphIcon(this.glyph, {this.size, super.key}) : assert(size == null || size > 0);

  final LedgerGlyph glyph;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final extent = size ?? (tvTarget(context) ? 32.0 : 24.0);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: extent,
        child: CustomPaint(painter: _LedgerGlyphPainter(glyph)),
      ),
    );
  }
}

class _LedgerGlyphPainter extends CustomPainter {
  const _LedgerGlyphPainter(this.glyph);

  final LedgerGlyph glyph;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 24;
    if (scale <= 0) return;

    canvas.save();
    canvas.translate((size.width - 24 * scale) / 2, (size.height - 24 * scale) / 2);
    canvas.scale(scale);
    final pen = Paint()
      ..color = FlickTokens.textSecondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;

    switch (glyph) {
      case LedgerGlyph.search:
        canvas.drawRect(const Rect.fromLTRB(3, 3, 16, 16), pen);
        canvas.drawPath(
          Path()
            ..moveTo(16, 16)
            ..lineTo(20, 16)
            ..lineTo(20, 21),
          pen,
        );
      case LedgerGlyph.source:
        canvas.drawRect(const Rect.fromLTRB(3, 4, 21, 10), pen);
        canvas.drawPath(
          Path()
            ..moveTo(9, 20)
            ..lineTo(3, 20)
            ..lineTo(3, 14)
            ..lineTo(21, 14)
            ..lineTo(21, 20)
            ..lineTo(15, 20),
          pen,
        );
        canvas.drawLine(const Offset(6, 7), const Offset(8, 7), pen);
        canvas.drawLine(const Offset(6, 17), const Offset(8, 17), pen);
      case LedgerGlyph.offline:
        // The right pair is knocked out of line (the reel's displaced-rim grammar): a broken link, not a broadcast.
        for (final radius in <double>[6, 10]) {
          canvas.drawArc(Rect.fromCircle(center: const Offset(12, 12), radius: radius), math.pi * 0.75, math.pi * 0.5,
              false, pen);
          canvas.drawArc(Rect.fromCircle(center: const Offset(15, 15), radius: radius), -math.pi * 0.25, math.pi * 0.5,
              false, pen);
        }
      case LedgerGlyph.noStreams:
        canvas.drawRect(const Rect.fromLTRB(3, 5, 21, 8), pen);
        canvas.drawRect(const Rect.fromLTRB(3, 16, 21, 19), pen);
        for (final x in <double>[7.5, 12, 16.5]) {
          canvas.drawLine(Offset(x, 5), Offset(x, 8), pen);
          canvas.drawLine(Offset(x, 16), Offset(x, 19), pen);
        }
      case LedgerGlyph.empty:
        // An empty 16:9 film frame: perforation rails inside the frame, nothing outside it (never a chip or a box).
        canvas.drawRect(const Rect.fromLTRB(3, 6, 21, 18), pen);
        // Hollow 3×2 holes at a 1 dp stroke, like SprocketMark's, so they never fill in at 24 dp.
        final thin = Paint()
          ..color = pen.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 / scale;
        for (final x in <double>[6.5, 11, 15.5]) {
          canvas.drawRect(Rect.fromLTWH(x - 0.5, 8, 3, 2), thin);
          canvas.drawRect(Rect.fromLTWH(x - 0.5, 14, 3, 2), thin);
        }
      case LedgerGlyph.playback:
        canvas.drawArc(
          const Rect.fromLTRB(4, 4, 20, 20),
          math.pi * 0.15,
          math.pi * 1.45,
          false,
          pen,
        );
        // The detached upper-right rim sits outward from the reel.
        canvas.drawArc(
          const Rect.fromLTRB(6, 2, 22, 18),
          math.pi * 1.65,
          math.pi * 0.4,
          false,
          pen,
        );
        canvas.drawCircle(const Offset(12, 12), 1.5, pen);
        canvas.drawCircle(const Offset(8, 9), 1.5, pen);
        canvas.drawCircle(const Offset(9, 16), 1.5, pen);
        canvas.drawCircle(const Offset(16, 14), 1.5, pen);
      case LedgerGlyph.local:
        canvas.drawPath(
          Path()
            ..moveTo(14, 3)
            ..lineTo(4, 3)
            ..lineTo(4, 21)
            ..lineTo(19, 21)
            ..lineTo(19, 9),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(17, 2)
            ..lineTo(21, 2)
            ..lineTo(21, 6),
          pen,
        );
        for (final y in <double>[10, 14, 18]) {
          canvas.drawLine(Offset(8, y), Offset(15, y), pen);
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LedgerGlyphPainter oldDelegate) => oldDelegate.glyph != glyph;
}

/// Recovery copy and caller-selected actions in a stable ledger column.
class FlickNotice extends StatefulWidget {
  const FlickNotice({
    required this.sentence,
    this.cause,
    this.glyph,
    this.resultCount,
    this.actions = const <FlickButton>[],
    this.layout = NoticeLayout.block,
    this.live = true,
    this.quiet = false,
    super.key,
  }) : assert(!quiet || layout == NoticeLayout.inline, 'quiet is for inline notices only.'),
       assert((glyph != null) != (resultCount != null), 'Provide exactly one of glyph or resultCount.'),
       assert(resultCount == null || (resultCount >= 0 && resultCount <= 99));

  final String sentence;
  final String? cause;
  final LedgerGlyph? glyph;
  final int? resultCount;
  final List<FlickButton> actions;
  final NoticeLayout layout;
  final bool live;

  /// A lighter inline row: secondary body sentence, 56 dp minimum.
  final bool quiet;

  @override
  State<FlickNotice> createState() => _FlickNoticeState();
}

class _FlickNoticeState extends State<FlickNotice> with SingleTickerProviderStateMixin {
  late final AnimationController _enter;
  final _firstActionHost = FocusNode(
    debugLabel: 'Notice first action',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    assert(widget.layout != NoticeLayout.block || widget.actions.isEmpty || widget.actions.first.kind == FlickButtonKind.primary,
        'A block notice first action must be primary (design/stock-spec.md §2), found ${widget.actions.first.kind}.');
    _enter = AnimationController(vsync: this, duration: FlickTokens.artworkFadeDuration)..forward();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusFirstAction());
  }

  void _focusFirstAction() {
    if (!mounted || !tvTarget(context) || widget.actions.isEmpty) return;
    final current = FocusManager.instance.primaryFocus;
    if (current != null && current.context?.mounted == true) return;

    for (final node in _firstActionHost.traversalDescendants) {
      if (node is! FocusScopeNode && node.canRequestFocus && node.context?.mounted == true) {
        node.requestFocus();
        return;
      }
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _firstActionHost.dispose();
    super.dispose();
  }

  TextStyle _metadataStyle(bool tv) {
    final metadata = tv ? FlickTv.meta : FlickText.metadata;
    return metadata.copyWith(
      fontFamily: monoStyle.fontFamily,
      fontFamilyFallback: monoStyle.fontFamilyFallback,
      fontFeatures: monoStyle.fontFeatures,
      color: FlickTokens.textSecondary,
    );
  }

  double _textWidth(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// One width for every state of a block, so count ↔ glyph never moves the column. Inline rows never show a
  /// count, so they keep the narrow glyph gutter and leave the width to the sentence.
  double _gutterWidth(BuildContext context, bool tv) => <double>[
        tv ? FlickTokens.ledgerGutterTv : FlickTokens.ledgerGutter,
        tv ? 32.0 : 24.0,
        if (widget.layout == NoticeLayout.block || widget.resultCount != null) ...[
          _textWidth(context, '00', monoStyle.copyWith(fontSize: 20)) + FlickTokens.grid * 2,
          _textWidth(context, 'results', _metadataStyle(tv)) + FlickTokens.grid * 2,
        ],
      ].reduce(math.max);

  Widget _gutter(BuildContext context, bool tv, double width) {
    final glyphSize = tv ? 32.0 : 24.0;
    final countStyle = monoStyle.copyWith(fontSize: 20, color: FlickTokens.textSecondary);
    final metadataStyle = _metadataStyle(tv);

    return SizedBox(
      width: width,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: widget.glyph != null
            ? LedgerGlyphIcon(widget.glyph!, size: glyphSize)
            : ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.resultCount!.toString().padLeft(2, '0'), style: countStyle),
                    Text('results', style: metadataStyle),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _copy(bool tv) {
    final hasRetry = widget.actions.any((action) => action.label == 'Retry');
    String said(String s) => s.endsWith('.') || s.endsWith('…') ? s : '$s.';
    final label = [said(widget.sentence), if (widget.cause != null) said(widget.cause!), if (hasRetry) 'Retry available.']
        .join(' ');
    final sentenceStyle = widget.quiet
        ? (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary)
        : (tv ? FlickTv.body.copyWith(fontWeight: FontWeight.w600) : FlickText.cardTitle)
            .copyWith(color: FlickTokens.textPrimary);
    final causeStyle = (tv ? FlickTv.meta : FlickText.body).copyWith(color: FlickTokens.textSecondary);

    return Semantics(
      liveRegion: widget.live,
      container: true,
      label: label,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.sentence, style: sentenceStyle),
          if (widget.cause != null) Text(widget.cause!, style: causeStyle),
        ],
      ),
    );
  }

  Widget _action(int index, bool tv) {
    Widget action = ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: tv ? 120 : 88,
        minHeight: tv ? 64 : FlickTokens.minTouchTarget,
      ),
      child: widget.actions[index],
    );
    if (index == 0) {
      action = Focus(focusNode: _firstActionHost, includeSemantics: false, child: action);
    }
    return action;
  }

  Widget _actions(bool tv) {
    // 12 apart: the 6 dp focus plate (and the TV lift) never touches a neighbour.
    return Wrap(
      alignment: WrapAlignment.start,
      spacing: 12,
      runSpacing: 12,
      children: [
        for (var index = 0; index < widget.actions.length; index++) _action(index, tv),
      ],
    );
  }

  Widget _ledger(BuildContext context, bool tv, double width) {
    final inline = widget.layout == NoticeLayout.inline;
    final gutter = _gutterWidth(context, tv);
    // A lone action trails the sentence only while it takes at most 40% of the room beside the gutter; a long label
    // (or large text) drops under the sentence like a block's actions instead of overflowing the row.
    final trailing = inline &&
        widget.actions.length == 1 &&
        math.max(
              tv ? 120.0 : 88.0,
              _textWidth(
                    context,
                    widget.actions[0].label,
                    (tv ? FlickTv.body.copyWith(fontWeight: FontWeight.w700) : FlickText.button),
                  ) +
                  FlickTokens.grid * 8,
            ) <=
            (width - gutter - 21) * 0.4;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _copy(tv),
        if (!trailing && widget.actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          _actions(tv),
        ],
      ],
    );

    // The rule is painted across the row's full height: IntrinsicHeight under-measured wrapped text at 1.3×.
    return CustomPaint(
      painter: _GutterRule(gutter),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gutter(context, tv, gutter),
          const SizedBox(width: 13),
          Expanded(child: column),
          if (trailing) ...[
            const SizedBox(width: 8),
            Align(
              alignment: Alignment.topLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: _action(0, tv),
            ),
          ],
        ],
      ),
    );
  }

  // An inline notice's content (sentence and trailing action) stops at 600, the block width; its rule runs the full row.
  Widget _capped(Widget child) => Align(
        alignment: AlignmentDirectional.topStart,
        heightFactor: 1,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600), child: child),
      );

  @override
  Widget build(BuildContext context) {
    final tv = tvTarget(context);
    final inline = widget.layout == NoticeLayout.inline;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final border = BorderSide(color: FlickTokens.outline, width: 1);
    Widget content = Container(
      constraints: inline ? BoxConstraints(minHeight: widget.quiet ? 56 : 80) : null,
      decoration: BoxDecoration(
        color: inline ? null : FlickTokens.background,
        // Inline rows rule below only, so stacked rows share one 1 dp rule instead of doubling it.
        border: inline ? Border(bottom: border) : Border.fromBorderSide(border),
        borderRadius: inline ? null : BorderRadius.circular(FlickTokens.ledgerRadius),
      ),
      padding: inline ? const EdgeInsets.all(12) : const EdgeInsets.all(16),
      // Only an inline notice with one action needs its width (trail or stack). Everything else skips LayoutBuilder,
      // which can't report intrinsic sizes (a block inside SliverFillRemaining asks for them).
      child: inline ? _capped(widget.actions.length == 1
          ? LayoutBuilder(builder: (context, box) => _ledger(context, tv, box.maxWidth))
          : _ledger(context, tv, double.infinity)) : _ledger(context, tv, double.infinity),
    );
    if (!inline) {
      // A block is one sentence and its actions: capped at 600 (the failure block's width), left-aligned. The Align
      // loosens a host's tight width (ListView, Column stretch) so the cap takes effect.
      content = Align(
        alignment: AlignmentDirectional.topStart,
        heightFactor: 1,
        // Blocks keep one width (the host's, up to 600) rather than hugging short content: ragged widths break the
        // ledger's column, and IntrinsicWidth would also force actions onto separate lines (critic round 3, nit 2).
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600), child: content),
      );
    }

    return AnimatedBuilder(
      animation: _enter,
      child: content,
      builder: (context, child) {
        // Hosted by a NoticeSwitcher, the switcher's crossfade is the only entrance.
        if (_SwitcherScope.of(context)) return child!;
        final progress = FlickTokens.curveEmphasis.transform(_enter.value);
        return Opacity(
          opacity: progress,
          child: Transform.translate(
            offset: Offset(0, reducedMotion ? 0 : 8 * (1 - progress)),
            child: child,
          ),
        );
      },
    );
  }
}

class _SwitcherScope extends InheritedWidget {
  const _SwitcherScope({required super.child});

  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<_SwitcherScope>() != null;

  @override
  bool updateShouldNotify(_SwitcherScope oldWidget) => false;
}

class _GutterRule extends CustomPainter {
  const _GutterRule(this.x);

  final double x;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), Paint()..color = FlickTokens.outline);

  @override
  bool shouldRepaint(_GutterRule oldDelegate) => oldDelegate.x != x;
}

/// Crossfades a host slot while retaining outgoing content bounds.
class NoticeSwitcher extends StatelessWidget {
  const NoticeSwitcher({required this.stateKey, required this.child, super.key});

  final Object stateKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: FlickTokens.artworkFadeDuration,
      reverseDuration: FlickTokens.noticeExit,
      switchInCurve: FlickTokens.curveEmphasis,
      switchOutCurve: FlickTokens.curveEmphasis.flipped,
      transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topLeft,
        clipBehavior: Clip.hardEdge,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(key: ValueKey<Object>(stateKey), child: _SwitcherScope(child: child)),
    );
  }
}
