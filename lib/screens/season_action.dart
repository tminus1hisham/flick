import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/focus.dart';
import '../kit/progress.dart';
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

String seasonStatus(SeasonView view) => switch (view.phase) {
      SeasonPhase.idle => 'Download ${_seasonName(view.season)}',
      SeasonPhase.searching =>
        'Finding releases · ${view.found} of ${view.total}',
      SeasonPhase.waiting => 'Waiting for connection',
      SeasonPhase.done => '${view.queued} queued',
      SeasonPhase.partial => view.queued == 0
          ? "Couldn't add this season"
          : "${view.queued} queued · ${view.failed} couldn't be added",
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

String _episodeCount(int count) =>
    '$count ${count == 1 ? 'episode' : 'episodes'}';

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
  bool _announce = false;

  @override
  void didUpdateWidget(covariant _SeasonRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view.season != widget.view.season) {
      _announce = false;
    } else if (oldWidget.view.phase != widget.view.phase) {
      _announce = _running(oldWidget.view.phase) &&
          _terminal(widget.view.phase);
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final tv = context.tv;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final style = tv ? FlickTv.body : FlickText.body;
    final textHeight = MediaQuery.textScalerOf(context)
            .scale(style.fontSize!) *
        style.height!;
    final height = math.max(
      FlickTokens.minTouchTarget + FlickTokens.grid * 2,
      textHeight * 2 + FlickTokens.railGap * 2 + FlickTokens.grid * 2,
    );
    final label = seasonActionLabel(view);
    final spoken = seasonActionSemantics(view);
    final action = label == null ? null : widget.onAction;
    final color = switch (view.phase) {
      SeasonPhase.done || SeasonPhase.downloaded => context.flick.success,
      SeasonPhase.partial || SeasonPhase.storageFull => context.flick.warning,
      SeasonPhase.idle || SeasonPhase.searching => context.flick.progress,
      _ => FlickTokens.textSecondary,
    };
    final icon = switch (view.phase) {
      SeasonPhase.done || SeasonPhase.downloaded => Icons.check_rounded,
      SeasonPhase.partial || SeasonPhase.storageFull =>
        Icons.priority_high_rounded,
      SeasonPhase.waiting => Icons.wifi_off_rounded,
      SeasonPhase.stopped => Icons.pause_rounded,
      SeasonPhase.busy => Icons.more_horiz_rounded,
      SeasonPhase.searching || SeasonPhase.downloading => Icons.south_rounded,
      SeasonPhase.idle => Icons.file_download_outlined,
    };

    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: FlickTokens.surface1,
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
        border: Border.all(
          color: FlickTokens.outline.withValues(alpha: 0.55),
        ),
      ),
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FlickTokens.railGap,
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: FlickTokens.grid * 6,
                  color: color,
                ),
              ),
              const SizedBox(width: FlickTokens.grid * 2),
              Expanded(
                child: ExcludeSemantics(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (view.phase == SeasonPhase.searching)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: FlickTokens.grid * 2,
                          child: FlickProgress(
                            value: view.total <= 0
                                ? 0
                                : (view.found / view.total)
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                            color: context.flick.progress,
                          ),
                        ),
                      Center(
                        child: AnimatedSwitcher(
                          duration: reduced
                              ? Duration.zero
                              : FlickTokens.stateDuration,
                          switchInCurve: FlickTokens.curveIn,
                          switchOutCurve: FlickTokens.curveOut,
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              for (final child in previous)
                                ExcludeSemantics(child: child),
                              ?current,
                            ],
                          ),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                          child: SizedBox(
                            key: ValueKey(view.phase),
                            width: double.infinity,
                            child: Text(
                              seasonStatus(view),
                              style: style.copyWith(
                                color: view.phase == SeasonPhase.busy
                                    ? FlickTokens.textSecondary
                                    : FlickTokens.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (label != null) ...[
                const SizedBox(width: FlickTokens.grid * 2),
                if (tv)
                  ExcludeSemantics(
                    child: _ActionFace(label: label, enabled: action != null),
                  )
                else
                  _PressButton(
                    label: label,
                    semanticsLabel: spoken!,
                    onPressed: action,
                  ),
              ],
            ],
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: seasonStatus(view),
      // The status owns this node; actions have separate semantics below.
      // Count updates keep this false throughout a running search.
      liveRegion: _announce,
      child: tv
          ? FocusFrame.button(
              semanticLabel: spoken,
              onActivate: action,
              child: content,
            )
          : content,
    );
  }
}

class _ActionFace extends StatelessWidget {
  const _ActionFace({
    required this.label,
    required this.enabled,
    this.primary = false,
  });

  final String label;
  final bool enabled;
  final bool primary;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: primary && enabled
              ? FlickTokens.accent
              : FlickTokens.surface2,
          borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: FlickTokens.minTouchTarget,
            minWidth: FlickTokens.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FlickTokens.railGap,
              vertical: FlickTokens.grid * 2,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: (context.tv ? FlickTv.body : FlickText.button).copyWith(
                  color: !enabled
                      ? FlickTokens.textSecondary
                      : primary
                          ? FlickTokens.onAccent
                          : FlickTokens.textPrimary,
                ),
              ),
            ),
          ),
        ),
      );
}

class _PressButton extends StatefulWidget {
  const _PressButton({
    required this.label,
    required this.onPressed,
    this.semanticsLabel,
    this.primary = false,
  });

  final String label;
  final String? semanticsLabel;
  final VoidCallback? onPressed;
  final bool primary;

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
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      button: true,
      enabled: widget.onPressed != null,
      label: widget.semanticsLabel ?? widget.label,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: _down && !reduced ? 0.97 : 1,
        duration: reduced ? Duration.zero : FlickTokens.stateDuration,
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
            child: _ActionFace(
              label: widget.label,
              enabled: widget.onPressed != null,
              primary: widget.primary,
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
      ),
    );
  } finally {
    if (context.mounted &&
        returnFocus?.context != null &&
        returnFocus!.canRequestFocus) {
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
  });

  final int season;
  final int episodes;
  final int eligible;
  final DownloadQuality quality;

  @override
  State<_SeasonSheet> createState() => _SeasonSheetState();
}

class _SeasonSheetState extends State<_SeasonSheet> {
  late DownloadQuality _quality = widget.quality;

  void _confirm() {
    if (widget.eligible <= 0) return;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(_quality);
  }

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final skipped =
        (widget.episodes - widget.eligible).clamp(0, widget.episodes);
    final canConfirm = widget.eligible > 0;
    final buttonLabel = 'Download ${_episodeCount(widget.eligible)}';
    final countLine = skipped == 0
        ? _episodeCount(widget.episodes)
        : '${_episodeCount(widget.episodes)} · '
            '$skipped already here or downloading';

    Widget confirm;
    if (tv) {
      confirm = canConfirm
          ? TvActionButton(
              buttonLabel,
              onActivate: _confirm,
              primary: true,
              autofocus: true,
            )
          : FocusFrame.button(
              semanticLabel: buttonLabel,
              onActivate: null,
              autofocus: true,
              child: ExcludeSemantics(
                child: _ActionFace(
                  label: buttonLabel,
                  enabled: false,
                  primary: true,
                ),
              ),
            );
    } else {
      confirm = _PressButton(
        label: buttonLabel,
        onPressed: canConfirm ? _confirm : null,
        primary: true,
      );
    }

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
              Text(
                countLine,
                style: (tv ? FlickTv.meta : FlickText.metadata).copyWith(
                  color: FlickTokens.textSecondary,
                ),
              ),
              const SizedBox(height: FlickTokens.grid * 4),
              Text(
                'Quality',
                style: (tv ? FlickTv.card : FlickText.cardTitle).copyWith(
                  color: FlickTokens.textPrimary,
                ),
              ),
              const SizedBox(height: FlickTokens.grid * 2),
              for (final quality in DownloadQuality.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: FlickTokens.grid),
                  child: _QualityOption(
                    quality: quality,
                    selected: quality == _quality,
                    onSelect: () => setState(() => _quality = quality),
                  ),
                ),
              const SizedBox(height: FlickTokens.grid * 2),
              Text(
                'Closing this page stops the search',
                style: (tv ? FlickTv.meta : FlickText.metadata).copyWith(
                  color: FlickTokens.textSecondary,
                ),
              ),
              if (!canConfirm) ...[
                const SizedBox(height: FlickTokens.grid * 2),
                Text(
                  'Every episode is already downloaded',
                  style: (tv ? FlickTv.meta : FlickText.metadata).copyWith(
                    color: context.flick.success,
                  ),
                ),
              ],
              const SizedBox(height: FlickTokens.grid * 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: confirm),
                  const SizedBox(width: FlickTokens.grid * 2),
                  if (tv)
                    TvActionButton(
                      'Cancel',
                      onActivate: () => Navigator.of(context).pop(),
                    )
                  else
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                ],
              ),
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
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final label = '${quality.label} · up to ${quality.cap}';
    final style = tv ? FlickTv.body : FlickText.body;
    final face = DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? FlickTokens.surface2 : FlickTokens.surface1,
        borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
        border: Border.all(
          color: selected
              ? FlickTokens.activeMarker
              : FlickTokens.outline.withValues(alpha: 0.55),
        ),
      ),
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
                width: FlickTokens.grid * 4,
                child: selected
                    ? tv
                        ? const Center(child: SlashMarker())
                        : Icon(
                            Icons.check_rounded,
                            size: FlickTokens.grid * 4,
                            color: FlickTokens.activeMarker,
                          )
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
                          fontWeight: FlickText.button.fontWeight,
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
      inMutuallyExclusiveGroup: true,
      child: tv
          ? FocusFrame.button(
              semanticLabel: label,
              onActivate: onSelect,
              child: ExcludeSemantics(child: face),
            )
          : Semantics(
              button: true,
              label: label,
              onTap: onSelect,
              excludeSemantics: true,
              child: Material(
                type: MaterialType.transparency,
                borderRadius:
                    BorderRadius.circular(FlickTokens.controlRadius),
                clipBehavior: Clip.antiAlias,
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
