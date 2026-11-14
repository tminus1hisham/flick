import 'dart:async';

import 'package:flutter/material.dart';

import '../addons.dart';
import '../incoming.dart';
import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../kit/tv_surface.dart';
import '../playback.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'torrent.dart';

/// Starts what the viewer confirmed. Only called after a button press.
typedef IncomingOpen = void Function(BuildContext context, IncomingLink link);

void openIncoming(BuildContext context, IncomingLink link) {
  if (link.kind == IncomingKind.torrent) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TorrentScreen(link.value)));
  } else if (link.kind == IncomingKind.video) {
    // A bare link has no title id: a non-canonical id keeps it out of history, and 'other' keeps the movie queue
    // and subtitle addons away from it.
    final AddonStream stream = (
      name: null, title: null, infoHash: null, fileIdx: null, url: link.value, externalUrl: null,
      trackers: const [], filename: null, headers: const {}, subtitles: const [], videoSize: null,
      videoHash: null, bingeGroup: null,
    );
    final Playback playback = (
      scope: null, title: link.title, subtitle: null, logo: null, poster: null, type: 'other',
      videoId: 'incoming', season: null, episode: null, meta: null,
    );
    unawaited(play(context, stream, playback));
  }
}

/// Asks about [link] in a sheet; nothing connects, plays or installs until a button is pressed.
Future<void> showIncoming(BuildContext context, IncomingLink link, {IncomingOpen open = openIncoming}) async {
  final confirmed = await showFlickSheet<bool>(context, (_) => IncomingSheet(link));
  if (confirmed == true && context.mounted) open(context, link);
}

class IncomingSheet extends StatefulWidget {
  const IncomingSheet(this.link, {super.key});
  final IncomingLink link;

  @override
  State<IncomingSheet> createState() => _IncomingSheetState();
}

class _IncomingSheetState extends State<IncomingSheet> {
  bool _busy = false;
  String? _error;
  Addon? _added;

  IncomingLink get _link => widget.link;

  Future<void> _confirm() async {
    if (_busy) return;
    if (_link.kind != IncomingKind.addon) return Navigator.pop(context, true);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final added = await addons.add(_link.value);
      if (mounted) setState(() => _added = added);
    } catch (e) {
      if (mounted) setState(() => _error = _addError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // The same wording as the Sources screen; friendlyError covers transport failures.
  String _addError(Object e) => e is AddonException
      ? switch (e.kind) {
          AddonError.invalid => "That isn't a Stremio addon link",
          AddonError.unreachable => "Couldn't reach it. Check the link and your connection.",
          AddonError.duplicate => 'Already added',
          AddonError.server => "The addon's server had a problem. Try again in a moment.",
          AddonError.timeout => friendlyError(e),
        }
      : friendlyError(e);

  @override
  Widget build(BuildContext context) {
    final link = _link;
    final closeOnly = link.kind == IncomingKind.unsupported || _added != null;
    final (heading, action) = switch (link.kind) {
      _ when _added != null => ('Source added', ''),
      IncomingKind.addon => ('Add this source?', _error != null ? 'Retry' : (_busy ? 'Adding…' : 'Add')),
      IncomingKind.torrent => ('Open this torrent?', 'Open'),
      IncomingKind.video => ('Play this link?', 'Play'),
      IncomingKind.unsupported => ("Can't open this", ''),
    };
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          FlickTokens.pageGutter, 20, FlickTokens.pageGutter, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(heading, style: FlickText.railHeading)),
          const SizedBox(height: 12),
          if (_added != null)
            Text(_added!.name, style: FlickText.body)
          else if (link.kind == IncomingKind.unsupported)
            Text(link.message ?? "Flick can't open this kind of link.",
                style: FlickText.body.copyWith(color: FlickTokens.textSecondary))
          else ...[
            Text('Another app sent this. Nothing happens until you choose.',
                style: FlickText.body.copyWith(color: FlickTokens.textSecondary)),
            const SizedBox(height: 12),
            // In full and wrapped, never cut off: the viewer is deciding on exactly this text.
            Text(link.value, style: monoStyle.copyWith(color: FlickTokens.textPrimary)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.error_outline, size: 16, color: FlickTokens.danger),
                const SizedBox(width: 8),
                Expanded(child: Text(_error!, style: FlickText.metadata.copyWith(color: FlickTokens.danger))),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 8, children: [
            // On TV focus starts on the safe choice, so a stray Select opens nothing.
            TvControl(
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                autofocus: context.tv || closeOnly,
                onPressed: () => Navigator.pop(context),
                child: Text(closeOnly ? 'Close' : 'Cancel'),
              ),
            ),
            if (!closeOnly)
              TvControl(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _busy ? null : _confirm,
                  child: Text(action),
                ),
              ),
          ]),
        ],
      ),
    );
  }
}

/// Mounted above the app's navigator: takes links other apps send and shows them one sheet at a time.
class IncomingListener extends StatefulWidget {
  const IncomingListener({required this.navigatorKey, required this.child, this.open = openIncoming, super.key});
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final IncomingOpen open;

  @override
  State<IncomingListener> createState() => _IncomingListenerState();
}

class _IncomingListenerState extends State<IncomingListener> {
  final _queue = <IncomingLink>[];
  bool _ready = false, _showing = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    listenIncoming(_fetch);
    // A cold start's link waits for home to show, after the splash hands over.
    _wait = Timer(SplashHandoff.duration, () {
      _ready = true;
      _fetch();
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    stopListeningIncoming();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (!_ready) return;
    final link = await takeIncoming();
    if (link == null || !mounted) return;
    _queue.add(link);
    unawaited(_drain());
  }

  /// A link that arrives while a sheet is open waits its turn; nothing replaces what is on screen.
  Future<void> _drain() async {
    if (_showing) return;
    _showing = true;
    try {
      while (_queue.isNotEmpty && mounted) {
        final context = widget.navigatorKey.currentContext;
        if (context == null) break;
        await showIncoming(context, _queue.removeAt(0), open: widget.open);
      }
    } finally {
      _showing = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
