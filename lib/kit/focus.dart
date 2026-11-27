import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state.dart';
import '../theme.dart';

extension FlickTvContext on BuildContext {
  /// Android TV: D-pad focus and the 10-foot layout ([FlickTv]).
  bool get tv => device.tv;
}

/// The keys a remote or keyboard activates with.
const _activateKeys = [
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
  LogicalKeyboardKey.space,
];

/// Escape on Windows: Back, through the same PopScopes as a remote's Back (Android sends that as popRoute).
class BackIntent extends Intent {
  const BackIntent();
}

/// Windows scrolls like Android TV: no desktop scrollbars and the same stretch at the ends.
/// A mouse drags rows and the carousel as touch swipes them.
class DesktopScroll extends MaterialScrollBehavior {
  const DesktopScroll();
  @override
  TargetPlatform getPlatform(BuildContext context) => TargetPlatform.android;
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

/// How much a Windows window enlarges the TV layout: every Android TV lays out at 960 × 540
/// (1080p at density 2, 4K at 4), so the window keeps at least that and scales up past it.
double tvScale(Size window) => math.max(1, math.min(window.width / 960, window.height / 540));

/// Draws [child] at TV proportions in any window size, so Windows matches Android TV.
class TvScale extends StatelessWidget {
  const TvScale({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final scale = tvScale(media.size), size = media.size / scale;
    // Always wrapped, even at 1, so resizing never rebuilds the app below.
    return FittedBox(fit: BoxFit.fill, alignment: Alignment.topLeft, child: SizedBox.fromSize(size: size,
      child: MediaQuery(data: media.copyWith(size: size, devicePixelRatio: media.devicePixelRatio * scale,
        padding: media.padding / scale, viewPadding: media.viewPadding / scale, viewInsets: media.viewInsets / scale),
        child: child)));
  }
}

/// F11 on Windows: the window in and out of fullscreen.
class FullscreenIntent extends Intent {
  const FullscreenIntent();
}

bool get _windows => defaultTargetPlatform == TargetPlatform.windows;

/// `MaterialApp.shortcuts` on TV: the defaults, but a held activation key activates once. Arrows still repeat.
Map<ShortcutActivator, Intent> get tvShortcuts => {
      for (final e in WidgetsApp.defaultShortcuts.entries)
        if (!(e.key.triggers?.any((k) => _activateKeys.contains(k) || (_windows && k == LogicalKeyboardKey.escape)) ??
            false))
          e.key: e.value,
      for (final key in _activateKeys) SingleActivator(key, includeRepeats: false): const ActivateIntent(),
      if (_windows) ...{
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): const BackIntent(),
        const SingleActivator(LogicalKeyboardKey.f11, includeRepeats: false): const FullscreenIntent(),
      },
    };

/// The focus ring: a [FlickTv.ringWidth] stroke outside the painted box, past a [FlickTv.ringGap] gap the
/// background shows through. Use as a foreground painter; it has no animation.
class FocusRing extends CustomPainter {
  const FocusRing({this.radius = FlickTokens.artworkRadius, this.inset = 0});

  /// The corner radius of the box it surrounds.
  final double radius;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = FlickTv.ringGap, width = FlickTv.ringWidth;
    final box = (Offset.zero & size).deflate(inset);
    canvas.drawDRRect(
      RRect.fromRectAndRadius(box.inflate(gap + width), Radius.circular(radius + gap + width)),
      RRect.fromRectAndRadius(box.inflate(gap), Radius.circular(radius + gap)),
      Paint()..color = FlickTokens.textPrimary,
    );
  }

  @override
  bool shouldRepaint(FocusRing oldDelegate) => oldDelegate.radius != radius || oldDelegate.inset != inset;
}

/// Quiet feedback painted over controls so opaque button surfaces cannot hide it.
class FocusTint extends CustomPainter {
  const FocusTint({this.radius = FlickTokens.controlRadius, this.tint});

  final double radius;

  /// Override for light surfaces; otherwise uses the standard focus fill.
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
    Paint()..color = tint ?? FlickTokens.focusFill);
  @override
  bool shouldRepaint(FocusTint oldDelegate) => oldDelegate.radius != radius || oldDelegate.tint != tint;
}

class _FocusPlate extends CustomPainter {
  const _FocusPlate(this.radius);
  static const _outset = 6.0;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius((Offset.zero & size).inflate(_outset), Radius.circular(radius + _outset)),
    Paint()..color = FlickTokens.surface2);
  @override
  bool shouldRepaint(_FocusPlate oldDelegate) => oldDelegate.radius != radius;
}

/// The single focus owner for a TV control: one focus node, Select / Enter → [onActivate], and the
/// quiet feedback while focused; title artwork and episodes opt into [FocusRing].
///
/// An `InkWell` or Material button inside must not take focus itself: give it `canRequestFocus: false`
/// (wrap Material buttons in `ExcludeFocus`), or use [FocusFrame.button].
class FocusFrame extends StatefulWidget {
  const FocusFrame({
    required this.child,
    this.onActivate,
    this.radius = FlickTokens.artworkRadius,
    this.tint,
    this.plate = false,
    this.lift = false,
    this.outline = false,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
    super.key,
  }) : compact = false, iconOnly = false, _button = false;

  /// [child] with an ink press for touch; focus and the remote go through the frame.
  FocusFrame.button({
    required Widget child,
    required this.onActivate,
    this.radius = FlickTokens.controlRadius,
    this.tint,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
    this.compact = true,
    this.plate = false,
    this.outline = false,
    this.iconOnly = false,
    super.key,
  })  : lift = false, _button = true,
        child = Material(
          type: MaterialType.transparency,
          child: InkWell(
            canRequestFocus: false,
            excludeFromSemantics: true,
            borderRadius: BorderRadius.circular(radius),
            overlayColor: device.desktop || iconOnly ? const WidgetStatePropertyAll(Colors.transparent) : null,
            onTap: onActivate,
            child: device.desktop && compact ? IconTheme.merge(data: const IconThemeData(size: 20), child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: FlickTokens.minTouchTarget, minHeight: FlickTokens.minTouchTarget),
              child: child)) : child,
          ),
        );

  final Widget child;
  final VoidCallback? onActivate;
  final double radius;

  /// Optional focus/hover fill for light controls.
  final Color? tint;

  /// Filled buttons: a surface2 plate 6 dp around the control while focused or hovered, because an 8% tint over
  /// accent or lilac is nearly invisible and Windows has no lift.
  final bool plate;

  /// Posters and cards only: scale 1.03 with a soft shadow while focused. Never with reduced motion.
  final bool lift;

  /// White outlines are reserved for title cards and episode rows.
  final bool outline;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? semanticLabel;
  final bool compact;
  final bool iconOnly;
  final bool _button;

  @override
  State<FocusFrame> createState() => _FocusFrameState();
}

class _FocusFrameState extends State<FocusFrame> {
  FocusNode? _own;
  bool _ring = false;

  /// Icon actions grow on hover; keyboard and remote focus use quiet feedback.
  bool _hover = false;

  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode(debugLabel: 'FocusFrame'));

  // Read from the node itself, not FocusableActionDetector.onShowFocusHighlight: the detector keeps its own
  // focused flag, which goes stale when a reused frame is handed another node.
  bool get _showRing => _node.hasFocus && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  void _changed([Object? _]) {
    if (mounted && _showRing != _ring) setState(() => _ring = _showRing);
  }

  @override
  void initState() {
    super.initState();
    _node.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_changed);
    _ring = _showRing;
  }

  @override
  void didUpdateWidget(FocusFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.focusNode ?? _own;
    if (old != _node) {
      old?.removeListener(_changed);
      _node.addListener(_changed);
      // A frame re-pointed at another node shows that node's state, never the last node's ring.
      _ring = _showRing;
    }
  }

  @override
  void dispose() {
    _node.removeListener(_changed);
    FocusManager.instance.removeHighlightModeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onActivate = widget.onActivate;
    final ring = (_ring || (_hover && !widget.iconOnly)) &&
        (!widget._button || onActivate != null);
    final lifted = ring && widget.lift && !MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(widget.radius);
    return Semantics(
      container: widget.semanticLabel != null,
      button: onActivate != null,
      label: widget.semanticLabel,
      onTap: onActivate,
      // A mouse click moves keyboard focus here, as on any desktop app, so the rail closes and arrows go on
      // from the clicked item. Touch never does: a phone has no focus to keep.
      child: Listener(
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse && e.buttons == kPrimaryMouseButton) _node.requestFocus();
        },
        child: FocusableActionDetector(
          focusNode: _node,
          autofocus: widget.autofocus,
          mouseCursor: onActivate != null ? SystemMouseCursors.click : MouseCursor.defer,
          onShowHoverHighlight: (on) => setState(() => _hover = on),
          actions: {
            if (onActivate != null) ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => onActivate()),
          },
          child: AnimatedScale(
            scale: widget.iconOnly && _hover && onActivate != null && !MediaQuery.disableAnimationsOf(context)
                ? 1 + (FlickTv.lift - 1) * 4 : lifted ? FlickTv.lift : 1,
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTv.liftDuration,
            curve: FlickTokens.curveIn,
            child: CustomPaint(
              painter: ring && widget.plate ? _FocusPlate(widget.radius) : null,
              foregroundPainter: ring ? widget.outline
                ? FocusRing(radius: widget.radius) : FocusTint(radius: widget.radius, tint: widget.tint) : null,
              child: AnimatedContainer(
                duration: FlickTv.liftDuration,
                curve: FlickTokens.curveIn,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: [if (lifted) FlickTv.liftShadow],
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The selected state on TV: the angled red bar from Flick's mark, left of a label or icon.
class SlashMarker extends StatelessWidget {
  const SlashMarker({super.key});

  static final _lean = FlickTv.slashHeight * math.tan(FlickTv.slashLean * math.pi / 180);

  @override
  Widget build(BuildContext context) {
    // Grows with the text it marks.
    final height = MediaQuery.textScalerOf(context).scale(FlickTv.slashHeight);
    return Align(widthFactor: 1, heightFactor: 1, child: SizedBox(
      width: (FlickTv.slashWidth + _lean) * height / FlickTv.slashHeight,
      height: height,
      child: const CustomPaint(painter: _SlashPainter()),
    ));
  }
}

/// The TV action button: filled when [primary], outlined otherwise, never under 48 dp. Sizes to its label unless the
/// parent stretches it.
class TvActionButton extends StatelessWidget {
  const TvActionButton(this.label, {required this.onActivate, this.primary = false, this.autofocus = false, super.key});

  final String label;
  final VoidCallback onActivate;
  final bool primary, autofocus;

  @override
  Widget build(BuildContext context) => FocusFrame.button(
        semanticLabel: label,
        autofocus: autofocus,
        onActivate: onActivate,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: primary ? FlickTokens.accent : FlickTokens.surface2,
            borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
            border: primary ? null : Border.all(color: FlickTokens.outline),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: FlickTokens.railGap, vertical: FlickTokens.grid * 2),
              child: Center(widthFactor: 1, heightFactor: 1, child: ExcludeSemantics(child: Text(
                label,
                style: FlickTv.body.copyWith(color: primary ? FlickTokens.onAccent : FlickTokens.textPrimary),
              ))),
            ),
          ),
        ),
      );
}

class _SlashPainter extends CustomPainter {
  const _SlashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height, w = FlickTv.slashWidth * h / FlickTv.slashHeight, lean = size.width - w;
    canvas.drawPath(
      Path()..addPolygon([Offset(0, h), Offset(w, h), Offset(size.width, 0), Offset(lean, 0)], true),
      Paint()..color = FlickTokens.activeMarker,
    );
  }

  @override
  bool shouldRepaint(_SlashPainter oldDelegate) => false;
}

/// The last focused item id per key (a rail tab, a row, a grid), so a screen can restore focus on re-entry.
class FocusMemory {
  final _ids = <String, Object?>{};

  void remember(String key, Object? id) => _ids[key] = id;

  Object? recall(String key) => _ids[key];
}

/// Marks [child]'s focusables as the initial target of the enclosing tab or screen scope: [enterScope] lands
/// on the first of them when the scope has nothing remembered.
class InitialFocus extends StatelessWidget {
  const InitialFocus({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

bool _isText(FocusNode n) => n.context?.findAncestorWidgetOfExactType<EditableText>() != null;

/// Focus into [scope]: its remembered item, else the first focusable under an [InitialFocus], else its first
/// focusable. Never a text field: entering must not open the on-screen keyboard. With none, focus stays put.
void enterScope(FocusScopeNode scope) {
  final nodes = [for (final n in scope.traversalDescendants) if (n is! FocusScopeNode && !_isText(n)) n];
  final remembered = scope.focusedChild;
  final target = remembered != null && !_isText(remembered)
      ? remembered
      : nodes.where((n) => n.context?.findAncestorWidgetOfExactType<InitialFocus>() != null).firstOrNull ??
          nodes.firstOrNull;
  target?.requestFocus();
}

/// True while the key being handled is an auto-repeat (a held arrow), so moves jump instead of animating.
bool get keyRepeating => _repeat.on;
final _repeat = _RepeatWatch();

class _RepeatWatch {
  _RepeatWatch() {
    HardwareKeyboard.instance.addHandler((event) {
      on = event is KeyRepeatEvent;
      return false;
    });
  }
  bool on = false;
}

/// Marks what [tvReveal] scrolls into view for a focusable inside it, such as a poster with its title and
/// year below.
class RevealArea extends InheritedWidget {
  const RevealArea({required super.child, super.key});

  @override
  bool updateShouldNotify(RevealArea oldWidget) => false;
}

/// The TV [FocusTraversalPolicy.requestFocusCallback]: focus [node], then scroll it (or its [RevealArea]) into
/// view with [FlickTv.gridPad] beside it and the [FlickTv.insetV] safe area above and below, so the ring, the
/// lift and the labels are never clipped. [FlickTv.scrollDuration], or a jump while a key repeats or with
/// reduced motion.
void tvReveal(FocusNode node,
    {ScrollPositionAlignmentPolicy? alignmentPolicy, double? alignment, Duration? duration, Curve? curve}) {
  node.requestFocus();
  final context = node.context;
  if (context == null) return;
  final area = context.getElementForInheritedWidgetOfExactType<RevealArea>()?.findRenderObject();
  final box = area ?? context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return;
  final still = keyRepeating || MediaQuery.disableAnimationsOf(context);
  box.showOnScreen(
    rect: const EdgeInsets.symmetric(horizontal: FlickTv.gridPad, vertical: FlickTv.insetV)
        .inflateRect(Offset.zero & box.size),
    duration: still ? Duration.zero : FlickTv.scrollDuration,
    curve: FlickTokens.curveIn,
  );
}
