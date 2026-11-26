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
import 'title.dart' show TitleScreen;
import 'watch_now.dart' show videoToWatch;

/// Spec: design/quick-look.md and design/quick-look-visual.md.
enum QuickLookAction { play, details }
typedef QuickLookResult = ({QuickLookAction action, MetaPreview title});

/// Phone uses the content-sized kit sheet; TV and desktop use the right sidebar.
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

/// The Title page through the shared fade route (Discover's), for every Details hand-off.
Future<void> openTitleDetails(BuildContext context, MetaPreview m) {
  final d = MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.sheetDuration;
  return Navigator.push(context, PageRouteBuilder<void>(transitionDuration: d, reverseTransitionDuration: d,
    pageBuilder: (_, _, _) => TitleScreen(_normal(m)),
    transitionsBuilder: (_, a, _, child) =>
      FadeTransition(opacity: a.drive(CurveTween(curve: FlickTokens.curveIn)), child: child)));
}

/// Warms the metadata cache on press-down so the card fills sooner; failures surface in the card instead.
void prefetchTitle(MetaPreview m) {
  final p = _normal(m);
  addons.scopedMeta(p.type, p.id, p.scope).ignore();
}

/// Renders and tests start the strip without posters the session already found.
@visibleForTesting
void debugClearSagaPosters() => _SagaStripState._posters.clear();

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
  final _places = <({double offset, String? entryId})>[(offset: 0, entryId: null)];
  final _meta = <Object, Future<Meta>>{};
  final _suggestions = <Object, Future<TitleSuggestions>>{};
  GlobalKey<_QuickLookBodyState> _bodyKey = GlobalKey<_QuickLookBodyState>();
  int _visit = 0;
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
    final body = _bodyKey.currentState;
    final place = (offset: body?.offset ?? 0.0, entryId: body?.invokingEntry(p.id));
    setState(() {
      _places[_places.length - 1] = place;
      _places.add((offset: 0, entryId: null));
      _stack.add(p);
      _saveError = null;
      _visit++;
      _bodyKey = GlobalKey<_QuickLookBodyState>();
    });
    _focusAfterSwap(restore: false);
  }

  void _back() {
    if (_stack.length <= 1) return;
    setState(() {
      _stack.removeLast();
      _places.removeLast();
      _saveError = null;
      _visit++;
      _bodyKey = GlobalKey<_QuickLookBodyState>();
    });
    _focusAfterSwap(restore: true);
  }

  void _focusAfterSwap({required bool restore}) {
    final key = _bodyKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || key != _bodyKey) return;
      final body = key.currentState;
      if (restore) {
        body?.restoreFocus();
      } else {
        body?.focusPlay();
      }
    });
  }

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
    final safe = MediaQuery.viewPaddingOf(context);
    final overscan = context.tv && !device.desktop;
    final top = overscan ? math.max(0.0, FlickTv.insetV - safe.top) : 0.0;
    final right = overscan ? math.max(0.0, FlickTv.insetH - safe.right) : 0.0;
    final bottom = overscan ? math.max(0.0, FlickTv.insetV - safe.bottom) : 0.0;
    final bodyKey = _bodyKey;
    final place = _places.last;

    return ValueListenableBuilder<bool>(valueListenable: sagaStoryOrder, builder: (context, storyOrder, _) {
      Widget content = Stack(alignment: Alignment.topCenter, clipBehavior: Clip.none, children: [
        AnimatedSwitcher(
          duration: still ? Duration.zero : FlickTokens.artworkFadeDuration,
          switchInCurve: FlickTokens.curveIn, switchOutCurve: FlickTokens.curveOut,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter,
            clipBehavior: Clip.none, children: [...previous, ?current]),
          transitionBuilder: (child, animation) => _swap(child, animation, still),
          child: KeyedSubtree(key: ValueKey((previewKey(title), _visit)), child: FutureBuilder<Meta>(
            future: _metaFor(title),
            builder: (context, snapshot) => _QuickLookBody(
              key: bodyKey, title: title, meta: snapshot.data, failed: snapshot.hasError,
              depth: _stack.length - 1, initialOffset: place.offset, restoreEntryId: place.entryId,
              saga: saga, storyOrder: storyOrder, saveError: _saveError,
              suggestions: snapshot.hasData ? _suggestionsFor(title) : null,
              onPlay: () => _finish(QuickLookAction.play), onDetails: () => _finish(QuickLookAction.details),
              onRetry: _retry, onOrder: setSagaOrder, onOpen: _show, onToggleList: _toggleList,
            ),
          )),
        ),
        if (_stack.length > 1)
          Positioned(left: 12, top: top, child: _FocusLane(0, child: _QuietAction(
            label: 'Back to ${_stack[_stack.length - 2].name}', icon: Icons.arrow_back,
            iconOnly: true, onPressed: _back))),
      ]);
      // Reduced motion skips it: a zero-duration AnimatedSize re-dirties itself during its own layout.
      if (!context.tv && !still) {
        content = AnimatedSize(duration: FlickTokens.sheetDuration,
          curve: FlickTokens.curveIn, alignment: Alignment.topCenter, clipBehavior: Clip.none, child: content);
      }
      return PopScope(
        canPop: _stack.length == 1,
        onPopInvokedWithResult: (didPop, _) { if (!didPop) _back(); },
        child: Semantics(scopesRoute: true, namesRoute: true, explicitChildNodes: true,
          label: 'Quick look, ${title.name}',
          child: _QuickLookInsets(top: top, right: right, bottom: bottom,
            child: _QuickLookTraversal(child: content))),
      );
    });
  }

  /// Outgoing content cannot retain focus or receive a second activation.
  Widget _swap(Widget child, Animation<double> animation, bool still) => AnimatedBuilder(
    animation: animation, child: child, builder: (context, child) {
      final outgoing = animation.status == AnimationStatus.reverse || animation.status == AnimationStatus.dismissed;
      Widget content = child!;
      if (!still) {
        content = Opacity(opacity: animation.value,
          child: Transform.translate(offset: Offset(0, 8 * (1 - animation.value)), child: content));
        if (!context.tv && outgoing) {
          final sigma = (1 - animation.value) * 2;
          if (sigma > 0) {
            content = ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: content);
          }
        }
      }
      return ExcludeFocus(excluding: outgoing, child: IgnorePointer(ignoring: outgoing,
        child: ExcludeSemantics(excluding: outgoing, child: content)));
    });
}

class _QuickLookBody extends StatefulWidget {
  const _QuickLookBody({required this.title, required this.meta, required this.failed, required this.depth,
    required this.initialOffset, required this.restoreEntryId, required this.saga, required this.storyOrder,
    required this.saveError, required this.suggestions, required this.onPlay, required this.onDetails,
    required this.onRetry, required this.onOrder, required this.onOpen, required this.onToggleList, super.key});
  final MetaPreview title;
  final Meta? meta;
  final bool failed;
  final int depth;
  final double initialOffset;
  final String? restoreEntryId;
  final Saga? saga;
  final bool storyOrder;
  final String? saveError;
  final Future<TitleSuggestions>? suggestions;
  final VoidCallback onPlay, onDetails, onRetry;
  final ValueChanged<bool> onOrder;
  final ValueChanged<MetaPreview> onOpen;
  final Future<bool> Function() onToggleList;

  @override
  State<_QuickLookBody> createState() => _QuickLookBodyState();
}

class _QuickLookBodyState extends State<_QuickLookBody> {
  late final _scroll = ScrollController(initialScrollOffset: widget.initialOffset);
  final _playFocus = FocusNode(debugLabel: 'Quick Look Play');
  final _sagaKey = GlobalKey<_SagaStripState>();
  bool _restoring = false;

  double get offset => _scroll.hasClients ? _scroll.offset : widget.initialOffset;

  String? invokingEntry(String id) => widget.saga?.release.any((e) => e.id == id) == true ? id : null;

  void focusPlay() {
    if (mounted) _playFocus.requestFocus();
  }

  void _restoreOffset() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    _scroll.jumpTo(widget.initialOffset.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble());
  }

  void restoreFocus() {
    if (!mounted) return;
    _restoring = true;
    _restoreOffset();
    final id = widget.restoreEntryId;
    final strip = _sagaKey.currentState;
    if (id != null && strip != null) {
      strip.focusEntry(id, onFocused: _restoreOffset, onMissing: focusPlay);
    } else {
      focusPlay();
    }
  }

  @override
  void didUpdateWidget(_QuickLookBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_restoring && oldWidget.meta == null && widget.meta != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) restoreFocus(); });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _playFocus.dispose();
    super.dispose();
  }

  String get _playLabel {
    final m = widget.meta;
    if (m != null && m.type == 'series') {
      final v = videoToWatch(m, history.entries, watched: history.watchedLatestFirst);
      if (v?.season != null && v?.episode != null) return 'Play S${v!.season} E${v.episode}';
    }
    final title = widget.title;
    final at = history.position(title.type, title.id, scope: videoScope(title.id, title.scope));
    return at > Duration.zero ? 'Resume ${_clock(at)}' : 'Play';
  }

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final safe = MediaQuery.viewPaddingOf(context);
    final insets = _QuickLookInsets.of(context);
    final bodyStyle = (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary);
    final loading = widget.meta == null && !widget.failed;

    Widget content = ListenableBuilder(listenable: Listenable.merge([history, saved]),
      builder: (context, _) => ListView(
        controller: _scroll, primary: false, shrinkWrap: !tv, clipBehavior: Clip.none,
        padding: EdgeInsets.only(bottom: FlickTokens.pageGutter + insets.bottom), children: [
        _QuickLookHeader(title: widget.title, meta: widget.meta, hasBack: widget.depth > 0,
          saga: widget.saga, storyOrder: widget.storyOrder),
        Padding(padding: _gutter(context), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 8),
          _MetaFacts(title: widget.title, meta: widget.meta, loading: loading),
          const SizedBox(height: 8),
          if (widget.failed)
            _FocusLane(2, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 60),
              child: LayoutBuilder(builder: (context, constraints) {
                final noteWidth = _textWidth(context, "Couldn't load details.", bodyStyle);
                final retry = _QuietAction(label: 'Retry', onPressed: widget.onRetry);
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
          else if (widget.meta?.description case final d? when d.trim().isNotEmpty)
            _FadeUp(key: const ValueKey('description-loaded'), child: Text(
              d, maxLines: 3, overflow: TextOverflow.ellipsis, style: bodyStyle)),
          const SizedBox(height: 12),
          _FocusLane(1, child: _QuickLookActions(label: _playLabel, title: widget.title, playFocus: _playFocus,
            onPlay: widget.onPlay, onDetails: widget.onDetails, onToggleList: widget.onToggleList)),
          if (widget.saveError != null) ...[
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(widget.saveError!, style: bodyStyle)),
          ],
        ])),
        if (widget.saga case final s?) ...[
          const SizedBox(height: FlickTokens.sectionGap),
          SagaStrip(key: _sagaKey, saga: s, current: widget.title, storyOrder: widget.storyOrder,
            onOrder: widget.onOrder, onOpen: widget.onOpen),
        ],
        _Recommendations(future: widget.suggestions, pending: loading, saga: widget.saga, onOpen: widget.onOpen),
      ]));

    if (!tv) {
      // The kit owns the handle band and the sheet's surface.
      final available = math.max(0.0, MediaQuery.sizeOf(context).height * 0.85 - 48 - safe.bottom);
      content = ConstrainedBox(constraints: BoxConstraints(maxHeight: available), child: content);
    }
    return content;
  }
}

class _QuickLookHeader extends StatelessWidget {
  const _QuickLookHeader({required this.title, required this.meta, required this.hasBack,
    required this.saga, required this.storyOrder});
  final MetaPreview title;
  final Meta? meta;
  final bool hasBack;
  final Saga? saga;
  final bool storyOrder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final tv = context.tv;
    final insets = _QuickLookInsets.of(context);
    final titleStyle = (tv ? FlickTv.title : FlickText.detailTitle).copyWith(color: FlickTokens.textPrimary);
    final mono = _mono(context).copyWith(color: FlickTokens.textSecondary);
    final chrome = hasBack ? FlickTokens.minTouchTarget : 0.0;
    final contextTop = (tv ? 44.0 : 0.0) + chrome + insets.top;
    final contextHeight = saga != null ? math.max(_lineHeight(context, mono),
      MediaQuery.textScalerOf(context).scale(FlickTv.slashHeight)) : 0.0;
    final titleTop = contextTop + (saga == null ? 0 : contextHeight + 8);
    final posterTop = (tv ? 72.0 : 24.0) + chrome + insets.top;
    final titleWidth = math.max(0.0, constraints.maxWidth - FlickTokens.pageGutter - insets.right - 84);
    final titleLines = _wordLines(context, title.name, titleStyle, titleWidth, 3);
    final titleHeight = math.max(72.0, titleLines.length * _lineHeight(context, titleStyle));
    final height = math.max((tv ? 164.0 : 116.0) + chrome + insets.top,
      math.max(titleTop + titleHeight + 14, posterTop + 72 + 20));
    final poster = _nonEmpty(title.poster) ?? _nonEmpty(meta?.poster);
    final backdrop = _nonEmpty(meta?.background) ?? poster;
    final handle = tv ? 0.0 : 48.0;
    final entries = saga?.ordered(story: storyOrder);
    final index = entries?.indexWhere((e) => e.id == title.id) ?? -1;

    Widget artwork = Stack(fit: StackFit.expand, children: [
      ColoredBox(color: FlickTokens.surface1,
        child: backdrop == null ? null : NetImage(backdrop, fallback: poster, icon: false)),
      DecoratedBox(decoration: BoxDecoration(gradient: context.flick.scrimTop)),
      if (!tv) DecoratedBox(decoration: BoxDecoration(gradient: context.flick.scrimBottom)),
    ]);
    artwork = ShaderMask(blendMode: BlendMode.dstIn, shaderCallback: (bounds) => LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [FlickTokens.textPrimary, FlickTokens.textPrimary.withValues(alpha: 0)],
      stops: const [0.55, 1],
    ).createShader(bounds), child: artwork);

    return SizedBox(height: height, child: Stack(clipBehavior: Clip.none, children: [
      Positioned(left: 0, right: 0, top: 0, height: height + handle,
        child: IgnorePointer(child: ExcludeSemantics(
          child: Transform.translate(offset: Offset(0, -handle), child: artwork)))),
      Positioned(left: FlickTokens.pageGutter, top: posterTop, width: 48, height: 72,
        child: ExcludeSemantics(child: ClipRRect(borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
          child: poster == null ? const ColoredBox(color: FlickTokens.surface2) : NetImage(poster)))),
      if (saga != null)
        Positioned(left: 84, right: FlickTokens.pageGutter + insets.right,
          top: contextTop, height: contextHeight, child: ExcludeSemantics(child: Row(children: [
            const SlashMarker(),
            const SizedBox(width: 8),
            Expanded(child: Text(
              '${(index + 1).toString().padLeft(2, '0')} / ${entries!.length.toString().padLeft(2, '0')} · ${saga!.name}',
              maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: mono)),
          ]))),
      Positioned(left: 84, right: FlickTokens.pageGutter + insets.right, top: titleTop, height: titleHeight,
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
      ? _WordText(widget.name, style: widget.style, maxLines: 3)
      : _FadeUp(key: ValueKey(('logo', widget.url)),
          child: SizedBox.expand(child: FittedBox(fit: BoxFit.contain, alignment: Alignment.centerLeft,
            child: SizedBox.fromSize(size: _size, child: NetImage(widget.url!, icon: false)))))));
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

    if (loading) {
      return ConstrainedBox(constraints: BoxConstraints(minHeight: math.max(40.0, _lineHeight(context, style) * 2)),
        child: ExcludeSemantics(child: Wrap(
          spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (year != null) Text(year, style: style),
          const _Bone(width: 52, height: 12),
          const _Bone(width: 64, height: 12),
          Text(type, style: style),
        ])));
    }

    return _FadeUp(key: const ValueKey('facts-loaded'), child: LayoutBuilder(builder: (context, constraints) {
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
        maxLines: enlarged ? null : 2, overflow: enlarged ? TextOverflow.visible : TextOverflow.ellipsis, style: style));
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
  const _QuickLookActions({required this.label, required this.title, required this.playFocus,
    required this.onPlay, required this.onDetails, required this.onToggleList});
  final String label;
  final MetaPreview title;
  final FocusNode playFocus;
  final VoidCallback onPlay, onDetails;
  final Future<bool> Function() onToggleList;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final style = context.tv ? FlickTv.card : FlickText.button;
    final enlarged = MediaQuery.textScalerOf(context).scale(style.fontSize!) > style.fontSize!;
    final stacked = enlarged || constraints.maxWidth < 320 || _textWidth(context, label, style) + 52 > 140;
    final play = InitialFocus(child: _QuietAction(label: label, icon: Icons.play_arrow, focusNode: playFocus,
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
  const _QuietAction({required this.label, required this.onPressed, this.icon, this.focusNode,
    this.primary = false, this.autofocus = false, this.iconOnly = false});
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final FocusNode? focusNode;
  final bool primary, autofocus, iconOnly;
  @override
  State<_QuietAction> createState() => _QuietActionState();
}

class _QuietActionState extends State<_QuietAction> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_changed);
  }

  @override
  void didUpdateWidget(_QuietAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.focusNode ?? _own;
    if (old != _focus) {
      old?.removeListener(_changed);
      _focus.addListener(_changed);
    }
  }

  void _changed([Object? _]) { if (mounted) setState(() {}); }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_changed);
    _focus.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final focused = _focus.hasFocus && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final lifted = widget.primary && focused && !still;
    final fg = widget.primary ? context.flick.playFg : FlickTokens.textPrimary;
    final bg = widget.primary ? context.flick.playBg : FlickTokens.surface2;
    final style = (context.tv ? FlickTv.card : FlickText.button).copyWith(color: fg);

    return AnimatedScale(scale: lifted ? FlickTv.lift : 1,
      duration: still ? Duration.zero : FlickTv.liftDuration, curve: FlickTokens.curveIn,
      child: FocusFrame.button(focusNode: _focus, semanticLabel: widget.label, autofocus: widget.autofocus,
        iconOnly: widget.iconOnly, compact: false, onActivate: widget.onPressed,
        child: AnimatedContainer(duration: still ? Duration.zero : FlickTv.liftDuration,
          curve: FlickTokens.curveIn, decoration: BoxDecoration(color: bg,
            borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
            boxShadow: [if (lifted) FlickTv.liftShadow]),
          child: ConstrainedBox(constraints: const BoxConstraints(
            minWidth: FlickTokens.minTouchTarget, minHeight: FlickTokens.minTouchTarget),
            child: Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: widget.iconOnly ? 12 : 14),
              child: ExcludeSemantics(child: widget.iconOnly
                ? Icon(widget.icon, size: 24, color: fg)
                : Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (widget.icon != null) ...[
                      Icon(widget.icon, size: 20, color: fg),
                      const SizedBox(width: 8),
                    ],
                    Flexible(child: Text(widget.label, textAlign: TextAlign.center, style: style)),
                  ])))))));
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
      Widget rail = SizedBox(height: geometry.height(status: false), child: ListView.builder(
        primary: false, scrollDirection: Axis.horizontal, itemCount: count,
        padding: _railPadding(context, geometry.pad),
        itemBuilder: (context, i) => Padding(
          padding: EdgeInsets.only(right: i == count - 1 ? 0 : FlickTokens.railGap),
          child: loading ? _CellSkeleton(geometry: geometry) : _Cell(
            key: ValueKey(previewKey(others[i])), label: others[i].name,
            sub: others[i].releaseInfo, poster: others[i].poster, onTap: () => onOpen(others[i])),
        ),
      ));
      if (!loading) rail = _FadeUp(key: const ValueKey('recommendations-loaded'), child: rail);

      return _FocusLane(5, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: FlickTokens.sectionGap),
        Padding(padding: _gutter(context), child: Semantics(header: true, child: Text('More like this',
          style: (context.tv ? FlickTv.railHeading : FlickText.railHeading).copyWith(color: FlickTokens.textPrimary)))),
        const SizedBox(height: FlickTokens.railGap),
        rail,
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
  /// Failed requests are evicted so a later build can recover.
  static final _posters = <String, Future<String?>>{};

  final _nodes = <String, FocusNode>{};
  ScrollController? _scroll;
  Object? _scrollKey, _layoutKey;
  bool _recenter = false;
  int _centerVersion = 0;
  double _viewport = 0, _width = 88, _right = FlickTokens.pageGutter;
  bool _tv = false;

  ScrollController _controller(Object key, double offset) {
    if (key != _scrollKey) {
      _scroll?.dispose();
      _scroll = ScrollController(initialScrollOffset: offset.clamp(0, double.infinity));
      _scrollKey = key;
    }
    return _scroll!;
  }

  @override
  void didUpdateWidget(SagaStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storyOrder != widget.storyOrder || oldWidget.current.id != widget.current.id ||
        oldWidget.saga != widget.saga) {
      _recenter = true;
      _centerVersion++;
    }
  }

  @override
  void dispose() {
    _scroll?.dispose();
    for (final node in _nodes.values) { node.dispose(); }
    super.dispose();
  }

  Future<String?> _poster(SagaEntry e) => _posters.putIfAbsent(e.id, () =>
    addons.scopedMeta(e.type, e.id, null).then((m) => m.poster, onError: (Object _) {
      _posters.remove(e.id);
      return null;
    }));

  double _offsetFor(int index, int count) {
    final stride = _width + FlickTokens.railGap;
    final extent = count * _width + math.max(0, count - 1) * FlickTokens.railGap +
      FlickTokens.pageGutter + _right;
    final maximum = math.max(0.0, extent - _viewport);
    var offset = (index * stride - (_viewport - _width) / 2 + FlickTokens.pageGutter)
      .clamp(0.0, maximum).toDouble();

    if (_tv && offset > FlickTokens.pageGutter) {
      final phase = (offset - FlickTokens.pageGutter) % stride;
      if (phase > 0 && phase < _width) {
        final visible = _width - phase;
        final minimum = _width * 0.4;
        if (visible < minimum) {
          final hide = offset + visible;
          final reveal = offset - (minimum - visible);
          offset = hide <= maximum && visible <= minimum - visible ? hide : reveal;
        }
      }
    }
    return offset.clamp(0.0, maximum).toDouble();
  }

  void _scheduleCenter(double offset) {
    final version = _centerVersion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || version != _centerVersion || _scroll?.hasClients != true) return;
      final scroll = _scroll!;
      final target = offset.clamp(scroll.position.minScrollExtent, scroll.position.maxScrollExtent).toDouble();
      if ((scroll.offset - target).abs() < 0.5) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(target);
      } else {
        scroll.animateTo(target, duration: FlickTokens.stateDuration, curve: FlickTokens.curveIn);
      }
    });
  }

  void focusEntry(String id, {required VoidCallback onFocused, required VoidCallback onMissing}) {
    final entries = widget.saga.ordered(story: widget.storyOrder);
    final index = entries.indexWhere((e) => e.id == id);
    if (index < 0 || _scroll?.hasClients != true) {
      onMissing();
      return;
    }
    _centerVersion++;
    final node = _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'Saga $id'));
    final scroll = _scroll!;
    final offset = _offsetFor(index, entries.length)
      .clamp(scroll.position.minScrollExtent, scroll.position.maxScrollExtent).toDouble();
    scroll.jumpTo(offset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (node.context != null) {
        node.requestFocus();
        onFocused();
      } else {
        onMissing();
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: history, builder: (context, _) {
    final entries = widget.saga.ordered(story: widget.storyOrder);
    final index = entries.indexWhere((e) => e.id == widget.current.id);
    final next = index < 0 ? -1 : entries.indexWhere((e) => !titleWatched(_entryPreview(e), history), index + 1);
    final geometry = _RailGeometry(context);
    final headingStyle = (context.tv ? FlickTv.card : FlickText.cardTitle).copyWith(color: FlickTokens.textPrimary);
    final numberStyle = _mono(context).copyWith(color: FlickTokens.textSecondary);
    final count = '${(index + 1).toString().padLeft(2, '0')} / ${entries.length.toString().padLeft(2, '0')}';
    final hasOrder = widget.saga.story != null;

    Widget strip = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: _gutter(context), child: LayoutBuilder(builder: (context, constraints) {
        final fits = _textWidth(context, widget.saga.name, headingStyle) +
          _textWidth(context, count, numberStyle) + FlickTokens.railGap <= constraints.maxWidth;
        final heading = Semantics(header: true, child: Text(widget.saga.name, style: headingStyle));
        final position = Semantics(label: '${index + 1} of ${entries.length}', excludeSemantics: true,
          child: Text(count, style: numberStyle));
        return fits ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: heading),
          const SizedBox(width: FlickTokens.railGap),
          position,
        ]) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          heading,
          const SizedBox(height: 4),
          Align(alignment: Alignment.centerRight, child: position),
        ]);
      })),
      if (hasOrder) ...[
        const SizedBox(height: 8),
        Padding(padding: _gutter(context),
          child: _FocusLane(3, child: _SagaOrderSwitch(story: widget.storyOrder, onChanged: widget.onOrder))),
      ],
      const SizedBox(height: FlickTokens.railGap),
      _FocusLane(4, child: SizedBox(height: geometry.height(status: true),
        child: LayoutBuilder(builder: (context, constraints) {
          final padding = _railPadding(context, geometry.pad);
          final layoutKey = (constraints.maxWidth, geometry.width, padding.right);
          if (_layoutKey != null && layoutKey != _layoutKey) {
            _recenter = true;
            _centerVersion++;
          }
          _layoutKey = layoutKey;
          _viewport = constraints.maxWidth;
          _width = geometry.width;
          _right = padding.right;
          _tv = context.tv;
          final offset = _offsetFor(math.max(0, index), entries.length);
          final controller = _controller((widget.saga.name, widget.current.id), offset);
          if (_recenter) {
            _recenter = false;
            _scheduleCenter(offset);
          }

          return ListView.builder(
            key: ValueKey((widget.saga.name, widget.current.id)),
            controller: controller, primary: false, scrollDirection: Axis.horizontal, itemCount: entries.length,
            padding: padding,
            itemBuilder: (context, i) {
              final e = entries[i];
              final watched = titleWatched(_entryPreview(e), history);
              final state = [if (i == index) 'now', if (watched) 'watched', if (i == next) 'next'];
              final node = _nodes.putIfAbsent(e.id, () => FocusNode(debugLabel: 'Saga ${e.id}'));
              return Padding(key: ValueKey(i),
                padding: EdgeInsets.only(right: i == entries.length - 1 ? 0 : FlickTokens.railGap),
                child: FutureBuilder<String?>(future: _poster(e), builder: (context, snapshot) => _Cell(
                  contentKey: (widget.storyOrder, e.id), focusNode: node,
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
    : width = context.tv ? (MediaQuery.textScalerOf(context).scale(1) >= 1.2 ? 136 : 112) : 88,
      artwork = context.tv ? (MediaQuery.textScalerOf(context).scale(1) >= 1.2 ? 204 : 168) : 132,
      pad = context.tv ? FlickTv.gridPad : 8,
      captionGap = context.tv ? FlickTv.captionGap : 8,
      titleStyle = (context.tv ? FlickTv.card : FlickText.metadata).copyWith(color: FlickTokens.textPrimary),
      metaStyle = (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary),
      numberStyle = _mono(context).copyWith(color: FlickTokens.textPrimary),
      scaler = MediaQuery.textScalerOf(context) {
    // Whole pixels per line: text lays out on the pixel grid, so fractional reservations overflow by a hair at 1.3x.
    titleHeight = (scaler.scale(titleStyle.fontSize!) * titleStyle.height!).ceilToDouble() * 2;
    final line = (scaler.scale(metaStyle.fontSize!) * metaStyle.height!).ceilToDouble();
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
    this.next = false, this.series = false, this.semantics, this.onTap, this.focusNode, this.contentKey, super.key});
  final String label;
  final String? sub, poster, semantics;
  final int? number;
  final bool current, watched, next, series;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final Object? contentKey;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  bool _artFailed = false;

  @override
  void didUpdateWidget(_Cell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.poster != widget.poster || oldWidget.contentKey != widget.contentKey) _artFailed = false;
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

    final artwork = SizedBox(height: geometry.artwork, width: geometry.width,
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
                  return Align(alignment: Alignment.topLeft, child: _WordText(widget.label,
                    maxLines: lines, style: geometry.metaStyle.copyWith(color: FlickTokens.textPrimary)));
                })))
          else
            NetImage(poster, icon: false, onError: () {
              if (mounted && widget.poster == poster && !_artFailed) setState(() => _artFailed = true);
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
        ])));

    final captions = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(height: geometry.titleHeight,
        child: _WordText(widget.label, maxLines: 2, style: geometry.titleStyle)),
      const SizedBox(height: 4),
      SizedBox(height: geometry.factsHeight, child: Text.rich(facts, maxLines: 2, overflow: TextOverflow.ellipsis)),
      if (widget.number != null) ...[
        const SizedBox(height: 4),
        SizedBox(height: geometry.statusHeight, child: Align(alignment: Alignment.centerLeft,
          child: widget.current
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                const SlashMarker(),
                const SizedBox(width: 4),
                Flexible(child: Text('Now', style: geometry.metaStyle.copyWith(color: FlickTokens.textPrimary))),
              ])
            : widget.next ? Text('Next', style: geometry.metaStyle.copyWith(color: FlickTokens.textPrimary)) : null)),
      ],
    ]);

    return SizedBox(width: geometry.width, child: RevealArea(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        FocusFrame(focusNode: widget.focusNode, outline: true, lift: true, onActivate: widget.onTap,
          semanticLabel: widget.semantics ?? [widget.label, ?widget.sub].join(', '),
          child: PosterPress(onTap: widget.onTap, child: ExcludeSemantics(child: _CellCrossfade(
            identity: widget.contentKey ?? widget.label, child: artwork)))),
        SizedBox(height: geometry.captionGap),
        ExcludeSemantics(child: _CellCrossfade(identity: widget.contentKey ?? widget.label, child: captions)),
      ])));
  }
}

class _CellCrossfade extends StatelessWidget {
  const _CellCrossfade({required this.identity, required this.child});
  final Object identity;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.artworkFadeDuration,
    switchInCurve: FlickTokens.curveIn, switchOutCurve: FlickTokens.curveOut,
    layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
    child: KeyedSubtree(key: ValueKey(identity), child: child),
  );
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

/// 0.97 press on poster cards, driven by the InkWell so a scroll that wins the gesture releases it.
/// [onDown] runs on press-down (Home prefetches the title's metadata there).
class PosterPress extends StatefulWidget {
  const PosterPress({required this.onTap, required this.child, this.onDown, super.key});
  final VoidCallback? onTap, onDown;
  final Widget child;
  @override
  State<PosterPress> createState() => _PosterPressState();
}

class _PosterPressState extends State<PosterPress> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  void didUpdateWidget(PosterPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null) _down = false;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(scale: _down && !still ? 0.97 : 1,
      duration: still ? Duration.zero : FlickTokens.stateDuration, curve: FlickTokens.curveIn,
      child: InkWell(onTap: widget.onTap, canRequestFocus: false, excludeFromSemantics: true,
        borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
        onTapDown: widget.onTap == null ? null : (_) { _set(true); widget.onDown?.call(); },
        onTapUp: widget.onTap == null ? null : (_) => _set(false),
        onTapCancel: widget.onTap == null ? null : () => _set(false),
        child: widget.child));
  }
}

/// One entrance for newly resolved content.
class _FadeUp extends StatelessWidget {
  const _FadeUp({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: still ? Duration.zero : FlickTokens.artworkFadeDuration,
      curve: FlickTokens.curveIn,
      child: child,
      builder: (context, value, child) => Opacity(opacity: still ? 1 : value,
        child: Transform.translate(offset: Offset(0, still ? 0 : 8 * (1 - value)), child: child)),
    );
  }
}

/// Break between words; oversized words ellipsize on their own line.
class _WordText extends StatelessWidget {
  const _WordText(this.text, {required this.style, required this.maxLines});
  final String text;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final lines = _wordLines(context, text, style, constraints.maxWidth, maxLines);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final line in lines)
        Text(line, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: style),
    ]);
  });
}

List<String> _wordLines(BuildContext context, String text, TextStyle style, double width, int maximum) {
  final words = text.trim().split(RegExp(r'\s+'));
  final lines = <String>[];
  var line = '';
  for (var i = 0; i < words.length; i++) {
    final candidate = line.isEmpty ? words[i] : '$line ${words[i]}';
    if (line.isNotEmpty && _textWidth(context, candidate, style) > width) {
      if (lines.length == maximum - 1) {
        lines.add('$line …');
        return lines;
      }
      lines.add(line);
      line = words[i];
    } else {
      line = candidate;
    }
  }
  if (line.isNotEmpty) lines.add(line);
  return lines;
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

/// Insets belong to content, never the full-bleed artwork.
class _QuickLookInsets extends InheritedWidget {
  const _QuickLookInsets({required this.top, required this.right, required this.bottom, required super.child});
  final double top, right, bottom;

  static ({double top, double right, double bottom}) of(BuildContext context) {
    final insets = context.dependOnInheritedWidgetOfExactType<_QuickLookInsets>();
    return (top: insets?.top ?? 0, right: insets?.right ?? 0, bottom: insets?.bottom ?? 0);
  }

  @override
  bool updateShouldNotify(_QuickLookInsets oldWidget) =>
    top != oldWidget.top || right != oldWidget.right || bottom != oldWidget.bottom;
}

EdgeInsets _gutter(BuildContext context) => EdgeInsets.only(
  left: FlickTokens.pageGutter, right: FlickTokens.pageGutter + _QuickLookInsets.of(context).right);

EdgeInsets _railPadding(BuildContext context, double vertical) => EdgeInsets.only(
  left: FlickTokens.pageGutter, right: FlickTokens.pageGutter + _QuickLookInsets.of(context).right,
  top: vertical, bottom: vertical);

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
