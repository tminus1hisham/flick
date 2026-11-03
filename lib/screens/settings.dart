import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../state.dart';
import '../theme.dart';
import 'history.dart';
import 'home.dart' show HomeAction;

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

  @override
  Widget build(BuildContext context) => SafeArea(child: FocusTraversalGroup(
    policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal),
    child: ListView(
      padding: EdgeInsets.symmetric(horizontal: context.tv ? FlickTv.insetH : FlickTokens.pageGutter,
        vertical: context.tv ? FlickTv.insetV : FlickTokens.pageGutter),
      children: [
        Text('Settings', style: context.tv ? FlickTv.page : FlickText.pageTitle),
        const SizedBox(height: FlickTokens.sectionGap),
        Align(alignment: Alignment.centerLeft, child: InitialFocus(child: HomeAction(
          'Autoplay previews: ${settings.autoplayPreviews ? 'On' : 'Off'}',
          settings.autoplayPreviews ? Icons.videocam_outlined : Icons.videocam_off_outlined, _previews))),
        const SizedBox(height: FlickTokens.railGap),
        Align(alignment: Alignment.centerLeft, child: HomeAction('Viewing history', Icons.history,
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HistoryScreen(history))))),
        if (_notice != null) Semantics(liveRegion: true,
          child: Text(_notice!, style: context.tv ? FlickTv.body : FlickText.body)),
      ],
    ),
  ));
}
