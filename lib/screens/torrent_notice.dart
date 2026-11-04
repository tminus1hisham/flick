import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../state.dart';
import '../theme.dart';

/// Asks once, before the first torrent connects. Answers true when torrents may connect. A failed save still lets
/// this playback go ahead, and the notice shows again next time.
Future<bool> confirmTorrents(BuildContext context) async {
  if (settings.torrentNoticeSeen) return true;
  await WidgetsBinding.instance.endOfFrame;
  if (!context.mounted || !await showTorrentNotice(context)) return false;
  await settings.saveTorrentNoticeSeen().catchError((Object _) => false);
  return true;
}

/// The caller owns the once-only preference and connects only after Continue.
Future<bool> showTorrentNotice(BuildContext context) async {
  return await showFlickSheet<bool>(context, (context) => const _TorrentNotice()) ?? false;
}

class _TorrentNotice extends StatelessWidget {
  const _TorrentNotice();

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;

    Widget button(String label, bool proceed) {
      void activate() => Navigator.pop(context, proceed);

      if (!tv) {
        return proceed
            ? FilledButton(onPressed: activate, child: Text(label))
            : OutlinedButton(onPressed: activate, child: Text(label));
      }

      return FocusFrame.button(
        semanticLabel: label,
        autofocus: proceed,
        onActivate: activate,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: proceed ? FlickTokens.accent : FlickTokens.surface2,
            borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
            border: proceed ? null : Border.all(color: FlickTokens.outline),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: FlickTokens.pageGutter,
                vertical: FlickTokens.railGap,
              ),
              child: Center(child: ExcludeSemantics(child: Text(
                label,
                style: FlickTv.body.copyWith(
                  color: proceed ? FlickTokens.onAccent : FlickTokens.textPrimary,
                ),
              ))),
            ),
          ),
        ),
      );
    }

    return InitialFocus(child: SingleChildScrollView(
      child: SafeArea(
        top: false,
        minimum: tv
            ? const EdgeInsets.symmetric(horizontal: FlickTv.insetH, vertical: FlickTv.insetV)
            : EdgeInsets.zero,
        child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: FlickTokens.grid * 140),
          child: Padding(
            padding: const EdgeInsets.all(FlickTokens.pageGutter),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // A landscape phone keeps both buttons on screen by dropping the icon.
                if (MediaQuery.sizeOf(context).height >= FlickTokens.grid * 120) ...[Align(
                  alignment: Alignment.centerLeft,
                  child: ExcludeSemantics(child: Container(
                    width: FlickTokens.minTouchTarget,
                    height: FlickTokens.minTouchTarget,
                    decoration: BoxDecoration(
                      color: FlickTokens.surface2,
                      borderRadius: BorderRadius.circular(FlickTokens.controlRadius),
                      border: Border.all(color: FlickTokens.outline),
                    ),
                    child: const Icon(
                      Icons.hub_outlined,
                      size: FlickTokens.grid * 6,
                      color: FlickTokens.textSecondary,
                    ),
                  )),
                ),
                const SizedBox(height: FlickTokens.railGap)],
                Semantics(
                  header: true,
                  child: Text(
                    'Before your first torrent',
                    style: (tv ? FlickTv.railHeading : FlickText.railHeading)
                        .copyWith(color: FlickTokens.textPrimary),
                  ),
                ),
                const SizedBox(height: FlickTokens.railGap),
                Text(
                  'Torrents share your IP address with other people downloading the same file, and upload parts of the video while you watch. A VPN hides your IP.',
                  style: (tv ? FlickTv.body : FlickText.body)
                      .copyWith(color: FlickTokens.textSecondary),
                ),
                const SizedBox(height: FlickTokens.railGap),
                Text(
                  'Shown once.',
                  style: (tv ? FlickTv.meta : FlickText.metadata)
                      .copyWith(color: FlickTokens.textSecondary),
                ),
                const SizedBox(height: FlickTokens.sectionGap),
                // Side by side on wide screens, so the sheet fits a landscape phone without scrolling.
                if (MediaQuery.sizeOf(context).width >= FlickTokens.grid * 120 && MediaQuery.textScalerOf(context).scale(1) <= 1.3)
                  Row(children: [
                    Expanded(child: button('Cancel', false)),
                    const SizedBox(width: FlickTokens.railGap),
                    Expanded(child: button('Continue', true)),
                  ])
                else ...[
                  button('Continue', true),
                  const SizedBox(height: FlickTokens.railGap),
                  button('Cancel', false),
                ],
              ],
            ),
          ),
        )),
      ),
    ));
  }
}
