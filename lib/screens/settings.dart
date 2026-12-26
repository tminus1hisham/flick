import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data_saver.dart';
import '../kit/dial.dart';
import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../kit/tv_surface.dart';
import '../state.dart';
import '../theme.dart';
import '../torrent.dart' show mobileDataUsed;
import 'history.dart';
import 'player.dart' show subtitleLanguageChoices, subtitleLanguageName;
import 'sources.dart';
import 'subtitle_adjustments.dart' show subtitleView;

/// The Dial: four stops turned by a wheel over a row of panels. Spec: design/settings.md.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _stops = ['Playback', 'Language', 'Sources', 'App'];
  final _pages = PageController();
  final _tabs = [for (final _ in _stops) FocusNode(debugLabel: 'Settings tab')];
  late final AnimationController _fade;
  int _stop = 0;
  bool _typing = false;
  bool _saving = false;
  final _failureKey = GlobalKey();
  ({String slot, String message, Future<void> Function() write, String Function() describe})? _failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fade = AnimationController(vsync: this, duration: FlickTokens.artworkFadeDuration, value: 1);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    for (final tab in _tabs) {
      tab.dispose();
    }
    _fade.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // The shell's Scaffold takes the keyboard out of this screen's MediaQuery, so ask the view.
    final typing = View.of(context).viewInsets.bottom > 0;
    if (typing != _typing) setState(() => _typing = typing);
  }

  /// Rows are full width, so every tab is "above" the first one and traversal picks the tab nearest the row's
  /// centre; focus on a tab selects it. So Up from the first row names its target: the selected tab.
  KeyEventResult _panelKey(FocusNode panels, KeyEvent event) {
    final current = FocusManager.instance.primaryFocus;
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowUp || current == null ||
        panels.traversalDescendants.any((row) => row.rect.center.dy < current.rect.top)) {
      return KeyEventResult.ignored;
    }
    _tabs[_stop].requestFocus();
    return KeyEventResult.handled;
  }

  void _selectTv(int stop) {
    setState(() => _stop = stop);
    MediaQuery.disableAnimationsOf(context) ? _fade.value = 1 : _fade.forward(from: 0);
  }

  /// [write] holds the attempted value, so Retry repeats it; [describe] is read after a failure, for the confirmed value.
  Future<void> _save(String slot, Future<void> Function() write, String Function() describe) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await write();
      if (mounted) setState(() => _failure = null);
    } catch (_) {
      await settings.restoreSaved();
      if (mounted) {
        setState(() => _failure = (slot: slot, message: describe(), write: write, describe: describe));
        // A failure under the last row can sit behind the dial. Scroll it into view; focus stays where it was.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final failureContext = _failureKey.currentContext;
          if (failureContext == null || !failureContext.mounted) return;
          final still = MediaQuery.disableAnimationsOf(failureContext);
          Scrollable.ensureVisible(failureContext,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            duration: still ? Duration.zero : FlickTokens.stateDuration, curve: FlickTokens.curveIn);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget? _failureAt(String slot) {
    final failure = _failure;
    if (failure == null || failure.slot != slot) return null;
    return InlineFailure(key: _failureKey, message: failure.message, semanticLabel: '${failure.message} Retry available.',
      action: TvControl(child: TextButton(
      // Cleared first, so a repeated failure builds a new live region and is announced again.
      onPressed: () {
        setState(() => _failure = null);
        _save(slot, failure.write, failure.describe);
      },
      child: const Text('Retry'),
    )));
  }

  /// One list slot for a control and its failure, so the failure appearing or clearing never shifts the rows below
  /// (unkeyed siblings match by index and would be rebuilt, throwing TV focus).
  Widget _slot(String slot, Widget control) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
    children: [control, ?_failureAt(slot)]);

  Widget _toggle(String title, bool Function() read, Future<void> Function(bool) save) {
    final on = read();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ToggleRow(title: title, on: on, onTap: () {
        HapticFeedback.selectionClick();
        _save(title, () => save(!on), () => 'Could not save $title. Still ${read() ? 'On' : 'Off'}.');
      }),
      ?_failureAt(title),
    ]);
  }

  /// One sheet of choices; null result means dismissed, `(value,)` a choice (value may be null = default).
  Future<(T?,)?> _choose<T>(String title, List<(T?, String)> options, T? current) =>
      showFlickSheet<(T?,)>(context, (sheet) => InitialFocus(child: SingleChildScrollView(child: Padding(
        padding: const EdgeInsets.all(FlickTokens.pageGutter),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(header: true, child: Text(title, style: sheet.tv ? FlickTv.railHeading : FlickText.railHeading)),
          const SizedBox(height: FlickTokens.railGap),
          for (final (value, label) in options)
            if (sheet.tv) FocusFrame.button(semanticLabel: label, autofocus: value == current,
              onActivate: () => Navigator.pop(sheet, (value,)),
              child: Padding(padding: const EdgeInsets.all(12), child: Text(
                value == current ? '$label  ✓' : label, style: FlickTv.body)))
            else TextButton(onPressed: () => Navigator.pop(sheet, (value,)),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48), alignment: Alignment.centerLeft),
              child: Text(value == current ? '$label  ✓' : label)),
        ]),
      ))));

  Future<void> _pickLanguage({required bool audio}) async {
    final current = audio ? settings.audioLanguage : settings.subtitleLanguage;
    final picked = await _choose<String>(audio ? 'Audio language' : 'Subtitle language', [
      (null, audio ? 'Automatic' : 'Device language'),
      if (!audio) ('off', 'Off'),
      for (final (code, name) in subtitleLanguageChoices) (code, name),
    ], current);
    if (picked == null) return;
    await _save(audio ? 'audio' : 'subtitles',
      () => audio ? settings.saveAudioLanguage(picked.$1) : settings.saveSubtitleLanguage(picked.$1),
      () => audio ? 'Could not save audio language. Still ${_audioName()}.' : 'Could not save subtitle language. Still ${_subtitleName()}.');
  }

  Future<void> _pickMetered() async {
    final picked = await _choose<MeteredPlayback>('On mobile data',
      [for (final mode in MeteredPlayback.values) (mode, mode.label)], settings.meteredPlayback);
    final mode = picked?.$1;
    if (mode == null || mode == settings.meteredPlayback) return;
    HapticFeedback.selectionClick();
    await _save('metered', () => settings.saveMeteredPlayback(mode),
      () => 'Could not save this choice. Still ${settings.meteredPlayback.label}.');
  }

  String _language(String? code, String fallback) =>
      code == null ? fallback : code == 'off' ? 'Off' : subtitleLanguageName(code);
  String _audioName() => _language(settings.audioLanguage, 'Automatic');
  String _subtitleName() => _language(settings.subtitleLanguage, 'Device language');

  Widget _link(String title, {String? value, IconData? icon, required VoidCallback onTap}) => MergeSemantics(
    child: TvControl(child: InkWell(onTap: onTap, child: LedgerRow(
      title: title, subtitle: value,
      leading: icon == null ? null : Icon(icon, color: FlickTokens.textSecondary),
      // To the right of its box, so it lines up with the switches.
      trailing: const SizedBox.square(dimension: FlickTokens.minTouchTarget,
        child: Align(alignment: Alignment.centerRight, child: Icon(Icons.chevron_right, color: FlickTokens.textSecondary))),
    ))),
  );

  /// Depends on the row above, so it is indented under it, and it opens and closes rather than jumping the page.
  Widget _autoSkipRow() {
    final row = AnimatedSwitcher(
      duration: FlickTokens.stateDuration,
      // The outgoing row takes no space, so the page closes up as it fades.
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [for (final row in previous) Positioned(left: 0, right: 0, top: 0, child: row), ?current]),
      child: settings.skipSegments
          ? Padding(
              key: const ValueKey('auto-skip'),
              padding: const EdgeInsets.only(left: FlickTokens.pageGutter),
              child: _toggle('Auto-skip intros and recaps', () => settings.autoSkip, settings.saveAutoSkip))
          : const SizedBox.shrink(),
    );
    // A zero-length AnimatedSize asserts on a resize, so reduced motion leaves it out.
    return MediaQuery.disableAnimationsOf(context) ? row : AnimatedSize(
      duration: FlickTokens.stateDuration,
      curve: FlickTokens.curveIn,
      alignment: Alignment.topLeft,
      child: row,
    );
  }

  Widget _playback() => _Panel(children: [
    _toggle('Autoplay previews', () => settings.autoplayPreviews, settings.saveAutoplayPreviews),
    _toggle('Autoplay next episode', () => settings.autoplayNext, settings.saveAutoplayNext),
    _toggle('Skip intro button', () => settings.skipSegments, settings.saveSkipSegments),
    // One slot either way, so the rows below keep their state when this one goes.
    _autoSkipRow(),
    _slot('metered', _link('On mobile data', value: settings.meteredPlayback.label, onTap: _pickMetered)),
    // A TV is on Wi-Fi or Ethernet, so its mobile counter has nothing to say.
    if (!context.tv) const MobileDataRow(),
    _link('Viewing history', icon: Icons.history,
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HistoryScreen(history)))),
    Padding(
      padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, FlickTokens.railGap, FlickTokens.pageGutter, 0),
      child: Text('Intro data provided by IntroDB (introdb.app)',
        style: (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary)),
    ),
  ]);

  void _setSize(int size) {
    final look = settings.subtitleAppearance;
    HapticFeedback.selectionClick();
    _save('size', () => settings.saveSubtitleAppearance((size: size, background: look.background)),
      () => 'Could not save subtitle text size. Still ${settings.subtitleAppearance.size}%.');
  }

  /// [edge] is the arrow pointing out of the stepper: inside a panel Left and Right move only between row actions.
  Widget _step(IconData icon, String label, LogicalKeyboardKey edge, VoidCallback? onTap) {
    final glyph = SizedBox.square(dimension: FlickTokens.minTouchTarget,
      child: Icon(icon, color: onTap == null ? FlickTokens.outline : FlickTokens.textPrimary));
    // At a limit the TV button stays focusable: excluding it would throw focus off the control just pressed.
    if (context.tv) {
      return RevealArea(child: Focus(canRequestFocus: false, skipTraversal: true, includeSemantics: false,
        onKeyEvent: (_, event) => event.logicalKey == edge ? KeyEventResult.handled : KeyEventResult.ignored,
        child: FocusFrame.button(semanticLabel: label, onActivate: onTap ?? () {}, child: glyph)));
    }
    final radius = BorderRadius.circular(FlickTokens.controlRadius);
    return Material(color: FlickTokens.surface2, borderRadius: radius,
      child: InkWell(borderRadius: radius, onTap: onTap, child: glyph));
  }

  Widget _languagePanel() {
    final look = settings.subtitleAppearance;
    final smaller = look.size > 75 ? () => _setSize(look.size - 25) : null;
    final larger = look.size < 200 ? () => _setSize(look.size + 25) : null;
    return _Panel(children: [
      _slot('audio', _link('Audio language', value: _audioName(), onTap: () => _pickLanguage(audio: true))),
      _slot('subtitles', _link('Subtitle language', value: _subtitleName(), onTap: () => _pickLanguage(audio: false))),
      const SizedBox(height: FlickTokens.railGap),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
        // Stands in for captions over video, whose size follows this setting and not the system text size.
        child: ExcludeSemantics(child: Container(
          height: 104,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: FlickTokens.surface1, borderRadius: BorderRadius.circular(FlickTokens.controlRadius)),
          child: Text('Sample subtitle', textAlign: TextAlign.center, textScaler: TextScaler.noScaling,
            style: subtitleView(look).style.copyWith(fontSize: 18 * look.size / 100)),
        )),
      ),
      const SizedBox(height: FlickTokens.railGap),
      _slot('size', Semantics(
        container: true, excludeSemantics: true,
        label: 'Subtitle text size', value: '${look.size} percent',
        increasedValue: larger == null ? null : '${look.size + 25} percent',
        decreasedValue: smaller == null ? null : '${look.size - 25} percent',
        onIncrease: larger, onDecrease: smaller,
        child: LedgerRow(title: 'Text size', trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          _step(Icons.remove, 'Smaller', LogicalKeyboardKey.arrowLeft, smaller),
          SizedBox(width: 56, child: Text('${look.size}%', textAlign: TextAlign.center,
            style: monoStyle.copyWith(color: FlickTokens.textPrimary))),
          _step(Icons.add, 'Larger', LogicalKeyboardKey.arrowRight, larger),
        ])),
      )),
      _slot('background', ToggleRow(title: 'Subtitle background', on: look.background, onTap: () {
        HapticFeedback.selectionClick();
        _save('background', () => settings.saveSubtitleAppearance((size: look.size, background: !look.background)),
          () => 'Could not save Subtitle background. Still ${settings.subtitleAppearance.background ? 'On' : 'Off'}.');
      })),
    ]);
  }

  List<Widget> _panels() => [
    _playback(),
    _languagePanel(),
    const SourcesList(),
    const _Panel(children: [UpdateRow()]),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: context.tv ? null : AppBar(title: const Text('Settings'), toolbarHeight: 48),
    body: TvSurface(title: 'Settings', back: Navigator.canPop(context), child: context.tv
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InitialFocus(child: SettingsStops(labels: _stops, selected: _stop, onSelect: _selectTv, focusNodes: _tabs)),
          const SizedBox(height: FlickTokens.railGap),
          Expanded(child: Focus(canRequestFocus: false, skipTraversal: true, includeSemantics: false, onKeyEvent: _panelKey,
            child: FadeTransition(opacity: _fade, child: IndexedStack(index: _stop, children: _panels())))),
        ])
      : Column(children: [
          Expanded(child: PageView(
            controller: _pages,
            // Locked while typing, so moving the cursor can't change stop. PageView adds the snap.
            physics: _typing ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
            onPageChanged: (_) => HapticFeedback.selectionClick(),
            children: _panels(),
          )),
          if (!_typing) SettingsDial(controller: _pages, labels: _stops),
        ])),
  );
}

/// A kept-alive page of rows. Always scrollable: normal text fits, and larger text or an error line may not.
/// Roughly how much mobile data has gone since Flick started. Hidden when Android can't say. Not a live region: it
/// changes constantly and nobody is waiting for it.
class MobileDataRow extends StatefulWidget {
  const MobileDataRow({this.read = mobileDataUsed, super.key});
  final Future<int?> Function() read;

  @override
  State<MobileDataRow> createState() => _MobileDataRowState();
}

class _MobileDataRowState extends State<MobileDataRow> {
  Timer? _timer;
  int? _used;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  Future<void> _refresh() async {
    final used = await widget.read();
    if (mounted && used != _used) setState(() => _used = used);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final used = _used;
    if (used == null) return const SizedBox.shrink();
    return Semantics(
      label: dataUsedSpoken(used),
      excludeSemantics: true,
      child: LedgerRow(title: 'Mobile data this session', subtitle: dataUsedText(used)),
    );
  }
}

class _Panel extends StatefulWidget {
  const _Panel({required this.children});
  final List<Widget> children;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(padding: panelPadding(context), children: widget.children);
  }
}
