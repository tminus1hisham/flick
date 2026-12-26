import 'dart:async';
import 'package:flutter/material.dart';

import '../kit/hover_icon.dart';
import '../companion.dart';
import '../companion_playback.dart';
import '../kit/calibration.dart';
import '../kit/choice.dart';
import '../kit/focus.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/sheet.dart';
import '../kit/task_panel.dart';
import '../kit/tv_surface.dart';
import '../playback.dart';
import '../player_keys.dart' show playerTime;
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'sources.dart' show ToggleRow;

Future<bool> _decision(BuildContext context, String title, String detail, String action) async =>
    await showFlickSheet<bool>(context, (sheet) => InitialFocus(child: FlickTaskPanel(title: title,
      details: [Text(detail, style: context.tv ? FlickTv.body : FlickText.body)], actions: [
        FlickButton('Cancel', kind: FlickButtonKind.quiet, onPressed: () => Navigator.pop(sheet, false)),
        FlickButton(action, kind: FlickButtonKind.primary, onPressed: () => Navigator.pop(sheet, true)),
      ]))) == true;

/// A handoff only pauses the phone after the receiving player reports advancing playback for this request.
Future<void> sendCompanionPlayback(BuildContext context, Playback playback, Duration position,
    {Future<void> Function()? pause}) async {
  final args = <String, dynamic>{'type': playback.type, 'videoId': playback.videoId, 'position': position.inMilliseconds};
  if (!companionTitle(args)) throw const CompanionException('This title cannot be sent. Use a Stremio movie or episode.');
  final session = companion.current['session'];
  if (session != null) {
    if (!await _decision(context, 'Replace playback?', '${companion.deviceName} is playing ${companion.current['title'] ?? 'a video'}.', 'Replace')) return;
    args['replace'] = true;
  }
  if (!context.mounted) return;
  // Capture the confirmed session; a local remote action during confirmation must not replace a newer video.
  if (session != companion.current['session']) throw const CompanionException('Playback changed. Try again.');
  final reply = await companion.send('start', args: args, session: session);
  if (pause == null) return;
  final request = reply['request'];
  final started = Completer<void>();
  void check() {
    if (!companion.connected) {
      if (!started.isCompleted) started.completeError(const CompanionException('The screen disconnected. Your phone is still playing.'));
    } else if (companion.current['startRequest'] == request && companion.current['advancing'] == true) {
      if (!started.isCompleted) started.complete();
    } else if (companion.current['error'] is String) {
      if (!started.isCompleted) started.completeError(const CompanionException('The screen could not start. Your phone is still playing.'));
    }
  }
  companion.addListener(check);
  try {
    check();
    await started.future.timeout(const Duration(seconds: 60), onTimeout: () => throw const CompanionException('Playback was not confirmed. Your phone is still playing.'));
    await pause();
  } finally { companion.removeListener(check); }
}

class CompanionButton extends StatelessWidget {
  const CompanionButton({this.playback, this.position, this.pause, super.key});
  final Playback? playback;
  final Duration Function()? position;
  final Future<void> Function()? pause;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: companion, builder: (_, _) => HoverIcon(child: FlickButton.icon(
    companion.connected ? Icons.cast_connected : Icons.cast,
    label: companion.connected ? 'Screens · ${companion.deviceName}' : 'Play on a screen',
    tooltip: companion.connected ? 'Screens · ${companion.deviceName}' : 'Play on a screen',
    onPressed: () => showCompanion(context, playback: playback, position: position, pause: pause),
  )));
}

Future<void> showCompanion(BuildContext context, {Playback? playback, Duration Function()? position,
    Future<void> Function()? pause}) async {
  unawaited(companion.discover());
  try {
    await showFlickSheet<void>(context, (_) => _CompanionSheet(playback: playback, position: position, pause: pause));
  } finally { await companion.stopDiscovery(); }
}

class CompanionStrip extends StatefulWidget {
  const CompanionStrip({super.key});
  @override
  State<CompanionStrip> createState() => _CompanionStripState();
}

class _CompanionStripState extends State<CompanionStrip> {
  final _failure = ValueNotifier<String?>(null);
  @override
  void dispose() { _failure.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: companion, builder: (_, _) {
    if (!companion.connected) return const SizedBox.shrink();
    final s = companion.current;
    return Material(color: FlickTokens.surface1, child: SafeArea(top: false, bottom: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: [Row(children: [
        Expanded(child: InkWell( // stock:allow poster/row ripple, follow-up
            onTap: () => showCompanion(context), child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter, vertical: 12),
          child: Text('${companion.deviceName} · ${s['title'] ?? 'Ready to play'}', maxLines: 2,
            overflow: TextOverflow.ellipsis, style: FlickText.metadata)))),
        if (s['session'] != null && s['canControl'] == true) _RemoteButton(action: s['playing'] == true ? 'pause' : 'resume',
          icon: s['playing'] == true ? Icons.pause : Icons.play_arrow, label: s['playing'] == true ? 'Pause on screen' : 'Resume on screen', failure: _failure),
      ]), _RemoteNotice(_failure)])));
  });
}

class _CompanionSheet extends StatefulWidget {
  const _CompanionSheet({this.playback, this.position, this.pause});
  final Playback? playback;
  final Duration Function()? position;
  final Future<void> Function()? pause;
  @override
  State<_CompanionSheet> createState() => _CompanionSheetState();
}

class _CompanionSheetState extends State<_CompanionSheet> {
  final _address = TextEditingController();
  bool _busy = false, _manual = false;
  String? _error;
  final _remoteFailure = ValueNotifier<String?>(null);
  @override
  void dispose() { _address.dispose(); _remoteFailure.dispose(); super.dispose(); }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try { await action(); }
    catch (e) { if (mounted) setState(() => _error = e is CompanionException ? e.message : 'That action failed. Try again.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  /// [key] is the state's track list and the command that picks from it: 'captions' or 'audio'.
  Future<void> _tracks(String key) async {
    final session = companion.current['session'];
    final id = await showFlickSheet<String>(context, (sheet) => ListenableBuilder(listenable: companion, builder: (_, _) =>
      InitialFocus(child: FlickTaskPanel(title: key == 'audio' ? 'Audio' : 'Subtitles', details: [
        for (final caption in companion.current[key] as List? ?? const [])
          FlickChoice(label: Text(caption['label'] as String), selected: caption['selected'] == true,
            autofocus: caption['selected'] == true, onSelected: (_) => Navigator.pop(sheet, caption['id'] as String)),
      ], actions: [FlickButton('Close', kind: FlickButtonKind.quiet, onPressed: () => Navigator.pop(sheet))]))));
    if (id != null && mounted) await _run(() async { await companion.send(key == 'audio' ? 'audio' : 'subtitle', args: {'id': id}, session: session); });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: companion, builder: (_, _) {
    final pair = companion.pairing;
    final s = companion.current;
    final playback = widget.playback;
    final canSend = playback != null && companionTitle({'type': playback.type, 'videoId': playback.videoId, 'position': 0});
    return InitialFocus(child: FlickTaskPanel(title: companion.connected ? companion.deviceName : 'Play on a screen', details: [
      if (_error ?? companion.error case final failure?) FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.source, sentence: failure),
      if (companion.connecting && pair == null || companion.discovering) const Padding(
        padding: EdgeInsets.symmetric(vertical: 12), child: Skeleton(height: 48)),
      if (pair != null) ...[
        Text('Compare this code with ${pair.name}.', style: FlickText.body),
        Semantics(label: 'Pairing code ${pair.code}', child: Text(pair.code, style: monoStyle.copyWith(fontSize: 24))),
        Text(pair.approved ? 'Waiting for approval on the screen…' : 'Approve only if both codes match.', style: FlickText.metadata),
        FlickButton('Codes match', kind: FlickButtonKind.primary,
          onPressed: pair.approved ? null : () => _run(() => companion.confirmPairing(true))),
        FlickButton('Cancel pairing', kind: FlickButtonKind.quiet, onPressed: () => _run(() => companion.confirmPairing(false))),
      ] else if (companion.connected) ...[
        if (s['session'] == null && playback == null) Text('Choose a title on your phone, then press Play.', style: FlickText.body)
        else if (s['session'] != null) ...[
          Text(s['title'] as String? ?? 'Playing on screen', style: FlickText.cardTitle),
          if (s['subtitle'] is String) Text(s['subtitle'], style: FlickText.metadata),
          if (s['buffering'] == true) const Text('Buffering…'),
          if (s['error'] is String) FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.source, sentence: s['error'] as String),
          if (s['poster'] is String) Align(alignment: Alignment.centerLeft,
            child: SizedBox(width: 72, height: 104, child: NetImage(s['poster']))),
          _RemoteTimeline(state: s),
          if (s['canControl'] == true) Wrap(alignment: WrapAlignment.center, children: [
            if (s['canSeek'] == true) _RemoteButton(action: 'nudge', args: const {'seconds': -10}, icon: Icons.replay_10, label: 'Back 10 seconds', failure: _remoteFailure),
            _RemoteButton(action: s['playing'] == true ? 'pause' : 'resume', icon: s['playing'] == true ? Icons.pause : Icons.play_arrow,
              label: s['playing'] == true ? 'Pause on screen' : 'Resume on screen', failure: _remoteFailure),
            if (s['canSeek'] == true) _RemoteButton(action: 'nudge', args: const {'seconds': 10}, icon: Icons.forward_10, label: 'Forward 10 seconds', failure: _remoteFailure),
            if (s['canNext'] == true) _RemoteButton(action: 'next', icon: Icons.skip_next, label: 'Next episode', failure: _remoteFailure),
          ]),
          if (s['canControl'] == true) _RemoteNotice(_remoteFailure),
          if (s['canControl'] == true) Row(children: [const Expanded(child: Text('Player volume')), Text('${(s['volume'] as num? ?? 100).round()}%', style: monoStyle),
            _RemoteButton(action: 'volume', args: {'volume': ((s['volume'] as num? ?? 100) - 5).clamp(0, 100)}, icon: Icons.remove, label: 'Decrease player volume', failure: _remoteFailure),
            _RemoteButton(action: 'volume', args: {'volume': ((s['volume'] as num? ?? 100) + 5).clamp(0, 100)}, icon: Icons.add, label: 'Increase player volume', failure: _remoteFailure)]),
          // One track is no choice.
          if (s['audio'] case final List audio when audio.length > 1)
            FlickButton('Audio · ${audio.where((c) => c['selected'] == true).firstOrNull?['label'] ?? 'Choose'}',
              onPressed: _busy ? null : () => _tracks('audio')),
          if (s['captions'] case final List captions when captions.isNotEmpty)
            FlickButton('Subtitles · ${captions.where((c) => c['selected'] == true).firstOrNull?['label'] ?? 'Choose'}',
              onPressed: _busy ? null : () => _tracks('captions')),
        ],
        if (playback != null) Text([playback.title, ?playback.subtitle].join(' · '), style: FlickText.cardTitle),
        if (playback != null && !canSend) const Text('This title cannot be sent. Use a Stremio movie or episode.'),
        if (canSend) FlickButton(widget.pause == null ? 'Play on ${companion.deviceName}' : 'Move this video here',
          kind: FlickButtonKind.primary,
          onPressed: _busy ? null : () => _run(() => sendCompanionPlayback(context, playback,
            widget.position?.call() ?? Duration.zero, pause: widget.pause))),
      ] else if (pair == null) ...[
        Text('Open Flick on your TV or desktop and enable Phone control in Settings.', style: FlickText.body),
        if (companion.devices.isEmpty && !companion.discovering) const Padding(
          padding: EdgeInsets.symmetric(vertical: 12), child: Text('No screens found. Keep both devices on the same home network.')),
        for (final d in companion.devices) Row(children: [
          Expanded(child: FlickButton('${d.name}${d.remembered ? ' · Paired' : ''}', icon: Icons.tv,
            onPressed: _busy ? null : () => _run(() => companion.connect(d)))),
          if (d.remembered) ...[
            HoverIcon(child: FlickButton.icon(Icons.swap_horiz, label: 'Request takeover of ${d.name}',
              tooltip: 'Request takeover of ${d.name}',
              onPressed: _busy ? null : () => _run(() => companion.connect(d, takeover: true)))),
            HoverIcon(child: FlickButton.icon(Icons.link_off, label: 'Forget ${d.name}', tooltip: 'Forget ${d.name}',
              kind: FlickButtonKind.dangerQuiet, onPressed: _busy ? null : () => _run(() => companion.forget(d.id)))),
          ],
        ]),
        FlickButton('Enter local address', kind: FlickButtonKind.quiet, onPressed: () => setState(() => _manual = !_manual)),
        if (_manual) ...[
          TextField(controller: _address, decoration: const InputDecoration(labelText: 'Screen address', hintText: '192.168.1.10:12345'),
            keyboardType: TextInputType.url, maxLength: 100),
          FlickButton('Connect', onPressed: _busy ? null : () => _run(() async {
            final uri = Uri.tryParse('https://${_address.text.trim()}');
            if (uri == null || uri.host.isEmpty || !uri.hasPort || uri.path.isNotEmpty || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
              throw const CompanionException('Enter the local address and port shown on the screen.');
            }
            await companion.manual(uri.host, uri.port);
          })),
        ],
      ],
    ], actions: [
      if (companion.connected && s['session'] != null)
        FlickButton('Stop playback', onPressed: _busy ? null : () => _run(() async { await companion.send('stop'); })),
      if (companion.connected) FlickButton('Disconnect', onPressed: () => _run(companion.disconnect)),
      FlickButton('Close', kind: FlickButtonKind.quiet, onPressed: () => Navigator.pop(context)),
    ]));
  });
}

class _RemoteButton extends StatefulWidget {
  const _RemoteButton({required this.action, required this.icon, required this.label, required this.failure, this.args = const {}});
  final String action, label;
  final ValueNotifier<String?> failure;
  final IconData icon;
  final Map<String, dynamic> args;
  @override
  State<_RemoteButton> createState() => _RemoteButtonState();
}
class _RemoteButtonState extends State<_RemoteButton> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => HoverIcon(child: FlickButton.icon(widget.icon, label: widget.label, tooltip: widget.label,
      onPressed: _busy ? null : () async {
        setState(() => _busy = true);
        try { await companion.send(widget.action, args: widget.args); widget.failure.value = null; }
        catch (_) { widget.failure.value = 'Could not ${widget.label.toLowerCase()}.'; }
        finally { if (mounted) setState(() => _busy = false); }
      }));
}

/// The one full-width error line for a group of [_RemoteButton]s.
class _RemoteNotice extends StatelessWidget {
  const _RemoteNotice(this.failure);
  final ValueNotifier<String?> failure;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(valueListenable: failure, builder: (_, message, _) =>
    message == null ? const SizedBox.shrink() : FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.offline, sentence: message));
}

class _RemoteTimeline extends StatelessWidget {
  const _RemoteTimeline({required this.state});
  final Map<String, dynamic> state;
  @override
  Widget build(BuildContext context) {
    final position = (state['position'] as num? ?? 0).toInt(), duration = (state['duration'] as num? ?? 0).toInt();
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(playerTime(Duration(milliseconds: position)), style: monoStyle),
        Text(playerTime(Duration(milliseconds: duration)), style: monoStyle),
      ]),
      Semantics(label: 'Playback position', value: playerTime(Duration(milliseconds: position)),
        child: LayoutBuilder(builder: (context, box) => GestureDetector(behavior: HitTestBehavior.opaque,
          onTapDown: state['canSeek'] == true && duration > 0 ? (event) async {
            try { await companion.send('seek', args: {'position': (event.localPosition.dx / box.maxWidth * duration).clamp(0, duration).round()}); }
            catch (_) { companion.error = 'Could not seek. Try again.'; companion.reportError(); }
          } : null,
          child: SizedBox(height: 48, child: Center(child: CalibrationRail(value: duration > 0 ? (position / duration).clamp(0, 1) : 0)))))),
    ]);
  }
}

class CompanionSettingsScreen extends StatefulWidget {
  const CompanionSettingsScreen({super.key});
  @override
  State<CompanionSettingsScreen> createState() => _CompanionSettingsScreenState();
}
class _CompanionSettingsScreenState extends State<CompanionSettingsScreen> {
  late final _name = TextEditingController(text: companion.name);
  String? _error;
  bool _busy = false;
  @override
  void dispose() { companion.closePairing(); _name.dispose(); super.dispose(); }
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try { await action(); }
    catch (_) { if (mounted) setState(() => _error = 'Could not save phone control. Check secure storage and try again.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: context.tv ? null : AppBar(title: const Text('Phone control')), body:
    TvSurface(title: 'Phone control', back: true, child: ListenableBuilder(listenable: companion, builder: (_, _) =>
      SingleChildScrollView(padding: const EdgeInsets.all(FlickTokens.pageGutter), child: InitialFocus(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Use your phone to choose a film and control playback on this screen.', style: context.tv ? FlickTv.body : FlickText.body),
          if (_error ?? companion.error case final failure?) FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.source, sentence: failure),
          ToggleRow(title: 'Allow phone control', subtitle: 'Same home network · Flick must stay open', on: companion.enabled,
            onTap: () => _run(() => companion.enable(!companion.enabled))),
          if (companion.enabled) ...[
            TextField(controller: _name, maxLength: 40, decoration: const InputDecoration(labelText: 'Screen name')),
            FlickButton('Save name', onPressed: _busy ? null : () => _run(() => companion.rename(_name.text))),
            if (companion.address.isNotEmpty) SelectableText(companion.address, style: monoStyle),
            FlickButton(companion.pairingOpen ? 'Cancel pairing window' : 'Pair a phone', kind: FlickButtonKind.primary,
              onPressed: companion.pairingOpen ? companion.closePairing : companion.openPairing),
            if (companion.pairingOpen) const Text('Ready for pairing for two minutes. Choose this screen on your phone.'),
            for (final phone in companion.phones) FlickButton('Forget ${phone.name}', icon: Icons.link_off,
              kind: FlickButtonKind.danger, onPressed: _busy ? null : () => _run(() => companion.forgetPhone(phone.id))),
          ],
        ]))))));
}

/// Prompts use the root navigator so pairing and takeover work while a player is open.
class CompanionReceiverPrompts extends StatefulWidget {
  const CompanionReceiverPrompts({required this.navigatorKey, required this.child, super.key});
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  @override
  State<CompanionReceiverPrompts> createState() => _CompanionReceiverPromptsState();
}
class _CompanionReceiverPromptsState extends State<CompanionReceiverPrompts> {
  bool _showing = false;
  @override
  void initState() { super.initState(); companion.addListener(_changed); }
  @override
  void dispose() { companion.removeListener(_changed); super.dispose(); }
  void _changed() {
    if (!device.tv || _showing || !mounted) return;
    final pair = companion.pairing, takeover = companion.takeover;
    if (pair == null && takeover == null || pair?.approved == true) return;
    _showing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (context == null || !mounted) { _showing = false; return; }
      try {
        final yes = await _decision(context, pair != null ? 'Pair ${pair.name}?' : 'Change controlling phone?',
          pair != null ? 'Compare ${pair.code} with your phone. Approve only if both codes match.' : '$takeover wants to control this screen.',
          pair != null ? 'Codes match' : 'Allow takeover');
        if (pair != null && companion.pairing?.code == pair.code) await companion.confirmPairing(yes);
        if (takeover != null && companion.takeover == takeover) companion.confirmTakeover(yes);
      } catch (_) { companion.error = 'Could not complete pairing. Try again.'; companion.reportError(); }
      finally { _showing = false; }
    });
    WidgetsBinding.instance.scheduleFrame();
  }
  @override
  Widget build(BuildContext context) => widget.child;
}
