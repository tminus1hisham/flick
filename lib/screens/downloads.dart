import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/material.dart';

import '../kit/hover_icon.dart';
import '../downloads.dart';
import '../playback.dart';
import '../kit/sheet.dart';
import '../kit/popover.dart';
import '../kit/task_panel.dart';
import '../kit/progress.dart';
import '../kit/focus.dart';
import '../kit/refresh.dart';
import '../kit/tv_surface.dart';
import '../state.dart';
import '../theme.dart';
import 'player.dart';
import 'resume.dart';
import 'native_downloads.dart' as native;
import 'download_controls.dart';
import 'torrent.dart' show MagnetButton;

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) => TvSurface(title: 'Downloads', action: const MagnetButton(), child: FlickRefresh(
      onRefresh: () async {
        await downloads.refresh();
        await downloads.restoreTorrents();
        await downloads.refreshEnvironment();
      }, child: ListenableBuilder(
        listenable: downloads,
        builder: (context, _) {
          // Only stream downloads play; a record without stream metadata is skipped.
          final records = [
            for (final r in downloads.records)
              if (downloads.streamOf(r) case final stream?) (r, stream),
          ];
          final torrents = downloads.torrentRecords;
          if (records.isEmpty && torrents.isEmpty && !downloads.torrentError) {
            return native.NativeDownloadsScreen(controls: const DownloadControls(), onPlay: (d) => _playNative(context, d));
          }
          return ListView(children: [
            const DownloadControls(),
            if (downloads.torrentError)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Semantics(
                    liveRegion: true,
                    child: Text("Couldn't update torrent downloads. Check your connection and try again.",
                        style: FlickText.metadata.copyWith(color: context.flick.warning)),
                  ),
                  TvControl(child: TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: downloads.restoreTorrents,
                    child: const Text('Try again'),
                  )),
                ]),
              ),
            // Native rows are cards: they need the page gutter and a gap that the ledger rows carry themselves.
            for (final d in downloads.items)
              Padding(
                key: ValueKey(d.taskId),
                padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 0, FlickTokens.pageGutter, FlickTokens.railGap),
                child: native.DownloadRow(download: d, onPlay: (d) => _playNative(context, d)),
              ),
            for (final r in torrents)
              DownloadRow.torrent(key: ValueKey(r.taskId), download: r, poster: downloads.posterOf(r.taskId)),
            for (final (r, stream) in records)
              DownloadRow(key: ValueKey(r.taskId), record: r, poster: downloads.posterOf(r.taskId), stream: stream),
          ]);
        },
      )));
}

/// One download row. Public only so previews can render it without the manager.
class DownloadRow extends StatefulWidget {
  const DownloadRow({super.key, required this.record, required this.poster, required StreamDownload this.stream})
      : torrent = null;
  const DownloadRow.torrent({
    super.key, required TorrentDownload download, required this.poster,
  }) : torrent = download, record = null, stream = null;
  final TaskRecord? record;
  final TorrentDownload? torrent;
  final File poster;
  final StreamDownload? stream;

  @override
  State<DownloadRow> createState() => _DownloadRowState();
}

class _DownloadRowState extends State<DownloadRow> {
  String? _error;
  bool _deleting = false;

  StreamDownload get _stream => widget.torrent?.stream ?? widget.stream!;
  String get _taskId => widget.torrent?.taskId ?? widget.record!.taskId;

  Future<void> _playStream() async {
    try {
      final path = await downloads.localPath(_taskId);
      if (!mounted) return;
      if (path == null) {
        setState(() => _error = 'Downloaded file is missing. Delete it and download again.');
        return;
      }
      setState(() => _error = null);
      final stream = _stream;
      final p = stream.playback;
      final over = await chooseStartOver(context, p);
      if (!mounted || over == null) return;
      final caption = await downloads.subtitles.get(_taskId);
      if (!mounted) return;
      final title = p.subtitle == null ? stream.title : '${stream.title} · ${p.subtitle}';
      final result = await Navigator.push<Object?>(context, MaterialPageRoute(builder: (_) => PlayerScreen(
        title: title, source: path, headers: const {}, playback: p, start: over ? Duration.zero : null,
        downloadId: _taskId, offlineSubtitle: caption, subtitles: stream.subtitles,
      )));
      if (mounted) await continueMovieQueue(context, result);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't open this download. Try again.");
    }
  }

  Future<void> _delete() async {
    if (_deleting) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      final torrent = widget.torrent;
      if (torrent != null) {
        await downloads.deleteTorrent(torrent);
      } else {
        await downloads.delete(widget.record!);
      }
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't delete this download. Try again.");
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _more(BuildContext anchor) async {
    final remove = await showFlickPopover<bool>(anchor, (panel) => FlickTaskPanel(
      title: 'Delete download?', details: [
        Text(_stream.title, style: context.tv ? FlickTv.body : FlickText.button),
        const SizedBox(height: 8),
        const Text('Removes this download from this device. Download it again to watch offline.', style: FlickText.body),
      ], actions: [
        TextButton(autofocus: true, onPressed: () => Navigator.pop(panel, false), child: const Text('Cancel')),
        TextButton.icon(onPressed: () => Navigator.pop(panel, true),
          icon: const Icon(Icons.delete_outline, size: 20), label: const Text('Delete download')),
      ]));
    if (remove == true && mounted) await _delete();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final torrent = widget.torrent;
    final stream = _stream;
    final poster = widget.poster;
    final status = torrent?.status ?? r!.status;
    final progress = torrent?.progress ?? r!.progress;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final fc = context.flick;
    final done = status == TaskStatus.complete;
    final playbackWaiting = torrent?.info?.playbackWaiting == true || downloads.waitingForPlayback(_taskId);
    final running = status == TaskStatus.running || status == TaskStatus.enqueued || playbackWaiting;
    final paused = status == TaskStatus.paused && !playbackWaiting;

    final (String label, IconData icon, Color color) = switch (status) {
      TaskStatus.running => ('Downloading', Icons.arrow_downward, cs.primary),
      TaskStatus.enqueued || TaskStatus.waitingToRetry => ('Waiting', Icons.schedule, cs.onSurfaceVariant),
      TaskStatus.paused => ('Paused', Icons.pause_circle_outline, fc.warning),
      TaskStatus.complete => ('Ready offline', Icons.check_circle_outline, fc.success),
      TaskStatus.failed || TaskStatus.notFound => ('Failed', Icons.report_outlined, fc.danger),
      TaskStatus.canceled => ('Canceled', Icons.cancel_outlined, cs.onSurfaceVariant),
    };

    final known = progress >= 0 && progress <= 1;
    final total = torrent?.expectedFileSize ?? r!.expectedFileSize;
    final showBytes = known && total > 0 && !done;
    String gb(num b) => (b / (1 << 30)).toStringAsFixed(2);
    final showBar = status == TaskStatus.running || ((running || paused) && known);
    final waiting = torrent?.info?.waiting == true || (!downloads.networkAllowed && running);
    final error = _error ?? torrent?.info?.error ?? r?.exception?.description;

    return RevealArea(child: Padding(
      padding: EdgeInsets.symmetric(vertical: context.tv ? FlickTv.gridPad : 0),
      child: TvControl(outline: true, child: InkWell(
      onTap: done && !_deleting ? _playStream : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 16, 4, 16),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outline))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(FlickTokens.artworkRadius),
            child: SizedBox(
              width: context.tv ? 88 : 56,
              height: context.tv ? 132 : 84,
              child: poster.existsSync()
                  ? Image.file(poster, fit: BoxFit.cover)
                  : ColoredBox(
                      color: cs.surfaceContainerHigh,
                      child: Icon(Icons.movie_outlined, color: cs.onSurfaceVariant),
                    ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 84),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(stream.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tv ? FlickTv.railHeading : t.titleSmall),
                  if (stream.playback.subtitle case final String subtitle) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 6),
                  Row(children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(playbackWaiting ? 'Waiting for playback' : waiting ? (downloads.wifiOnly ? 'Waiting for Wi-Fi / unmetered network' : 'Waiting for connection')
                        : label, style: t.labelMedium?.copyWith(color: color), overflow: TextOverflow.ellipsis),
                    ),
                  ]),
                  if (showBytes) ...[
                    const SizedBox(height: 2),
                    Text('${gb(progress * total)} / ${gb(total)} GB',
                        style: monoStyle.copyWith(fontSize: 12, height: 16 / 12, color: cs.onSurfaceVariant)),
                  ],
                  if (showBar) ...[
                    const SizedBox(height: 8),
                    Semantics(label: 'Download progress', value: known ? '${(progress * 100).round()} percent' : 'Size unknown',
                      child: FlickProgress(value: known ? progress : null, color: paused ? fc.warning : cs.primary)),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 6),
                    Semantics(
                      liveRegion: true,
                      child: Text(error, style: FlickText.metadata.copyWith(color: fc.danger)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (running && (torrent != null || r!.task.allowPause))
            TvControl(child: HoverIcon(child: IconButton(
              tooltip: 'Pause download',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.pause),
              onPressed: () async {
                try { await downloads.pause(torrent ?? r!); }
                catch (_) { if (mounted) setState(() => _error = 'Could not pause this download. Try again.'); }
              },
            ))),
          // Tasks keep their own request headers, so they resume as they were queued.
          if (paused)
            TvControl(child: HoverIcon(child: IconButton(
              tooltip: 'Resume download',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.play_arrow),
              onPressed: () async {
                try { await downloads.resume(torrent ?? r!); }
                catch (_) { if (mounted) setState(() => _error = 'Could not resume this download. Try again.'); }
              },
            ))),
          // Same place and focus order as Pause/Resume; the danger fill makes it the obvious way out of a failure.
          if (status == TaskStatus.failed)
            TvControl(child: HoverIcon(child: IconButton(
              tooltip: 'Retry download',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              style: IconButton.styleFrom(
                foregroundColor: fc.danger,
                backgroundColor: fc.danger.withValues(alpha: 0.14),
              ),
              icon: const Icon(Icons.refresh),
              onPressed: () async {
                try {
                  if (r != null) {
                    await downloads.retry(r);
                  } else {
                    await downloads.retryTorrent(torrent!);
                  }
                } catch (_) {
                  if (mounted) setState(() => _error = 'Could not retry this download. Try again.');
                }
              },
            ))),
          Builder(builder: (anchor) => TvControl(child: HoverIcon(child: IconButton(tooltip: 'More actions',
            onPressed: _deleting ? null : () => _more(anchor), icon: const Icon(Icons.more_vert))))),
        ]),
      ),
    ))));
  }
}

Future<void> _playNative(BuildContext context, Download d) async {
  if (!File(d.path).existsSync()) {
    showFlickSheet<void>(context, (_) => const Padding(
      padding: EdgeInsets.all(FlickTokens.pageGutter),
      child: Text('Downloaded file is missing. Delete it and download again.'),
    ));
    return;
  }
  final over = await chooseStartOver(context, d.playback);
  if (!context.mounted || over == null) return;
  final caption = await downloads.subtitles.get(d.taskId);
  if (!context.mounted) return;
  final result = await Navigator.push<Object?>(context, MaterialPageRoute(builder: (_) => PlayerScreen(
    title: d.playback.title, source: d.path, playback: d.playback, start: over ? Duration.zero : null,
    downloadId: d.taskId, offlineSubtitle: caption, subtitles: d.subtitles,
  )));
  if (context.mounted) await continueMovieQueue(context, result);
}
