import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart';

import '../data_saver.dart';
import '../diagnostics.dart';
import '../kit/dial.dart';
import '../kit/choice.dart';
import '../kit/focus.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/sheet.dart';
import '../kit/tv_surface.dart';
import '../state.dart';
import '../stream_pick.dart' show maxQualityChoices;
import '../trailers.dart' show trailerPreviews;
import '../theme.dart';
import 'backup.dart';
import 'companion.dart';
import '../torrent.dart' show mobileDataUsed;
import 'history.dart';
import 'player.dart' show defaultLanguage, originalAudio, subtitleLanguageChoices, subtitleLanguageName;
import 'sources.dart';
import 'subtitle_adjustments.dart' show subtitleView;

/// The Dial: four stops turned by a wheel over a row of panels. Spec: design/settings.md.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // App holds only the updater, which installs Android APKs.
  final _stops = ['Playback', 'Language', 'Sources', 'App'];
  final _pages = PageController();
  late final _tabs = [for (final _ in _stops) FocusNode(debugLabel: 'Settings tab')];
  late final _panelScopes = [for (final _ in _stops) FocusScopeNode(debugLabel: 'Settings panel')];
  late final AnimationController _fade;
  int _stop = 0;
  bool _typing = false;
  bool _saving = false, _qualityOpen = false;
  final _qualityEntry = FocusNode(debugLabel: 'Maximum quality');
  final _qualitySelection = FocusNode(debugLabel: 'Selected maximum quality');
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
    _qualityEntry.dispose();
    _qualitySelection.dispose();
    for (final tab in _tabs) {
      tab.dispose();
    }
    for (final panel in _panelScopes) {
      panel.dispose();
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
        // A failure under the last row can sit behind the dial. Scroll it into view, clear of the dial (which the
        // panel's bottom padding stands for); focus stays where it was.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final failureContext = _failureKey.currentContext;
          final box = failureContext?.findRenderObject();
          if (failureContext == null || !failureContext.mounted || box is! RenderBox) return;
          final still = MediaQuery.disableAnimationsOf(failureContext);
          box.showOnScreen(
            rect: Offset.zero & Size(box.size.width, box.size.height + MediaQuery.paddingOf(failureContext).bottom),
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
    return FlickNotice(key: _failureKey, layout: NoticeLayout.inline, glyph: LedgerGlyph.local, sentence: failure.message,
      actions: [FlickButton('Retry',
        // Cleared first, so a repeated failure builds a new live region and is announced again.
        onPressed: () {
          setState(() => _failure = null);
          _save(slot, failure.write, failure.describe);
        })]);
  }

  /// One list slot for a control and its failure, so the failure appearing or clearing never shifts the rows below
  /// (unkeyed siblings match by index and would be rebuilt, throwing TV focus).
  Widget _slot(String slot, Widget control) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
    children: [control, ?_failureAt(slot)]);

  Widget _toggle(String title, bool Function() read, Future<void> Function(bool) save, {String? subtitle}) {
    final on = read();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ToggleRow(title: title, subtitle: subtitle, on: on, onTap: () {
        HapticFeedback.selectionClick();
        _save(title, () => save(!on), () => "Couldn't save $title. Still ${read() ? 'On' : 'Off'}.");
      }),
      ?_failureAt(title),
    ]);
  }

  /// One sheet of choices; null result means dismissed, `(value,)` a choice (value may be null = default).
  Future<(T?,)?> _choose<T>(String title, List<(T?, String)> options, T? current) =>
      showFlickSheet<(T?,)>(context, (sheet) => _ChoiceSheet<T>(title: title, options: options, current: current,
        onChoose: (value) => Navigator.pop(sheet, (value,))));

  Future<void> _pickLanguage({required bool audio}) async {
    // English is the audio default, so a saved 'en' is the same choice.
    final current = audio ? (settings.audioLanguage == defaultLanguage ? null : settings.audioLanguage) : settings.subtitleLanguage;
    final picked = await _choose<String>(audio ? 'Audio language' : 'Subtitle language', [
      (null, audio ? _defaultAudio : _defaultSubtitles),
      if (audio) (originalAudio, 'Original'),
      if (!audio) ('off', 'Off'),
      for (final (code, name) in subtitleLanguageChoices)
        if (!audio || code != defaultLanguage) (code, name),
    ], current);
    if (picked == null) return;
    await _save(audio ? 'audio' : 'subtitles',
      () => audio ? settings.saveAudioLanguage(picked.$1) : settings.saveSubtitleLanguage(picked.$1),
      () => audio ? "Couldn't save audio language. Still ${_audioName()}." : "Couldn't save subtitle language. Still ${_subtitleName()}.");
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

  String _subtitleOptionsSummary() => [
    if (settings.subtitlesForeignOnly) 'Foreign audio only',
    if (settings.forcedSubtitles) 'Forced',
    if (settings.cleanSubtitles) 'No sound descriptions',
  ].join(' · ').ifEmpty('All off');

  String _language(String? code, String fallback) =>
      code == null ? fallback : code == 'off' ? 'Off' : code == originalAudio ? 'Original' : subtitleLanguageName(code);
  static const _defaultAudio = 'English', _defaultSubtitles = 'Automatic (English)';
  String _audioName() => _language(settings.audioLanguage, _defaultAudio);
  String _subtitleName() => _language(settings.subtitleLanguage, _defaultSubtitles);

  Widget _link(String title, {String? value, IconData? icon, FocusNode? focusNode, required VoidCallback onTap}) => MergeSemantics(
    child: TvControl(child: InkWell( // stock:allow poster/row ripple, follow-up
        focusNode: focusNode, onTap: onTap, child: LedgerRow(
      title: title, subtitle: value,
      leading: icon == null ? null : Icon(icon, color: FlickTokens.textSecondary),
      // The chevron's glyph sits 8 dp inside its 24 dp box; moved out by that, its point meets the column's one right
      // edge (the gutter), with the switches and the stepper.
      trailing: SizedBox.square(dimension: FlickTokens.minTouchTarget,
        child: Align(alignment: Alignment.centerRight, child: Transform.translate(offset: const Offset(rowEdgeInset, 0),
          child: const Icon(Icons.chevron_right, color: FlickTokens.textSecondary)))),
    ))),
  );

  /// Depends on the row above, so it is indented under it, and it opens and closes rather than jumping the page.
  Widget _autoSkipRow() => Unfold(open: settings.skipSegments, child: Padding(
    padding: const EdgeInsets.only(left: FlickTokens.railGap),
    child: _toggle('Auto-skip intros and recaps', () => settings.autoSkip, settings.saveAutoSkip)));

  Widget _playback() => _Panel(children: [
    if (trailerPreviews) _toggle('Autoplay previews', () => settings.autoplayPreviews, settings.saveAutoplayPreviews),
    _toggle('Autoplay next episode', () => settings.autoplayNext, settings.saveAutoplayNext),
    _toggle('Skip intro button', () => settings.skipSegments, settings.saveSkipSegments),
    // One slot either way, so the rows below keep their state when this one goes.
    _autoSkipRow(),
    if (!context.tv) _toggle('Swipe for brightness and volume', () => settings.swipeControls, settings.saveSwipeControls),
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
      () => "Couldn't save subtitle text size. Still ${settings.subtitleAppearance.size}%.");
  }

  /// [edge] is the arrow pointing out of the stepper: inside a panel Left and Right move only between row actions.
  Widget _step(IconData icon, String label, LogicalKeyboardKey edge, VoidCallback? onTap) {
    final glyph = SizedBox.square(dimension: FlickTokens.minTouchTarget,
      child: Icon(icon, color: onTap == null ? FlickTokens.outline : FlickTokens.textPrimary));
    // At a limit the TV button stays focusable: excluding it would throw focus off the control just pressed.
    if (context.tv) {
      return RevealArea(child: Focus(canRequestFocus: false, skipTraversal: true, includeSemantics: false,
        onKeyEvent: (_, event) => event.logicalKey == edge ? KeyEventResult.handled : KeyEventResult.ignored,
        child: FocusFrame.button(semanticLabel: label, onActivate: onTap ?? () {}, child: glyph)));  // stock:allow row
    }
    final radius = BorderRadius.circular(FlickTokens.controlRadius);
    return Material(color: FlickTokens.surface2, borderRadius: radius,
      child: InkWell( // stock:allow poster/row ripple, follow-up
          borderRadius: radius, onTap: onTap, child: glyph));
  }

  Widget _languagePanel() {
    final look = settings.subtitleAppearance;
    final smaller = look.size > 75 ? () => _setSize(look.size - 25) : null;
    final larger = look.size < 200 ? () => _setSize(look.size + 25) : null;
    return _Panel(children: [
      _slot('audio', _link('Audio language', value: _audioName(), onTap: () => _pickLanguage(audio: true))),
      // With the audio it changes. Language scrolls slightly at 360x640 for it (the user's choice, 2026-11-08).
      _toggle('Stereo audio', () => settings.stereoAudio, settings.saveStereoAudio,
        subtitle: 'For TV boxes that play video without sound'),
      _slot('subtitles', _link('Subtitle language', value: _subtitleName(), onTap: () => _pickLanguage(audio: false))),
      // One row for three switches, so Language grows by a row rather than three (the user's choice, 2026-11-08).
      _link('Subtitle options', value: _subtitleOptionsSummary(), onTap: () async {
        await showFlickSheet<void>(context, (_) => const _SubtitleOptions());
        if (mounted) setState(() {});
      }),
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
          () => "Couldn't save Subtitle background. Still ${settings.subtitleAppearance.background ? 'On' : 'Off'}.");
      })),
    ]);
  }

  /// Caps automatic stream choice (Watch Now, switches, the next episode); a tapped release still plays.
  /// In App because Playback has no room at 360x640. Spec: design/settings.md.
  Widget _qualityRow() => _slot('quality', Column(mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _link('Maximum quality', icon: Icons.hd_outlined, focusNode: _qualityEntry,
        value: settings.maxQuality ?? 'Automatic', onTap: () {
          setState(() => _qualityOpen = !_qualityOpen);
          if (_qualityOpen) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _qualityOpen) _qualitySelection.requestFocus(); });
        }),
      Unfold(open: _qualityOpen, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (value, label) in <(String?, String)>[(null, 'Automatic'), for (final q in maxQualityChoices) (q, q)])
            FlickChoice(label: Text(label), selected: value == settings.maxQuality,
              focusNode: value == settings.maxQuality ? _qualitySelection : null, autofocus: value == settings.maxQuality,
              onSelected: _saving ? null : (_) async {
                if (value != settings.maxQuality) {
                  await _save('quality', () => settings.saveMaxQuality(value),
                    () => "Couldn't save maximum quality. Still ${settings.maxQuality ?? 'Automatic'}.");
                }
                if (!mounted) return;
                setState(() => _qualityOpen = false);
                WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _qualityEntry.requestFocus(); });
              }),
        ])),
        // In the fold because Playback and App must both fit 360x640. A TV is on Wi-Fi or Ethernet, so no counter there.
        _slot('metered', _link('On mobile data', icon: Icons.data_usage, value: settings.meteredPlayback.label, onTap: _pickMetered)),
        if (!context.tv) const MobileDataRow(),
      ])),
    ]));

  List<Widget> _panels() => [
    _playback(),
    _languagePanel(),
    const SourcesList(),
    // History is the app's data, not a playback setting, and Playback has no room for it at 360x640.
    // The updater installs Android APKs, so only that row is Android-only.
    _Panel(children: [
      _qualityRow(),
      _link('Viewing history', icon: Icons.history,
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HistoryScreen(history)))),
      if (device.android) const UpdateRow(),
      // The file picker is native Android, like the updater.
      if (device.android) BackupRows(onRestored: () { if (mounted) setState(() {}); }),
      if (device.tv) _link('Phone control', icon: Icons.phonelink,
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CompanionSettingsScreen()))),
      // Only the Windows release writes flick.log, the part of the report worth copying.
      if (device.desktop) const _DiagnosticsRow(),
    ]),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: context.tv ? null : AppBar(title: const Text('Settings'), toolbarHeight: 48),
    body: TvSurface(title: 'Settings', back: Navigator.canPop(context), child: context.tv
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InitialFocus(child: Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: (_, event) {
            if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
            enterScope(_panelScopes[_stop]);
            return KeyEventResult.handled;
          }, child: SettingsStops(labels: _stops, selected: _stop, onSelect: _selectTv, focusNodes: _tabs))),
          const SizedBox(height: FlickTokens.railGap),
          Expanded(child: Focus(canRequestFocus: false, skipTraversal: true, includeSemantics: false, onKeyEvent: _panelKey,
            child: FadeTransition(opacity: _fade, child: IndexedStack(index: _stop, children: [
              for (final (i, panel) in _panels().indexed)
                ExcludeFocus(excluding: i != _stop, child: FocusScope(node: _panelScopes[i], child: panel)),
            ])))),
        ])
      : LayoutBuilder(builder: (context, constraints) {
          // Round, the dial lies over the panels' foot and rows pass behind its curve, so each list ends the
          // strip's height further up. Flat tabs are a plain bar below the panels.
          final round = !dialIsFlat(context, constraints.maxWidth);
          // Sinks away for the keyboard rather than vanishing.
          final dial = Unfold(open: !_typing, alignment: Alignment.topCenter, child: SettingsDial(controller: _pages, labels: _stops));
          final media = MediaQuery.of(context);
          return Column(children: [
            // The PageView keeps its place in the tree either way, so its pages keep their state when the dial
            // turns flat or round.
            Expanded(child: Stack(children: [
              Positioned.fill(child: MediaQuery(
                data: round ? media.copyWith(padding: media.padding.copyWith(bottom: media.padding.bottom + dialStripHeight)) : media,
                child: PageView(
                  controller: _pages,
                  // Locked while typing, so moving the cursor can't change stop. PageView adds the snap.
                  physics: _typing ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
                  onPageChanged: (_) => HapticFeedback.selectionClick(),
                  children: _panels(),
                ),
              )),
              if (round) Positioned(left: 0, right: 0, bottom: 0, child: dial),
            ])),
            if (!round) dial,
          ]);
        })),
  );
}

/// A sheet of house rows, the current one marked by the slash and opened in view, so a long language list starts
/// where the viewer is rather than at the top. The remote starts on it too.
extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

/// The three subtitle switches, in a sheet behind one Language row. Each saves in one tap; a failed save keeps the
/// confirmed value and shows an inline failure with Retry under its row.
class _SubtitleOptions extends StatefulWidget {
  const _SubtitleOptions();

  @override
  State<_SubtitleOptions> createState() => _SubtitleOptionsState();
}

class _SubtitleOptionsState extends State<_SubtitleOptions> {
  ({String title, bool on})? _failure;

  Future<void> _set(String title, bool on, Future<void> Function(bool) save) async {
    HapticFeedback.selectionClick();
    setState(() => _failure = null);
    try {
      await save(on);
    } catch (_) {
      await settings.restoreSaved();
      if (mounted) setState(() => _failure = (title: title, on: on));
      return;
    }
    if (mounted) setState(() {});
  }

  Widget _row(String title, String subtitle, bool Function() read, Future<void> Function(bool) save) {
    final on = read();
    final failure = _failure;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ToggleRow(title: title, subtitle: subtitle, on: on, onTap: () => _set(title, !on, save)),
      if (failure != null && failure.title == title)
        FlickNotice(
          layout: NoticeLayout.inline,
          glyph: LedgerGlyph.local,
          sentence: "Couldn't save $title",
          cause: 'Still ${on ? 'On' : 'Off'}.',
          actions: [FlickButton('Retry', onPressed: () => _set(title, failure.on, save))],
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => InitialFocus(child: SingleChildScrollView(child: Padding(
    padding: const EdgeInsets.symmetric(vertical: FlickTokens.pageGutter),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
        child: Semantics(header: true,
          child: Text('Subtitle options', style: context.tv ? FlickTv.railHeading : FlickText.railHeading)),
      ),
      const SizedBox(height: FlickTokens.railGap),
      _row('Only when the audio is foreign', 'Off when the audio is already in your subtitle language',
        () => settings.subtitlesForeignOnly, settings.saveSubtitlesForeignOnly),
      _row('Forced subtitles', 'Signs and other-language lines, even with subtitles off',
        () => settings.forcedSubtitles, settings.saveForcedSubtitles),
      _row('Remove sound descriptions', 'Drops [door slams] and NAME: from text subtitles, from the next video',
        () => settings.cleanSubtitles, settings.saveCleanSubtitles),
    ]),
  )));
}

class _ChoiceSheet<T> extends StatefulWidget {
  const _ChoiceSheet({required this.title, required this.options, required this.current, required this.onChoose, super.key});
  final String title;
  final List<(T?, String)> options;
  final T? current;
  final ValueChanged<T?> onChoose;

  @override
  State<_ChoiceSheet<T>> createState() => _ChoiceSheetState<T>();
}

class _ChoiceSheetState<T> extends State<_ChoiceSheet<T>> {
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _current.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: 0.5);
    });
  }

  String _query = '';

  @override
  Widget build(BuildContext context) => InitialFocus(child: Padding(
    padding: const EdgeInsets.all(FlickTokens.railGap),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Semantics(header: true, child: Text(widget.title, style: context.tv ? FlickTv.railHeading : FlickText.cardTitle))),
        FlickButton.icon(Icons.close, label: 'Close ${widget.title}', onPressed: () => Navigator.pop(context)),
      ]),
      if (widget.options.length > 8) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
        child: TextField(onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
          decoration: const InputDecoration(labelText: 'Search languages', prefixIcon: Icon(Icons.search)))),
      Flexible(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (value, label) in widget.options.where((option) => option.$2.toLowerCase().contains(_query)))
          _Choice(key: value == widget.current ? _current : null, label: label, selected: value == widget.current,
            onTap: () => widget.onChoose(value)),
        if (!widget.options.any((option) => option.$2.toLowerCase().contains(_query)))
          Padding(padding: const EdgeInsets.all(12), child: Text('No matching languages', style: context.tv ? FlickTv.body : FlickText.body)),
      ]))),
    ]),
  ));
}

/// One option: the house slash and bold text when selected, which TalkBack hears as selected in a group.
class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.selected, required this.onTap, super.key});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  // FocusFrame makes its own node, so the state has to be merged into it to be read with the label.
  Widget build(BuildContext context) => MergeSemantics(child: Semantics(
    selected: selected,
    inMutuallyExclusiveGroup: true,
    child: RevealArea(child: FocusFrame.button(  // stock:allow row
      autofocus: selected,
      semanticLabel: label,
      onActivate: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: FlickTokens.minTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: FlickTokens.grid * 2, vertical: FlickTokens.grid * 2),
          child: ExcludeSemantics(child: Row(children: [
            if (selected) ...[const SlashMarker(), const SizedBox(width: FlickTokens.grid * 2)],
            Expanded(child: Text(label, style: (context.tv ? FlickTv.body : FlickText.button)
              .copyWith(color: FlickTokens.textPrimary, fontWeight: selected ? FontWeight.bold : null))),
          ])),
        ),
      ),
    )),
  ));
}

/// Builds the diagnostics report and puts it on the clipboard; the row's own line says how it went.
class _DiagnosticsRow extends StatefulWidget {
  const _DiagnosticsRow();

  @override
  State<_DiagnosticsRow> createState() => _DiagnosticsRowState();
}

class _DiagnosticsRowState extends State<_DiagnosticsRow> {
  static const _idle = 'App version, device and recent logs, for reporting a problem';
  String _line = _idle;
  bool _busy = false, _failed = false;
  Timer? _reset;

  Future<void> _copy() async {
    if (_busy) return;
    _reset?.cancel();
    setState(() { _busy = true; _failed = false; _line = 'Gathering…'; });
    try {
      await Clipboard.setData(ClipboardData(text: await diagnosticsReport()));
      if (!mounted) return;
      setState(() => _line = 'Copied');
      // Said once here; a live region on the focusable row would re-read its whole label on every change.
      SemanticsService.sendAnnouncement(View.of(context), 'Copied', Directionality.of(context));
      _reset = Timer(const Duration(seconds: 3), () { if (mounted) setState(() => _line = _idle); });
    } catch (_) {
      if (mounted) setState(() { _failed = true; _line = _idle; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
    MergeSemantics(child: FocusFrame.button(  // stock:allow row
      onActivate: _copy,
      compact: false,
      child: LedgerRow(title: 'Copy diagnostics', subtitle: _line, crossfade: true,
        leading: const Icon(Icons.content_copy, color: FlickTokens.textSecondary)),
    )),
    if (_failed)
      FlickNotice(layout: NoticeLayout.inline, glyph: LedgerGlyph.local, sentence: "Couldn't copy the diagnostics",
        cause: 'The clipboard did not accept it.',
        actions: [FlickButton('Retry', onPressed: _copy)]),
  ]);
}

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

/// A kept-alive page of rows. Always scrollable: normal text fits, and larger text or an error line may not.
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
