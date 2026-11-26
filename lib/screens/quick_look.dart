import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../addons.dart';
import '../history.dart';
import '../kit/cached_image.dart';
import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../kit/sidebar.dart';
import '../kit/toggle.dart';
import '../sagas.dart';
import '../state.dart';
import '../suggestions.dart';
import '../theme.dart';
import '../widgets.dart';
import 'watch_now.dart' show videoToWatch;

/// Spec: design/quick-look.md (UX) and design/quick-look-visual.md (visual layer).
enum QuickLookAction { play, details }
typedef QuickLookResult = ({QuickLookAction action, MetaPreview title});

/// The caller acts on the result through its own routes.
/// Phone: a content-sized sheet (the draggable one opens at 65% and would hide Play on a 640 dp phone);
/// TV and desktop: the kit's right sidebar, which restores focus to the poster.
Future<QuickLookResult?> openQuickLook(BuildContext context, MetaPreview preview) {
  Widget card(BuildContext _) => QuickLook(_normal(preview));
  return context.tv ? showPlaybackSidebar<QuickLookResult>(context, card, barrierLabel: 'Close quick look')
    : showFlickSheet<QuickLookResult>(context, card);
}

/// Callbacks receive the title shown when the card closed.
Future<void> quickLook(BuildContext context, MetaPreview preview,
    {required ValueChanged<MetaPreview> onPlay, required ValueChanged<MetaPreview> onDetails}) async {
  final result = await openQuickLook(context, preview);
  if (result == null || !context.mounted) return;
  (result.action == QuickLookAction.play ? onPlay : onDetails)(result.title);
}

/// Session order shared by Quick Look and Title.
final sagaStoryOrder = ValueNotifier(false);

void setSagaOrder(bool story) {
  if (story == sagaStoryOrder.value) return;
  HapticFeedback.selectionClick();
  sagaStoryOrder.value = story;
}

/// The franchise strip for a Title page.
Widget? sagaSection(BuildContext context, MetaPreview current,
    {required ValueChanged<MetaPreview> onPlay, required ValueChanged<MetaPreview> onDetails}) {
  final saga = sagaFor(current.id);
  if (saga == null) return null;
  return ValueListenableBuilder<bool>(valueListenable: sagaStoryOrder, builder: (context, story, _) => SagaStrip(
    saga: saga, current: current, storyOrder: story, onOrder: setSagaOrder,
    onOpen: (p) => quickLook(context, p, onPlay: onPlay, onDetails: onDetails)));
}

MetaPreview _normal(MetaPreview m) => m.type == 'anime'
  ? (id: m.id, type: 'series', name: m.name, poster: m.poster, releaseInfo: m.releaseInfo, scope: m.scope) : m;

MetaPreview _entryPreview(SagaEntry e) =>
  (id: e.id, type: e.type, name: e.name, poster: null, releaseInfo: e.year, scope: null);

class QuickLook extends StatefulWidget {
  const QuickLook(this.preview, {super.key});
  final MetaPreview preview;
  @override
  State<QuickLook> createState() => _QuickLookState();
}

class _QuickLookState extends State<QuickLook> {
  late final List<MetaPreview> _stack = [widget.preview];
  final _meta = <Object, Future<Meta>>{};
  final _suggestions = <Object, Future<TitleSuggestions>>{};
  String? _saveError;

  MetaPreview get _title => _stack.last;

  Future<Meta> _metaFor(MetaPreview p) =>
    _meta.putIfAbsent(previewKey(p), () => addons.scopedMeta(p.type, p.id, p.scope));

  /// Optional suggestions start after metadata resolves.
  Future<TitleSuggestions> _suggestionsFor(MetaPreview p) => _suggestions.putIfAbsent(previewKey(p), () async {
    try { return await suggestTitles(await _metaFor(p), addons, history); }
    catch (_) { return noSuggestions; }
  });

  void _show(MetaPreview p) {
    if (previewKey(p) == previewKey(_title)) return;
    setState(() { _stack.add(p); _saveError = null; });
  }

  void _back() => setState(() { _stack.removeLast(); _saveError = null; });

  void _finish(QuickLookAction action) => Navigator.pop(context, (action: action, title: _title));

  void _retry() => setState(() { _meta.remove(previewKey(_title)); });

  Future<bool> _toggleList() async {
    try {
      await saved.toggleMyList(_title);
      if (mounted) setState(() => _saveError = null);
      return true;
    } catch (_) {
      if (mounted) setState(() => _saveError = 'Could not save. Try again.');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final title = _title;
    final saga = sagaFor(title.id);
    return ValueListenableBuilder<bool>(valueListenable: sagaStoryOrder, builder: (context, storyOrder, _) => PopScope(
      canPop: _stack.length == 1,
      onPopInvokedWithResult: (didPop, _) { if (!didPop) _back(); },
      child: Semantics(scopesRoute: true, namesRoute: true, explicitChildNodes: true, label: 'Quick look, ${title.name}',
        child: AnimatedSwitcher(
          duration: still ? Duration.zero : FlickTokens.artworkFadeDuration,
          switchInCurve: FlickTokens.curveIn, switchOutCurve: FlickTokens.curveOut,
          transitionBuilder: (child, animation) => _swap(child, animation, still),
          child: KeyedSubtree(key: ValueKey(previewKey(title)), child: FutureBuilder<Meta>(
            future: _metaFor(title),
            builder: (context, snapshot) => _QuickLookBody(
              title: title, meta: snapshot.data, failed: snapshot.hasError, depth: _stack.length - 1,
              previousName: _stack.length > 1 ? _stack[_stack.length - 2].name : null,
              saga: saga, storyOrder: storyOrder, saveError: _saveError,
              suggestions: snapshot.hasData ? _suggestionsFor(title) : null,
              onBack: _back, onPlay: () => _finish(QuickLookAction.play), onDetails: () => _finish(QuickLookAction.details),
              onRetry: _retry, onOrder: setSagaOrder, onOpen: _show, onToggleList: _toggleList,
            ),
          )),
        ),
      ),
    ));
  }

  /// The outgoing layer blurs slightly during the content crossfade.
  Widget _swap(Widget child, Animation<double> animation, bool still) {
    if (still) return child;
    final fade = FadeTransition(opacity: animation, child: SlideTransition(
      position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(animation), child: child));
    if (context.tv) return fade;
    return AnimatedBuilder(animation: animation, child: fade, builder: (context, child) {
      final sigma = animation.status == AnimationStatus.reverse ? (1 - animation.value) * 2 : 0.0;
      return sigma == 0 ? child! : ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: child);
    });
  }
}

class _QuickLookBody extends StatelessWidget {
  const _QuickLookBody({required this.title, required this.meta, required this.failed, required this.depth,
    required this.previousName, required this.saga, required this.storyOrder, required this.saveError,
    required this.suggestions, required this.onBack, required this.onPlay, required this.onDetails,
    required this.onRetry, required this.onOrder, required this.onOpen, required this.onToggleList});
  final MetaPreview title;
  final Meta? meta;
  final bool failed;
  final int depth;
  final String? previousName;
  final Saga? saga;
  final bool storyOrder;
  final String? saveError;
  final Future<TitleSuggestions>? suggestions;
  final VoidCallback onBack, onPlay, onDetails, onRetry;
  final ValueChanged<bool> onOrder;
  final ValueChanged<MetaPreview> onOpen;
  final Future<bool> Function() onToggleList;

  String get _playLabel {
    final m = meta;
    if (m != null && m.type == 'series') {
      final v = videoToWatch(m, history.entries, watched: history.watchedLatestFirst);
      if (v?.season != null && v?.episode != null) return 'Play S${v!.season} E${v.episode}';
    }
    final at = history.position(title.type, title.id, scope: videoScope(title.id, title.scope));
    return at > Duration.zero ? 'Resume ${_clock(at)}' : 'Play';
  }

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final safe = MediaQuery.viewPaddingOf(context);
    final right = tv && !device.desktop ? math.max(0.0, FlickTv.insetH - safe.right) : 0.0;
    final top = tv && !device.desktop ? math.max(0.0, FlickTv.insetV - safe.top) : 0.0;
    final bottom = tv && !device.desktop ? math.max(0.0, FlickTv.insetV - safe.bottom) : 0.0;
    final gutter = const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter);
    final bodyStyle = (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary);
    final loading = meta == null && !failed;

    Widget content = _QuickLookTraversal(child: ListenableBuilder(listenable: Listenable.merge([history, saved]),
      builder: (context, _) => ListView(primary: true, shrinkWrap: !tv, padding: EdgeInsets.only(
        top: top, right: right, bottom: FlickTokens.pageGutter + bottom), children: [
        _QuickLookHeader(title: title, meta: meta, previousName: depth > 0 ? previousName : null, onBack: onBack),
        Padding(padding: gutter, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 8),
          _MetaFacts(title: title, meta: meta, loading: loading),
          const SizedBox(height: 8),
          if (failed)
            _FocusLane(2, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 60),
              child: LayoutBuilder(builder: (context, constraints) {
                final noteWidth = _textWidth(context, "Couldn't load details.", bodyStyle);
                final retry = _QuietAction(label: 'Retry', onPressed: onRetry);
                if (noteWidth + 88 + FlickTokens.railGap > constraints.maxWidth) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text("Couldn't load details.", style: bodyStyle),
                    const SizedBox(height: 4),
                    retry,
                  ]);
                }
                return Row(children: [
                  Expanded(child: Text("Couldn't load details.", style: bodyStyle)),
                  const SizedBox(width: 8),
                  retry,
                ]);
              })))
          else if (loading)
            _DescriptionSkeleton(style: bodyStyle)
          // No reserved gap once loaded: a title without a description just moves its actions up.
          else if (meta?.description case final d? when d.trim().isNotEmpty)
            Text(d, maxLines: 3, overflow: TextOverflow.ellipsis, style: bodyStyle),
          const SizedBox(height: 12),
          _FocusLane(1, child: _QuickLookActions(label: _playLabel, title: title,
            onPlay: onPlay, onDetails: onDetails, onToggleList: onToggleList)),
          if (saveError != null) ...[
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(saveError!, style: bodyStyle)),
          ],
        ])),
        if (saga case final s?) ...[
          const SizedBox(height: FlickTokens.sectionGap),
          SagaStrip(saga: s, current: title, storyOrder: storyOrder, onOrder: onOrder, onOpen: onOpen),
        ],
        _Recommendations(future: suggestions, pending: loading, saga: saga, onOpen: onOpen),
      ])));

    if (!tv) {
      // The kit owns the 48 dp handle band and bottom safe area.
      final available = math.max(0.0, MediaQuery.sizeOf(context).height * 0.85 - 48 - safe.bottom);
      content = ColoredBox(color: FlickTokens.background,
        child: ConstrainedBox(constraints: BoxConstraints(maxHeight: available), child: content));
    }
    return content;
  }
}

class _QuickLookHeader extends StatelessWidget {
  const _QuickLookHeader({required this.title, required this.meta, required this.previousName, required this.onBack});
  final MetaPreview title;
  final Meta? meta;
  final String? previousName;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final tv = context.tv;
    final titleStyle = (tv ? FlickTv.title : FlickText.detailTitle).copyWith(color: FlickTokens.textPrimary);
    final chrome = previousName != null ? FlickTokens.minTouchTarget : 0.0;
    final titleTop = (tv ? 44.0 : 0.0) + chrome;
    final posterTop = (tv ? 72.0 : 24.0) + chrome;
    final titleWidth = math.max(0.0, constraints.maxWidth - FlickTokens.pageGutter - 84);
    final painter = TextPainter(text: TextSpan(text: title.name, style: titleStyle),
      textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: 3,
      ellipsis: '…')..layout(maxWidth: titleWidth);
    final titleHeight = math.max(72.0, painter.height);
    painter.dispose();
    final height = math.max((tv ? 164.0 : 116.0) + chrome,
      math.max(titleTop + titleHeight + 14, posterTop + 72 + 20));
    final poster = _nonEmpty(title.poster) ?? _nonEmpty(meta?.poster);
    final backdrop = _nonEmpty(meta?.background) ?? poster;

    return SizedBox(height: height, child: Stack(children: [
      Positioned.fill(child: ExcludeSemantics(child: ColoredBox(color: FlickTokens.surface1,
        child: backdrop == null ? null : NetImage(backdrop, fallback: poster, icon: false)))),
      Positioned.fill(child: IgnorePointer(child: DecoratedBox(
        decoration: BoxDecoration(gradient: context.flick.scrimTop)))),
      Positioned.fill(child: IgnorePointer(child: DecoratedBox(
        decoration: BoxDecoration(gradient: context.flick.scrimBottom)))),
      if (previousName != null)
        Positioned(left: 12, top: 0, child: _FocusLane(0, child: _QuietAction(
          label: 'Back to $previousName', icon: Icons.arrow_back, iconOnly: true, onPressed: onBack))),
      Positioned(left: FlickTokens.pageGutter, top: posterTop, width: 48, height: 72,
        child: ExcludeSemantics(child: ClipRRect(borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
          child: poster == null ? const ColoredBox(color: FlickTokens.surface2) : NetImage(poster)))),
      Positioned(left: 84, right: FlickTokens.pageGutter, top: titleTop, height: titleHeight,
        child: _TitleLogo(name: title.name, url: _nonEmpty(meta?.logo), style: titleStyle)),
    ]));
  });
}

/// Keep the name visible until the logo has decoded.
class _TitleLogo extends StatefulWidget {
  const _TitleLogo({required this.name, required this.url, required this.style});
  final String name;
  final String? url;
  final TextStyle style;
  @override
  State<_TitleLogo> createState() => _TitleLogoState();
}

class _TitleLogoState extends State<_TitleLogo> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Size? _size;
  String? _url;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(_TitleLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _listen();
  }

  void _listen() {
    if (_url == widget.url) return;
    _detach();
    _url = widget.url;
    _size = null;
    final url = widget.url;
    if (url == null) return;
    final stream = CachedImage(url).resolve(createLocalImageConfiguration(context));
    _stream = stream;
    _listener = ImageStreamListener((info, synchronous) {
      if (!mounted || _url != url) return;
      final size = Size(info.image.width.toDouble(), info.image.height.toDouble());
      if (synchronous) {
        _size = size;
      } else {
        setState(() => _size = size);
      }
    }, onError: (Object _, StackTrace? _) {
      if (mounted && _url == url && _size != null) setState(() => _size = null);
    });
    stream.addListener(_listener!);
  }

  void _detach() {
    if (_listener != null) _stream?.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() { _detach(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Semantics(header: true, label: widget.name, excludeSemantics: true,
    child: Align(alignment: Alignment.centerLeft, child: _size == null
      ? Text(widget.name, maxLines: 3, overflow: TextOverflow.ellipsis, style: widget.style)
      : SizedBox.expand(child: FittedBox(fit: BoxFit.contain, alignment: Alignment.centerLeft,
          child: SizedBox.fromSize(size: _size, child: NetImage(widget.url!, icon: false))))));
}

class _MetaFacts extends StatelessWidget {
  const _MetaFacts({required this.title, required this.meta, required this.loading});
  final MetaPreview title;
  final Meta? meta;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final style = _mono(context).copyWith(color: FlickTokens.textSecondary);
    final year = _nonEmpty(meta?.releaseInfo) ?? _nonEmpty(title.releaseInfo);
    final runtime = _nonEmpty(meta?.runtime);
    final rating = _nonEmpty(meta?.imdbRating);
    final type = (meta?.type ?? title.type) == 'series' ? 'Series' : 'Movie';
    final facts = [?year, ?runtime, if (rating != null) 'IMDb $rating', type];

    return ConstrainedBox(constraints: BoxConstraints(minHeight: math.max(40.0, _lineHeight(context, style) * 2)),
      child: loading
        ? ExcludeSemantics(child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (year != null) Text(year, style: style),
            const _Bone(width: 52, height: 12),
            const _Bone(width: 64, height: 12),
            Text(type, style: style),
          ]))
        : LayoutBuilder(builder: (context, constraints) {
            final lines = <String>[];
            var line = '';
            for (final fact in facts) {
              final candidate = line.isEmpty ? fact : '$line · $fact';
              if (line.isNotEmpty && _textWidth(context, candidate, style) > constraints.maxWidth) {
                lines.add(line);
                line = fact;
              } else {
                line = candidate;
              }
            }
            if (line.isNotEmpty) lines.add(line);
            final enlarged = MediaQuery.textScalerOf(context).scale(style.fontSize!) > style.fontSize!;
            return Semantics(label: facts.join(', '), excludeSemantics: true, child: Text(lines.join('\n'),
              maxLines: enlarged ? null : 2, overflow: enlarged ? TextOverflow.visible : TextOverflow.ellipsis,
              style: style));
          }));
  }
}

class _DescriptionSkeleton extends StatelessWidget {
  const _DescriptionSkeleton({required this.style});
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final line = _lineHeight(context, style);
    return ExcludeSemantics(child: SizedBox(height: line * 3, child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final fraction in [1.0, 0.92, 0.68])
          SizedBox(height: line, child: Align(alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: fraction, child: _Bone(height: line * 0.6)))),
      ])));
  }
}

class _QuickLookActions extends StatelessWidget {
  const _QuickLookActions({required this.label, required this.title, required this.onPlay,
    required this.onDetails, required this.onToggleList});
  final String label;
  final MetaPreview title;
  final VoidCallback onPlay, onDetails;
  final Future<bool> Function() onToggleList;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final style = context.tv ? FlickTv.card : FlickText.button;
    final enlarged = MediaQuery.textScalerOf(context).scale(style.fontSize!) > style.fontSize!;
    final stacked = enlarged || constraints.maxWidth < 320 || _textWidth(context, label, style) + 52 > 140;
    final play = InitialFocus(child: _QuietAction(label: label, icon: Icons.play_arrow,
      primary: true, autofocus: true, onPressed: onPlay));
    final details = _QuietAction(label: 'Details', onPressed: onDetails);
    final list = _ListAction(title: title, onToggle: onToggleList);

    if (stacked) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        play,
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: details),
          const SizedBox(width: 8),
          SizedBox(width: FlickTokens.minTouchTarget, child: list),
        ]),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 140, child: play),
      const SizedBox(width: 8),
      SizedBox(width: 116, child: details),
      const SizedBox(width: 8),
      SizedBox(width: FlickTokens.minTouchTarget, child: list),
    ]);
  });
}

class _ListAction extends StatelessWidget {
  const _ListAction({required this.title, required this.onToggle});
  final MetaPreview title;
  final Future<bool> Function() onToggle;

  @override
  Widget build(BuildContext context) {
    final on = saved.inMyList(title);
    final toggle = ToggleAction(on: on, icon: Icons.playlist_add, onIcon: Icons.playlist_add_check,
      label: 'Add to My List', onLabel: 'Remove from My List', onPressed: onToggle);
    if (!context.tv) return toggle;
    return MergeSemantics(child: Semantics(toggled: on, child: FocusFrame.button(
      semanticLabel: on ? 'Remove from My List' : 'Add to My List',
      onActivate: () { onToggle(); },
      child: ExcludeFocus(child: IgnorePointer(child: ExcludeSemantics(child: toggle))),
    )));
  }
}

class _QuietAction extends StatefulWidget {
  const _QuietAction({required this.label, required this.onPressed, this.icon,
    this.primary = false, this.autofocus = false, this.iconOnly = false});
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final bool primary, autofocus, iconOnly;
  @override
  State<_QuietAction> createState() => _QuietActionState();
}

class _QuietActionState extends State<_QuietAction> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_changed);
  }

  void _changed([Object? _]) { if (mounted) setState(() {}); }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_changed);
    _focus.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final fg = widget.primary ? context.flick.playFg : FlickTokens.textPrimary;
    final bg = widget.primary
      ? context.flick.playBg.withValues(alpha: focused ? 0.88 : 1)
      : FlickTokens.surface2;
    final style = (context.tv ? FlickTv.card : FlickText.button).copyWith(color: fg);

    return FocusFrame.button(focusNode: _focus, semanticLabel: widget.label, autofocus: widget.autofocus,
      iconOnly: widget.iconOnly, compact: false, onActivate: widget.onPressed,
      child: DecoratedBox(decoration: BoxDecoration(color: bg,
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
        child: ConstrainedBox(constraints: const BoxConstraints(
          minWidth: FlickTokens.minTouchTarget, minHeight: FlickTokens.minTouchTarget),
          child: Padding(padding: EdgeInsets.symmetric(horizontal: widget.iconOnly ? 12 : 12,
            vertical: widget.iconOnly ? 12 : 14),
            child: ExcludeSemantics(child: widget.iconOnly
              ? Icon(widget.icon, size: 24, color: fg)
              : Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 20, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Flexible(child: Text(widget.label, textAlign: TextAlign.center, style: style)),
                ]))))));
  }
}

class _Recommendations extends StatelessWidget {
  const _Recommendations({required this.future, required this.pending, required this.saga, required this.onOpen});
  final Future<TitleSuggestions>? future;
  final bool pending;
  final Saga? saga;
  final ValueChanged<MetaPreview> onOpen;

  @override
  Widget build(BuildContext context) {
    if (future == null && !pending) return const SizedBox.shrink();
    return FutureBuilder<TitleSuggestions>(future: future, builder: (context, snapshot) {
      final ids = saga?.release.map((e) => e.id).toSet() ?? const <String>{};
      final others = (snapshot.data?.others ?? const <MetaPreview>[]).where((p) => !ids.contains(p.id)).take(12).toList();
      final loading = !snapshot.hasError && snapshot.connectionState != ConnectionState.done;
      if (!loading && others.isEmpty) return const SizedBox.shrink();
      final geometry = _RailGeometry(context);
      final count = loading ? 2 : others.length;

      return _FocusLane(5, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: FlickTokens.sectionGap),
        Padding(padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
          child: Semantics(header: true, child: Text('More like this',
            style: (context.tv ? FlickTv.railHeading : FlickText.railHeading).copyWith(color: FlickTokens.textPrimary)))),
        const SizedBox(height: FlickTokens.railGap),
        SizedBox(height: geometry.height(status: false), child: ListView.builder(
          primary: false, scrollDirection: Axis.horizontal, itemCount: count,
          padding: EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter, vertical: geometry.pad),
          itemBuilder: (context, i) => Padding(
            padding: EdgeInsets.only(right: i == count - 1 ? 0 : FlickTokens.railGap),
            child: loading ? _CellSkeleton(geometry: geometry) : _Cell(
              label: others[i].name, sub: others[i].releaseInfo, poster: others[i].poster,
              onTap: () => onOpen(others[i])),
          ),
        )),
      ]));
    });
  }
}

String _clock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours, m = d.inMinutes.remainder(60), s = d.inSeconds.remainder(60);
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// The franchise order shared by Quick Look and Title.
class SagaStrip extends StatefulWidget {
  const SagaStrip({required this.saga, required this.current, required this.storyOrder,
    required this.onOrder, required this.onOpen, super.key});
  final Saga saga;
  final MetaPreview current;
  final bool storyOrder;
  final ValueChanged<bool> onOrder;
  final ValueChanged<MetaPreview> onOpen;
  @override
  State<SagaStrip> createState() => _SagaStripState();
}

class _SagaStripState extends State<SagaStrip> {
  /// Only built cells request artwork; bundled names remain available offline.
  static final _posters = <String, Future<String?>>{};

  ScrollController? _scroll;
  Object? _scrollKey;

  /// History ticks never reset the rail.
  ScrollController _controller(Object key, double offset) {
    if (key != _scrollKey) {
      _scroll?.dispose();
      _scroll = ScrollController(initialScrollOffset: offset.clamp(0, double.infinity));
      _scrollKey = key;
    }
    return _scroll!;
  }

  @override
  void dispose() { _scroll?.dispose(); super.dispose(); }

  Future<String?> _poster(SagaEntry e) => _posters.putIfAbsent(e.id, () =>
    addons.scopedMeta(e.type, e.id, null).then((m) => m.poster, onError: (Object _) => null));

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: history, builder: (context, _) {
    final entries = widget.saga.ordered(story: widget.storyOrder);
    final index = entries.indexWhere((e) => e.id == widget.current.id);
    final next = index < 0 ? -1 : entries.indexWhere((e) => !titleWatched(_entryPreview(e), history), index + 1);
    final geometry = _RailGeometry(context);
    final headingStyle = (context.tv ? FlickTv.card : FlickText.cardTitle).copyWith(color: FlickTokens.textPrimary);
    final numberStyle = _mono(context).copyWith(color: FlickTokens.textSecondary);
    final hasOrder = widget.saga.story != null;

    Widget strip = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 64),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text(widget.saga.name, style: headingStyle)),
            const SizedBox(height: 4),
            Text('${index + 1} of ${entries.length}', style: numberStyle),
          ]))),
      if (hasOrder) ...[
        const SizedBox(height: 8),
        Padding(padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
          child: _FocusLane(3, child: _SagaOrderSwitch(story: widget.storyOrder, onChanged: widget.onOrder))),
      ],
      const SizedBox(height: FlickTokens.railGap),
      _FocusLane(4, child: SizedBox(height: geometry.height(status: true),
        child: LayoutBuilder(builder: (context, constraints) {
          final extent = entries.length * geometry.width +
            math.max(0, entries.length - 1) * FlickTokens.railGap + FlickTokens.pageGutter * 2;
          final maximum = math.max(0.0, extent - constraints.maxWidth);
          final offset = (index * (geometry.width + FlickTokens.railGap) -
            (constraints.maxWidth - geometry.width) / 2 + FlickTokens.pageGutter).clamp(0.0, maximum).toDouble();
          return ListView.builder(
            key: ValueKey((widget.saga.name, widget.storyOrder, widget.current.id)),
            controller: _controller((widget.saga.name, widget.storyOrder, widget.current.id), offset),
            primary: false, scrollDirection: Axis.horizontal, itemCount: entries.length,
            padding: EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter, vertical: geometry.pad),
            itemBuilder: (context, i) {
              final e = entries[i];
              final watched = titleWatched(_entryPreview(e), history);
              final state = [if (i == index) 'now', if (watched) 'watched', if (i == next) 'next'];
              return Padding(padding: EdgeInsets.only(right: i == entries.length - 1 ? 0 : FlickTokens.railGap),
                child: FutureBuilder<String?>(future: _poster(e), builder: (context, snapshot) => _Cell(
                  number: i + 1, label: e.name, sub: e.year, series: e.type == 'series',
                  poster: snapshot.data, current: i == index, watched: watched, next: i == next,
                  semantics: '${i + 1} of ${entries.length}, ${e.name}, ${e.year}${state.isEmpty ? '' : ', ${state.join(', ')}'}',
                  onTap: i == index ? null : () => widget.onOpen(_entryPreview(e)))));
            },
          );
        }))),
    ]);

    if (context.findAncestorWidgetOfExactType<_QuickLookTraversal>() == null) {
      strip = FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal), child: strip);
    }
    return strip;
  });
}

class _SagaOrderSwitch extends StatelessWidget {
  const _SagaOrderSwitch({required this.story, required this.onChanged});
  final bool story;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final style = (context.tv ? FlickTv.card : FlickText.button).copyWith(color: FlickTokens.textPrimary);
    final minimum = math.max(FlickTokens.minTouchTarget, _lineHeight(context, style) + 24);

    return LayoutBuilder(builder: (context, constraints) => SizedBox(height: minimum,
      child: DecoratedBox(decoration: BoxDecoration(color: FlickTokens.surface1,
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
        child: Stack(children: [
          AnimatedPositioned(
            duration: still ? Duration.zero : FlickTokens.stateDuration, curve: FlickTokens.curveIn,
            left: (story ? constraints.maxWidth / 2 : 0) + 4,
            top: 4, bottom: 4, width: math.max(0.0, constraints.maxWidth / 2 - 8),
            child: DecoratedBox(decoration: BoxDecoration(color: FlickTokens.surface2,
              borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
              child: Align(alignment: Alignment.bottomCenter, child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(height: 3, width: double.infinity,
                  child: const ColoredBox(color: FlickTokens.activeMarker))))),
          ),
          Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final value in [false, true])
              Expanded(child: MergeSemantics(child: Semantics(selected: story == value,
                child: FocusFrame.button(compact: false,
                  semanticLabel: value ? 'Story order' : 'Release order',
                  onActivate: () => onChanged(value),
                  child: Center(child: ExcludeSemantics(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (context.tv && story == value) ...[
                        const SlashMarker(),
                        const SizedBox(width: 8),
                      ],
                      Flexible(child: Text(value ? 'Story' : 'Release', textAlign: TextAlign.center,
                        style: style.copyWith(color: story == value
                          ? FlickTokens.textPrimary : FlickTokens.textSecondary))),
                    ])))))))),
          ]),
        ]))));
  }
}

class _RailGeometry {
  _RailGeometry(BuildContext context)
    : width = context.tv ? 112 : 88,
      artwork = context.tv ? 168 : 132,
      pad = context.tv ? FlickTv.gridPad : 8,
      captionGap = context.tv ? FlickTv.captionGap : 8,
      titleStyle = (context.tv ? FlickTv.card : FlickText.metadata).copyWith(color: FlickTokens.textPrimary),
      metaStyle = (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary),
      numberStyle = _mono(context).copyWith(color: FlickTokens.textPrimary),
      scaler = MediaQuery.textScalerOf(context) {
    titleHeight = scaler.scale(titleStyle.fontSize!) * titleStyle.height! * 2;
    final line = scaler.scale(metaStyle.fontSize!) * metaStyle.height!;
    final facts = TextPainter(text: TextSpan(style: numberStyle.copyWith(color: FlickTokens.textSecondary),
      children: [const TextSpan(text: '2026'), TextSpan(text: ' · Series', style: metaStyle)]),
      textDirection: Directionality.of(context), textScaler: scaler, maxLines: 2)..layout(maxWidth: width);
    factsHeight = math.max(line, facts.height);
    facts.dispose();
    statusHeight = math.max(20.0, line);
  }

  final double width, artwork, pad, captionGap;
  final TextStyle titleStyle, metaStyle, numberStyle;
  final TextScaler scaler;
  late final double titleHeight, factsHeight, statusHeight;

  double height({required bool status}) =>
    pad * 2 + artwork + captionGap + titleHeight + 4 + factsHeight + (status ? 4 + statusHeight : 0);
}

class _Cell extends StatefulWidget {
  const _Cell({required this.label, this.sub, this.poster, this.number, this.current = false, this.watched = false,
    this.next = false, this.series = false, this.semantics, this.onTap});
  final String label;
  final String? sub, poster, semantics;
  final int? number;
  final bool current, watched, next, series;
  final VoidCallback? onTap;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  bool _artFailed = false;

  @override
  void didUpdateWidget(_Cell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.poster != widget.poster) _artFailed = false;
  }

  @override
  Widget build(BuildContext context) {
    final geometry = _RailGeometry(context);
    final poster = _nonEmpty(widget.poster);
    final nameCard = poster == null || _artFailed;
    final badgeHeight = math.max(24.0, _lineHeight(context, geometry.numberStyle) + 4);
    final facts = TextSpan(style: geometry.numberStyle.copyWith(color: FlickTokens.textSecondary), children: [
      if (widget.sub != null) TextSpan(text: widget.sub),
      if (widget.series) TextSpan(text: widget.sub == null ? 'Series' : ' · Series', style: geometry.metaStyle),
    ]);

    return SizedBox(width: geometry.width, child: RevealArea(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        _PosterPress(enabled: widget.onTap != null, child: FocusFrame(
          outline: true, lift: true, onActivate: widget.onTap,
          semanticLabel: widget.semantics ?? [widget.label, ?widget.sub].join(', '),
          child: InkWell(onTap: widget.onTap, canRequestFocus: false, excludeFromSemantics: true,
            borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
            child: ExcludeSemantics(child: SizedBox(height: geometry.artwork, width: geometry.width,
              child: ClipRRect(borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                child: Stack(fit: StackFit.expand, children: [
                  if (nameCard)
                    DecoratedBox(decoration: BoxDecoration(color: FlickTokens.surface1,
                      borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
                      border: Border.all(color: FlickTokens.outline)),
                      child: Padding(padding: EdgeInsets.fromLTRB(8,
                        widget.number != null || widget.watched ? badgeHeight + 12 : 8, 8, 8),
                        child: LayoutBuilder(builder: (context, constraints) {
                          final line = _lineHeight(context, geometry.metaStyle);
                          final lines = (constraints.maxHeight / line).floor().clamp(1, 5);
                          return Align(alignment: Alignment.topLeft, child: Text(widget.label,
                            maxLines: lines, overflow: TextOverflow.ellipsis,
                            style: geometry.metaStyle.copyWith(color: FlickTokens.textPrimary)));
                        })))
                  else
                    NetImage(poster, icon: false, onError: () {
                      if (mounted && !_artFailed) setState(() => _artFailed = true);
                    }),
                  if (widget.number != null)
                    Positioned(left: 4, top: 4, child: Container(
                      constraints: BoxConstraints(minWidth: 24, minHeight: badgeHeight),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      decoration: BoxDecoration(color: FlickTokens.surface1,
                        borderRadius: BorderRadius.circular(FlickTokens.grid)),
                      alignment: Alignment.center,
                      child: Text(widget.number!.toString().padLeft(2, '0'), style: geometry.numberStyle))),
                  if (widget.watched)
                    Positioned(right: 4, top: 4, child: Container(width: 24, height: badgeHeight,
                      decoration: BoxDecoration(color: FlickTokens.surface1,
                        borderRadius: BorderRadius.circular(FlickTokens.grid)),
                      child: const Center(child: Icon(Icons.check, size: 16, color: FlickTokens.textSecondary)))),
                ]))))))),
        SizedBox(height: geometry.captionGap),
        ExcludeSemantics(child: SizedBox(height: geometry.titleHeight, child: Text(widget.label,
          maxLines: 2, overflow: TextOverflow.ellipsis, style: geometry.titleStyle))),
        const SizedBox(height: 4),
        ExcludeSemantics(child: SizedBox(height: geometry.factsHeight, child: Text.rich(facts,
          maxLines: 2, overflow: TextOverflow.ellipsis))),
        if (widget.number != null) ...[
          const SizedBox(height: 4),
          ExcludeSemantics(child: SizedBox(height: geometry.statusHeight, child: Align(
            alignment: Alignment.centerLeft,
            child: widget.current
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  const SlashMarker(),
                  const SizedBox(width: 4),
                  Flexible(child: Text('Now',
                    style: geometry.metaStyle.copyWith(color: FlickTokens.textPrimary))),
                ])
              : widget.next ? Text('Next', style: geometry.metaStyle.copyWith(color: FlickTokens.textPrimary)) : null,
          ))),
        ],
      ])));
  }
}

class _CellSkeleton extends StatelessWidget {
  const _CellSkeleton({required this.geometry});
  final _RailGeometry geometry;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: SizedBox(width: geometry.width,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Bone(width: geometry.width, height: geometry.artwork, radius: FlickTokens.artworkRadius),
      SizedBox(height: geometry.captionGap),
      SizedBox(height: geometry.titleHeight, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Bone(width: geometry.width, height: geometry.titleHeight / 2 * 0.65),
        SizedBox(height: geometry.titleHeight / 2 * 0.35),
        _Bone(width: geometry.width * 0.7, height: geometry.titleHeight / 2 * 0.65),
      ])),
      const SizedBox(height: 4),
      SizedBox(height: geometry.factsHeight, child: Align(alignment: Alignment.centerLeft,
        child: _Bone(width: geometry.width * 0.45, height: 12))),
    ])));
}

class _PosterPress extends StatefulWidget {
  const _PosterPress({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  State<_PosterPress> createState() => _PosterPressState();
}

class _PosterPressState extends State<_PosterPress> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  void didUpdateWidget(_PosterPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _down = false;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: widget.enabled ? (_) => _set(true) : null,
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(scale: _down && !still ? 0.97 : 1,
        duration: still ? Duration.zero : FlickTokens.stateDuration,
        curve: FlickTokens.curveIn, child: widget.child));
  }
}

class _Bone extends StatelessWidget {
  const _Bone({this.width, required this.height, this.radius = FlickTokens.grid});
  final double? width;
  final double height, radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(data: theme.copyWith(colorScheme: theme.colorScheme.copyWith(
      surfaceContainerLow: FlickTokens.surface2)), child: Skeleton(width: width, height: height, radius: radius));
  }
}

/// Numbered groups keep Retry after actions without moving the inline note.
class _FocusLane extends InheritedWidget {
  const _FocusLane(this.order, {required super.child});
  final int order;

  static int? of(BuildContext? context) =>
    context?.getInheritedWidgetOfExactType<_FocusLane>()?.order;

  @override
  bool updateShouldNotify(_FocusLane oldWidget) => order != oldWidget.order;
}

class _QuickLookTraversal extends StatefulWidget {
  const _QuickLookTraversal({required this.child});
  final Widget child;
  @override
  State<_QuickLookTraversal> createState() => _QuickLookTraversalState();
}

class _QuickLookTraversalState extends State<_QuickLookTraversal> {
  final _policy = _QuickLookPolicy();

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(policy: _policy, child: widget.child);
}

class _QuickLookPolicy extends ReadingOrderTraversalPolicy {
  _QuickLookPolicy() : super(requestFocusCallback: tvReveal);
  final _remembered = <int, FocusNode>{};

  List<FocusNode> _nodes(FocusNode current) => [
    for (final node in current.nearestScope?.traversalDescendants ?? <FocusNode>[])
      if (node is! FocusScopeNode && node.canRequestFocus && !node.skipTraversal &&
          node.context != null && _FocusLane.of(node.context) != null) node,
  ];

  @override
  Iterable<FocusNode> sortDescendants(Iterable<FocusNode> descendants, FocusNode currentNode) {
    final sorted = super.sortDescendants(descendants, currentNode).toList();
    final positions = {for (var i = 0; i < sorted.length; i++) sorted[i]: i};
    sorted.sort((a, b) {
      final lane = (_FocusLane.of(a.context) ?? -1).compareTo(_FocusLane.of(b.context) ?? -1);
      return lane != 0 ? lane : positions[a]!.compareTo(positions[b]!);
    });
    return sorted;
  }

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final lane = _FocusLane.of(currentNode.context);
    if (lane == null) return super.inDirection(currentNode, direction);
    final nodes = _nodes(currentNode);
    _remembered[lane] = currentNode;

    if (direction == TraversalDirection.left || direction == TraversalDirection.right) {
      final row = nodes.where((n) => _FocusLane.of(n.context) == lane).toList()
        ..sort((a, b) {
          final horizontal = a.rect.left.compareTo(b.rect.left);
          return horizontal != 0 ? horizontal : a.rect.top.compareTo(b.rect.top);
        });
      final index = row.indexOf(currentNode);
      if (index < 0) return super.inDirection(currentNode, direction);
      final next = index + (direction == TraversalDirection.right ? 1 : -1);
      if (next >= 0 && next < row.length) tvReveal(row[next]);
      return true;
    }

    final down = direction == TraversalDirection.down;
    final orders = nodes.map((n) => _FocusLane.of(n.context)!).toSet().where(
      (value) => down ? value > lane : value < lane).toList()..sort();
    if (orders.isEmpty) return true;
    final nextLane = down ? orders.first : orders.last;
    final candidates = nodes.where((n) => _FocusLane.of(n.context) == nextLane).toList();
    final remembered = _remembered[nextLane];
    FocusNode target;
    if (remembered != null && candidates.contains(remembered)) {
      target = remembered;
    } else if (nextLane == 1) {
      target = candidates.first;
    } else {
      final x = currentNode.rect.center.dx;
      candidates.sort((a, b) => (a.rect.center.dx - x).abs().compareTo((b.rect.center.dx - x).abs()));
      target = candidates.first;
    }
    tvReveal(target);
    return true;
  }
}

TextStyle _mono(BuildContext context) {
  final metrics = context.tv ? FlickTv.meta : FlickText.metadata;
  return monoStyle.copyWith(fontSize: metrics.fontSize, height: metrics.height);
}

double _lineHeight(BuildContext context, TextStyle style) =>
  MediaQuery.textScalerOf(context).scale(style.fontSize!) * (style.height ?? 1);

double _textWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: 1)
    ..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

String? _nonEmpty(String? value) => value == null || value.trim().isEmpty ? null : value;
