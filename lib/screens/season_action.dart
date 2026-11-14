import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/download_button.dart' show DownloadRing;
import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../season_download.dart' show DownloadQuality;
import '../theme.dart';

enum SeasonPhase {
  idle,
  searching,
  waiting,
  done,
  partial,
  stopped,
  storageFull,
  downloaded,
  downloading,
  busy,
}

typedef SeasonView = ({
  SeasonPhase phase,
  int season,
  int eligible,
  int found,
  int total,
  int queued,
  int failed,
  int? busySeason,
});

String _seasonName(int season) =>
    season == 0 ? 'Specials' : 'season $season';

String _episodeCount(int count) =>
    '$count ${count == 1 ? 'episode' : 'episodes'}';

String seasonStatus(SeasonView view) => switch (view.phase) {
      SeasonPhase.idle => '${_episodeCount(view.eligible)} to download',
      SeasonPhase.searching =>
        'Finding releases · ${view.found} of ${view.total}',
      SeasonPhase.waiting => 'Waiting for connection',
      SeasonPhase.done => '${view.queued} queued',
      SeasonPhase.partial => view.queued == 0
          ? "Couldn't add this season"
          : '${view.queued} queued · ${view.failed} not found',
      SeasonPhase.stopped => '${view.queued} queued · stopped',
      SeasonPhase.storageFull => 'Storage full · ${view.queued} queued',
      SeasonPhase.downloaded => 'Season downloaded',
      SeasonPhase.downloading => 'Season downloading',
      SeasonPhase.busy => view.busySeason == null
          ? 'Finishing another season'
          : 'Finishing ${_seasonName(view.busySeason!)}',
    };

String? seasonActionLabel(SeasonView view) => switch (view.phase) {
      SeasonPhase.idle => 'Download',
      SeasonPhase.searching || SeasonPhase.waiting => 'Stop',
      SeasonPhase.done ||
      SeasonPhase.storageFull ||
      SeasonPhase.downloading =>
        'Downloads',
      SeasonPhase.partial => 'Try again',
      SeasonPhase.stopped => 'Continue',
      SeasonPhase.downloaded || SeasonPhase.busy => null,
    };

String? seasonActionSemantics(SeasonView view) => switch (view.phase) {
      SeasonPhase.idle =>
        'Download ${_seasonName(view.season)}, ${_episodeCount(view.eligible)}',
      SeasonPhase.searching || SeasonPhase.waiting => 'Stop finding releases',
      SeasonPhase.done ||
      SeasonPhase.storageFull ||
      SeasonPhase.downloading =>
        'Open Downloads',
      SeasonPhase.partial => 'Try again, ${_episodeCount(view.failed)}',
      SeasonPhase.stopped => 'Continue, ${_episodeCount(view.eligible)}',
      SeasonPhase.downloaded || SeasonPhase.busy => null,
    };

bool _running(SeasonPhase phase) =>
    phase == SeasonPhase.searching || phase == SeasonPhase.waiting;

bool _terminal(SeasonPhase phase) => switch (phase) {
      SeasonPhase.done ||
      SeasonPhase.partial ||
      SeasonPhase.stopped ||
      SeasonPhase.storageFull ||
      SeasonPhase.downloaded ||
      SeasonPhase.downloading =>
        true,
      _ => false,
    };

bool _failure(SeasonPhase phase) =>
    phase == SeasonPhase.partial || phase == SeasonPhase.storageFull;

Duration _duration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : FlickTokens.stateDuration;

TextStyle _actionStyle(BuildContext context) =>
    (context.tv ? FlickTv.body : FlickText.button).copyWith(
      fontWeight: FontWeight.w700,
      color: FlickTokens.textPrimary,
    );

TextPainter _measure(
  BuildContext context,
  InlineSpan text, {
  double maxWidth = double.infinity,
}) =>
    TextPainter(
      text: text,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: maxWidth);

/// Keep the rendered text identical to seasonStatus, with telemetry in mono.
TextSpan _statusSpan(SeasonView view, TextStyle style) {
  final dataStyle = monoStyle.copyWith(
    fontSize: style.fontSize,
    height: style.height,
    color: style.color,
  );

  TextSpan words(String text) => TextSpan(text: text);
  TextSpan data(String text) => TextSpan(text: text, style: dataStyle);

  final children = switch (view.phase) {
    SeasonPhase.idle => [
        data('${view.eligible}'),
        words(' ${view.eligible == 1 ? 'episode' : 'episodes'} to download'),
      ],
    SeasonPhase.searching => [
        words('Finding releases · '),
        data('${view.found} of ${view.total}'),
      ],
    SeasonPhase.done => [
        data('${view.queued} queued'),
      ],
    SeasonPhase.partial when view.queued > 0 => [
        data('${view.queued} queued'),
        words(' · '),
        data('${view.failed} not found'),
      ],
    SeasonPhase.stopped => [
        data('${view.queued} queued'),
        words(' · stopped'),
      ],
    SeasonPhase.storageFull => [
        words('Storage full · '),
        data('${view.queued} queued'),
      ],
    _ => [words(seasonStatus(view))],
  };

  return TextSpan(style: style, children: children);
}

/// Measure all phases using the same rich text that is actually rendered.
/// The upper count keeps search ticks from changing the reserved geometry.
List<SeasonView> _statusSamples(SeasonView view) {
  final count = [
    view.eligible,
    view.total,
    view.found,
    view.queued,
    view.failed,
  ].reduce((a, b) => math.max(a, b));

  return [
    view,
    for (final phase in SeasonPhase.values)
      (
        phase: phase,
        season: view.season,
        eligible: count,
        found: count,
        total: count,
        queued: count,
        failed: count,
        busySeason: view.busySeason,
      ),
    (
      phase: SeasonPhase.partial,
      season: view.season,
      eligible: count,
      found: count,
      total: count,
      queued: 0,
      failed: count,
      busySeason: view.busySeason,
    ),
  ];
}

double _slashWidth(BuildContext context) {
  final height = MediaQuery.textScalerOf(context).scale(FlickTv.slashHeight);
  final lean =
      FlickTv.slashHeight * math.tan(FlickTv.slashLean * math.pi / 180);
  return (FlickTv.slashWidth + lean) * height / FlickTv.slashHeight;
}

class SeasonAction extends StatelessWidget {
  const SeasonAction(this.view, {required this.onAction, super.key});

  final SeasonView view;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) =>
      _SeasonRow(view: view, onAction: onAction);
}

class _SeasonRow extends StatefulWidget {
  const _SeasonRow({required this.view, required this.onAction});

  final SeasonView view;
  final VoidCallback? onAction;

  @override
  State<_SeasonRow> createState() => _SeasonRowState();
}

class _SeasonRowState extends State<_SeasonRow> {
  late bool _announce = widget.view.phase == SeasonPhase.searching;

  @override
  void didUpdateWidget(covariant _SeasonRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.view;
    final next = widget.view;
    final changed = previous.phase != next.phase ||
        previous.season != next.season;

    _announce = changed &&
        ((next.phase == SeasonPhase.searching &&
                (!_running(previous.phase) ||
                    previous.season != next.season)) ||
            (_running(previous.phase) && _terminal(next.phase)) ||
            _failure(next.phase));
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final tv = context.tv;
    final style = (tv ? FlickTv.body : FlickText.body).copyWith(
      color: FlickTokens.textPrimary,
    );
    final label = seasonActionLabel(view);
    final action = label == null ? null : widget.onAction;

    var actionWidth = FlickTokens.minTouchTarget;
    for (final text in [
      'Download',
      'Downloads',
      'Try again',
      'Continue',
      'Stop',
    ]) {
      final painter = _measure(
        context,
        TextSpan(text: text, style: _actionStyle(context)),
      );
      final markerWidth = text == 'Download' || tv
          ? _slashWidth(context) + FlickTokens.grid * 2
          : 0.0;
      actionWidth = math.max(actionWidth, painter.width + markerWidth);
      painter.dispose();
    }
    actionWidth = actionWidth.ceilToDouble();

    return LayoutBuilder(
      builder: (context, constraints) {
        const iconWidth = FlickTokens.grid * 6;
        const iconGap = FlickTokens.grid * 2;
        final actionGap = FlickTokens.grid * (tv ? 4 : 2);
        final fixedWidth = iconWidth + iconGap + actionGap + actionWidth;
        final availableStatus = math.max(
          FlickTokens.grid,
          constraints.maxWidth - fixedWidth,
        );

        var longestWidth = 0.0;
        var tallestStatus = 0.0;
        for (final sample in _statusSamples(view)) {
          final span = _statusSpan(sample, style);
          final natural = _measure(context, span);
          longestWidth = math.max(longestWidth, natural.width);
          natural.dispose();

          final wrapped = _measure(
            context,
            span,
            maxWidth: availableStatus,
          );
          tallestStatus = math.max(tallestStatus, wrapped.height);
          wrapped.dispose();
        }

        final height = math.max(
          FlickTokens.minTouchTarget + FlickTokens.grid * 2,
          tallestStatus + FlickTokens.grid * 4,
        );
        final statusWidth = tv
            ? math.min(availableStatus, longestWidth.ceilToDouble())
            : availableStatus;
        final width = fixedWidth + statusWidth;

        final content = SizedBox(
          width: width,
          height: height,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: FlickTokens.outline,
                  width: 0,
                ),
              ),
            ),
            child: AnimatedSwitcher(
              duration: _duration(context),
              switchInCurve: FlickTokens.curveIn,
              switchOutCurve: FlickTokens.curveOut,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: child,
              ),
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [
                  for (final child in previous)
                    IgnorePointer(
                      child: ExcludeFocus(
                        child: ExcludeSemantics(child: child),
                      ),
                    ),
                  ?current,
                ],
              ),
              child: _PhaseContent(
                key: ValueKey(view.phase),
                view: view,
                onAction: action,
                actionWidth: actionWidth,
                statusWidth: statusWidth,
                style: style,
              ),
            ),
          ),
        );

        final control = tv
            ? ExcludeFocus(
                excluding: action == null,
                child: FocusFrame.button(
                  semanticLabel: seasonActionSemantics(view),
                  onActivate: action,
                  child: ExcludeSemantics(child: content),
                ),
              )
            : content;

        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: seasonStatus(view),
            liveRegion: _announce,
            child: control,
          ),
        );
      },
    );
  }
}

class _PhaseContent extends StatelessWidget {
  const _PhaseContent({
    required this.view,
    required this.onAction,
    required this.actionWidth,
    required this.statusWidth,
    required this.style,
    super.key,
  });

  final SeasonView view;
  final VoidCallback? onAction;
  final double actionWidth;
  final double statusWidth;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final label = seasonActionLabel(view);
    final color = switch (view.phase) {
      SeasonPhase.done || SeasonPhase.downloaded => context.flick.success,
      SeasonPhase.partial || SeasonPhase.storageFull => context.flick.warning,
      _ => FlickTokens.textSecondary,
    };
    final icon = switch (view.phase) {
      SeasonPhase.done || SeasonPhase.downloaded => Icons.check_rounded,
      SeasonPhase.partial || SeasonPhase.storageFull =>
        Icons.priority_high_rounded,
      SeasonPhase.waiting => Icons.wifi_off_rounded,
      SeasonPhase.stopped => Icons.pause_rounded,
      SeasonPhase.busy ||
      SeasonPhase.searching ||
      SeasonPhase.downloading =>
        Icons.south_rounded,
      SeasonPhase.idle => Icons.file_download_outlined,
    };
    final progress = view.total <= 0
        ? 0.0
        : (view.found / view.total).clamp(0.0, 1.0).toDouble();

    return Row(
      children: [
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: FlickTokens.grid * 6,
            child: view.phase == SeasonPhase.searching
                ? TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: progress, end: progress),
                    duration: _duration(context),
                    curve: FlickTokens.curveIn,
                    builder: (context, value, _) => CustomPaint(
                      painter: DownloadRing(
                        progress: value,
                        color: context.flick.progress,
                      ),
                      child: Icon(
                        Icons.south_rounded,
                        size: FlickTokens.grid * 4,
                        color: FlickTokens.textSecondary,
                      ),
                    ),
                  )
                : Icon(
                    icon,
                    size: FlickTokens.grid * 6,
                    color: color,
                  ),
          ),
        ),
        const SizedBox(width: FlickTokens.grid * 2),
        SizedBox(
          width: statusWidth,
          child: ExcludeSemantics(
            child: Text.rich(
              _statusSpan(
                view,
                style.copyWith(
                  color: view.phase == SeasonPhase.busy
                      ? FlickTokens.textSecondary
                      : FlickTokens.textPrimary,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: FlickTokens.grid * (tv ? 4 : 2)),
        SizedBox(
          width: actionWidth,
          child: label == null
              ? null
              : tv
                  ? _ButtonFace(
                      label: label,
                      enabled: onAction != null,
                      textOnly: true,
                      marked: view.phase == SeasonPhase.idle,
                    )
                  : _PressButton(
                      label: label,
                      semanticsLabel: seasonActionSemantics(view),
                      onPressed: onAction,
                      textOnly: true,
                      marked: view.phase == SeasonPhase.idle,
                    ),
        ),
      ],
    );
  }
}

class _ButtonFace extends StatelessWidget {
  const _ButtonFace({
    required this.label,
    required this.enabled,
    this.primary = false,
    this.textOnly = false,
    this.marked = false,
  });

  final String label;
  final bool enabled;
  final bool primary;
  final bool textOnly;
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final labelStyle = textOnly
        ? _actionStyle(context)
        : (context.tv ? FlickTv.body : FlickText.button).copyWith(
            fontWeight: FontWeight.w700,
            color: !enabled
                ? FlickTokens.textSecondary
                : primary
                    ? FlickTokens.onAccent
                    : FlickTokens.textPrimary,
          );

    final labelWidget = Text(
      label,
      textAlign: textOnly
          ? context.tv
              ? TextAlign.start
              : TextAlign.end
          : TextAlign.center,
      style: labelStyle,
    );

    final text = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: FlickTokens.minTouchTarget,
        minWidth: FlickTokens.minTouchTarget,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: textOnly ? 0 : FlickTokens.railGap,
          vertical: FlickTokens.grid * 2,
        ),
        child: Align(
          alignment: textOnly
              ? context.tv
                  ? AlignmentDirectional.centerStart
                  : AlignmentDirectional.centerEnd
              : Alignment.center,
          widthFactor: 1,
          heightFactor: 1,
          child: marked || (textOnly && context.tv)
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: _slashWidth(context),
                      child: marked ? const ExcludeSemantics(child: SlashMarker()) : null,
                    ),
                    const SizedBox(width: FlickTokens.grid * 2),
                    Flexible(child: labelWidget),
                  ],
                )
              : labelWidget,
        ),
      ),
    );

    if (textOnly) return text;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: primary && enabled
            ? FlickTokens.accent
            : FlickTokens.surface2,
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
      ),
      child: text,
    );
  }
}

class _PressButton extends StatefulWidget {
  const _PressButton({
    required this.label,
    required this.onPressed,
    this.semanticsLabel,
    this.primary = false,
    this.textOnly = false,
    this.marked = false,
  });

  final String label;
  final String? semanticsLabel;
  final VoidCallback? onPressed;
  final bool primary;
  final bool textOnly;
  final bool marked;

  @override
  State<_PressButton> createState() => _PressButtonState();
}

class _PressButtonState extends State<_PressButton> {
  bool _down = false;

  @override
  void didUpdateWidget(covariant _PressButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null) _down = false;
  }

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        enabled: widget.onPressed != null,
        label: widget.semanticsLabel ?? widget.label,
        onTap: widget.onPressed,
        excludeSemantics: true,
        child: AnimatedScale(
          scale: _down && !MediaQuery.disableAnimationsOf(context) ? 0.97 : 1,
          duration: _duration(context),
          curve: FlickTokens.curveIn,
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              excludeFromSemantics: true,
              onTap: widget.onPressed,
              onHighlightChanged: (down) {
                if (_down != down) setState(() => _down = down);
              },
              child: _ButtonFace(
                label: widget.label,
                enabled: widget.onPressed != null,
                primary: widget.primary,
                textOnly: widget.textOnly,
                marked: widget.marked,
              ),
            ),
          ),
        ),
      );
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    if (!context.tv) {
      return _PressButton(
        label: label,
        onPressed: onPressed,
        primary: primary,
      );
    }

    return ExcludeFocus(
      excluding: onPressed == null,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        child: FocusFrame.button(
          semanticLabel: label,
          onActivate: onPressed,
          autofocus: autofocus && onPressed != null,
          child: ExcludeSemantics(
            child: _ButtonFace(
              label: label,
              enabled: onPressed != null,
              primary: primary,
            ),
          ),
        ),
      ),
    );
  }
}

Future<DownloadQuality?> showSeasonSheet(
  BuildContext context, {
  required int season,
  required int episodes,
  required int eligible,
  required DownloadQuality quality,
  required Future<void> Function(DownloadQuality) save,
}) async {
  final returnFocus = FocusManager.instance.primaryFocus;
  try {
    return await showFlickSheet<DownloadQuality>(
      context,
      (_) => _SeasonSheet(
        season: season,
        episodes: episodes,
        eligible: eligible,
        quality: quality,
        save: save,
      ),
    );
  } finally {
    if (context.mounted &&
        returnFocus != null &&
        returnFocus.context != null &&
        returnFocus.canRequestFocus) {
      returnFocus.requestFocus();
    }
  }
}

class _SeasonSheet extends StatefulWidget {
  const _SeasonSheet({
    required this.season,
    required this.episodes,
    required this.eligible,
    required this.quality,
    required this.save,
  });

  final int season;
  final int episodes;
  final int eligible;
  final DownloadQuality quality;
  final Future<void> Function(DownloadQuality) save;

  @override
  State<_SeasonSheet> createState() => _SeasonSheetState();
}

class _SeasonSheetState extends State<_SeasonSheet> {
  late DownloadQuality _quality = widget.quality;
  bool _saving = false;
  String? _saveError;

  Future<void> _choose(DownloadQuality quality) async {
    if (_saving || quality == _quality) return;
    final previous = _quality;
    setState(() {
      _quality = quality;
      _saving = true;
      _saveError = null;
    });

    try {
      await widget.save(quality);
      if (!mounted) return;
      setState(() => _saving = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _quality = previous;
        _saving = false;
        _saveError = "Couldn't save quality. Still ${previous.label}.";
      });
    }
  }

  void _confirm() {
    if (widget.eligible <= 0 || _saving) return;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(_quality);
  }

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final skipped =
        (widget.episodes - widget.eligible).clamp(0, widget.episodes);
    final hasEligible = widget.eligible > 0;
    final meta = (tv ? FlickTv.meta : FlickText.metadata).copyWith(
      color: FlickTokens.textSecondary,
    );
    final countLine = skipped == 0
        ? _episodeCount(widget.episodes)
        : '${_episodeCount(widget.episodes)} · '
            '$skipped already here or downloading';

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(FlickTokens.pageGutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Download ${_seasonName(widget.season)}',
                  style: (tv ? FlickTv.page : FlickText.pageTitle).copyWith(
                    color: FlickTokens.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: FlickTokens.grid * 2),
              Text(countLine, style: meta),
              const SizedBox(height: FlickTokens.grid * 4),
              if (hasEligible) ...[
                Text(
                  'Quality',
                  style: (tv ? FlickTv.card : FlickText.cardTitle).copyWith(
                    color: FlickTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: FlickTokens.grid * 2),
                for (final quality in DownloadQuality.values)
                  _QualityOption(
                    quality: quality,
                    selected: quality == _quality,
                    onSelect: _saving ? null : () => _choose(quality),
                  ),
                if (_saveError != null) ...[
                  const SizedBox(height: FlickTokens.grid * 2),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    label: _saveError,
                    child: ExcludeSemantics(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: FlickTokens.grid * 4,
                            color: context.flick.danger,
                          ),
                          const SizedBox(width: FlickTokens.grid * 2),
                          Expanded(
                            child: Text(_saveError!, style: meta),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: FlickTokens.railGap),
                Text(
                  'Closing this page stops the search',
                  style: meta,
                ),
                const SizedBox(height: FlickTokens.grid * 4),
                Row(
                  children: [
                    Expanded(
                      child: _SheetButton(
                        label: 'Download ${_episodeCount(widget.eligible)}',
                        onPressed: _saving ? null : _confirm,
                        primary: true,
                        autofocus: true,
                      ),
                    ),
                    const SizedBox(width: FlickTokens.grid * 2),
                    _SheetButton(
                      label: 'Cancel',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.check_rounded,
                        size: FlickTokens.grid * 6,
                        color: context.flick.success,
                      ),
                    ),
                    const SizedBox(width: FlickTokens.grid * 2),
                    Expanded(
                      child: Text(
                        'Nothing left to download',
                        style: (tv ? FlickTv.body : FlickText.body).copyWith(
                          color: FlickTokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FlickTokens.grid * 4),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _SheetButton(
                    label: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    autofocus: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QualityOption extends StatelessWidget {
  const _QualityOption({
    required this.quality,
    required this.selected,
    required this.onSelect,
  });

  final DownloadQuality quality;
  final bool selected;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final style = tv ? FlickTv.body : FlickText.body;
    final face = ColoredBox(
      color: selected ? FlickTokens.surface2 : FlickTokens.surface1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: FlickTokens.minTouchTarget,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FlickTokens.railGap,
            vertical: FlickTokens.grid * 2,
          ),
          child: Row(
            children: [
              SizedBox(
                width: _slashWidth(context),
                child: selected
                    ? const Center(child: SlashMarker())
                    : null,
              ),
              const SizedBox(width: FlickTokens.grid * 2),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: quality.label,
                        style: style.copyWith(
                          color: FlickTokens.textPrimary,
                          fontWeight: selected
                              ? FlickText.button.fontWeight
                              : style.fontWeight,
                        ),
                      ),
                      TextSpan(
                        text: ' · up to ${quality.cap}',
                        style: style.copyWith(
                          color: FlickTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      selected: selected,
      enabled: onSelect != null,
      inMutuallyExclusiveGroup: true,
      child: tv
          ? FocusFrame.button(
              radius: 0,
              semanticLabel: quality.full,
              onActivate: onSelect,
              child: ExcludeSemantics(child: face),
            )
          : Semantics(
              button: true,
              label: quality.full,
              onTap: onSelect,
              excludeSemantics: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  excludeFromSemantics: true,
                  onTap: onSelect,
                  child: face,
                ),
              ),
            ),
    );
  }
}
