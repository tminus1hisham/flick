import 'package:flutter/material.dart';

import '../theme.dart';
import 'hover_icon.dart';

/// The one search field: Discover (phone and TV), Home and Anime share it.
///
/// A real [TextField] inside, so callers keep their controller, focus node and
/// callbacks. The prefix icon brightens on focus, the clear button fades in only
/// while there is text (and reserves its space, so nothing shifts), and the
/// focus fill comes from the theme's input decoration.
class FlickSearchField extends StatefulWidget {
  const FlickSearchField({
    required this.controller,
    this.focusNode,
    this.hint = 'Search titles',
    this.semanticLabel,
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
    this.onClear,
    this.trailing,
    this.showClear = true,
    this.compact = false,
    this.style,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;

  /// Spoken name of the field; the hint when null.
  final String? semanticLabel;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onEditingComplete;

  /// What the clear button does; by default it empties the field and reports `onChanged('')`.
  final VoidCallback? onClear;

  /// A caller's own action after the clear button (Close search, a submit arrow).
  final Widget? trailing;

  /// Off on TV, where the remote has no use for a pointer-style clear button.
  final bool showClear;

  /// 48 dp tall with the TV text style, for the TV and desktop headers.
  final bool compact;
  final TextStyle? style;

  @override
  State<FlickSearchField> createState() => _FlickSearchFieldState();
}

class _FlickSearchFieldState extends State<FlickSearchField> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _focus.addListener(_changed);
  }

  @override
  void didUpdateWidget(FlickSearchField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _own)?.removeListener(_changed);
      if (old.focusNode == null) {
        _own?.dispose();
        _own = null;
      }
      _focus.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _clear() {
    if (widget.onClear != null) {
      widget.onClear!();
    } else {
      widget.controller.clear();
      widget.onChanged?.call('');
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final fade = still ? Duration.zero : FlickTokens.stateDuration;
    final focused = _focus.hasFocus;
    final hasText = widget.controller.text.isNotEmpty;
    final style = widget.style ?? (widget.compact ? FlickTv.body : FlickText.body);
    final height = widget.compact ? FlickTokens.minTouchTarget : 56.0;

    return Semantics(
      label: widget.semanticLabel ?? widget.hint,
      child: TextField(
        controller: widget.controller,
        focusNode: _focus,
        style: style,
        textInputAction: TextInputAction.search,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        onEditingComplete: widget.onEditingComplete,
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: style.copyWith(color: FlickTokens.textSecondary),
          constraints: BoxConstraints(minHeight: height),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: widget.compact ? 8 : 16),
          prefixIcon: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: focused ? FlickTokens.textPrimary : FlickTokens.textSecondary),
            duration: fade,
            curve: FlickTokens.curveIn,
            builder: (context, color, _) => Icon(Icons.search, color: color),
          ),
          suffixIcon: (widget.showClear || widget.trailing != null)
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.showClear)
                    ExcludeFocus(
                      excluding: !hasText,
                      child: ExcludeSemantics(
                        excluding: !hasText,
                        child: IgnorePointer(
                          ignoring: !hasText,
                          child: AnimatedOpacity(
                            opacity: hasText ? 1 : 0,
                            duration: fade,
                            curve: FlickTokens.curveIn,
                            child: HoverIcon(
                              child: IconButton(
                                tooltip: 'Clear search',
                                constraints: const BoxConstraints(
                                  minWidth: FlickTokens.minTouchTarget,
                                  minHeight: FlickTokens.minTouchTarget,
                                ),
                                onPressed: _clear,
                                icon: const Icon(Icons.cancel_rounded, size: 20),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (widget.trailing != null) widget.trailing!,
                ])
              : null,
        ),
      ),
    );
  }
}
