import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../kit/sheet.dart';
import '../state.dart';
import '../theme.dart';
import 'history.dart';
import 'home.dart' show HomeAction;
import 'player.dart' show subtitleLanguageChoices, subtitleLanguageName;
import 'sources.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _saving = false;
  String? _notice;

  Future<void> _previews() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await settings.saveAutoplayPreviews(!settings.autoplayPreviews);
      if (mounted) setState(() => _notice = null);
    } catch (_) {
      if (mounted) setState(() => _notice = 'Could not save preview preference. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _autoplayNext() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await settings.saveAutoplayNext(!settings.autoplayNext);
      if (mounted) setState(() => _notice = null);
    } catch (_) {
      if (mounted) setState(() => _notice = 'Could not save autoplay preference. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save(Future<void> Function() write, String failure) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await write();
      if (mounted) setState(() => _notice = null);
    } catch (_) {
      if (mounted) setState(() => _notice = failure);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    await _save(() => audio ? settings.saveAudioLanguage(picked.$1) : settings.saveSubtitleLanguage(picked.$1),
        'Could not save ${audio ? 'audio' : 'subtitle'} language. Try again.');
  }

  Future<void> _pickSize() async {
    final look = settings.subtitleAppearance;
    final picked = await _choose<int>('Subtitle text size',
      [for (var size = 75; size <= 200; size += 25) (size, '$size%')], look.size);
    final size = picked?.$1;
    if (size == null) return;
    await _save(() => settings.saveSubtitleAppearance((size: size, background: look.background)),
        'Could not save subtitle appearance. Try again.');
  }

  Future<void> _toggleBackground() {
    final look = settings.subtitleAppearance;
    return _save(() => settings.saveSubtitleAppearance((size: look.size, background: !look.background)),
        'Could not save subtitle appearance. Try again.');
  }

  String _language(String? code, String fallback) =>
      code == null ? fallback : code == 'off' ? 'Off' : subtitleLanguageName(code);

  /// Depends on the row above, so it is indented under it, and it opens and closes rather than jumping the page.
  Widget _autoSkipRow() {
    final row = AnimatedSwitcher(
      duration: FlickTokens.stateDuration,
      // The outgoing row takes no space, so the page closes up as it fades.
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [for (final row in previous) Positioned(left: 0, top: 0, child: row), ?current]),
      child: settings.skipSegments
          ? Padding(
              key: const ValueKey('auto-skip'),
              padding: const EdgeInsets.only(left: FlickTokens.railGap, top: FlickTokens.railGap),
              child: HomeAction('Auto-skip intros and recaps: ${settings.autoSkip ? 'On' : 'Off'}', Icons.keyboard_double_arrow_right,
                () => _save(() => settings.saveAutoSkip(!settings.autoSkip), 'Could not save auto-skip preference. Try again.')))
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

  @override
  Widget build(BuildContext context) => SourcesScreen(title: 'Settings', header: FocusTraversalGroup(
    policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
    child: Padding(
      padding: const EdgeInsets.all(FlickTokens.pageGutter),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: InitialFocus(child: HomeAction(
            'Autoplay previews: ${settings.autoplayPreviews ? 'On' : 'Off'}',
            settings.autoplayPreviews ? Icons.videocam_outlined : Icons.videocam_off_outlined, _previews))),
          const SizedBox(width: FlickTokens.railGap),
          Expanded(child: HomeAction('Viewing history', Icons.history,
            () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HistoryScreen(history))))),
        ]),
        const SizedBox(height: FlickTokens.railGap),
        HomeAction('Autoplay next episode: ${settings.autoplayNext ? 'On' : 'Off'}',
          Icons.skip_next_outlined, _autoplayNext),
        const SizedBox(height: FlickTokens.railGap),
        HomeAction('Skip intro button: ${settings.skipSegments ? 'On' : 'Off'}', Icons.fast_forward_outlined,
          () => _save(() => settings.saveSkipSegments(!settings.skipSegments), 'Could not save skip preference. Try again.')),
        // One slot either way, so the rows below keep their state when this one goes.
        _autoSkipRow(),
        Padding(padding: const EdgeInsets.only(top: 4),
          child: Text('Intro data provided by IntroDB (introdb.app)', style: context.tv ? FlickTv.meta : FlickText.metadata)),
        const SizedBox(height: FlickTokens.railGap),
        HomeAction('Audio language: ${_language(settings.audioLanguage, 'Automatic')}', Icons.graphic_eq,
          () => _pickLanguage(audio: true)),
        const SizedBox(height: FlickTokens.railGap),
        HomeAction('Subtitles: ${_language(settings.subtitleLanguage, 'Device language')}', Icons.subtitles_outlined,
          () => _pickLanguage(audio: false)),
        const SizedBox(height: FlickTokens.railGap),
        HomeAction('Subtitle text size: ${settings.subtitleAppearance.size}%', Icons.format_size, _pickSize),
        const SizedBox(height: FlickTokens.railGap),
        HomeAction('Subtitle background: ${settings.subtitleAppearance.background ? 'On' : 'Off'}',
          Icons.contrast, _toggleBackground),
        if (_notice != null) Semantics(liveRegion: true,
          child: Text(_notice!, style: context.tv ? FlickTv.body : FlickText.body)),
        const SizedBox(height: FlickTokens.sectionGap),
        Semantics(header: true, child: Text('Sources', style: context.tv ? FlickTv.railHeading : FlickText.railHeading)),
      ]),
    ),
  ));
}
