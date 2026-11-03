import 'package:flutter/material.dart';

import '../kit/focus.dart';
import '../state.dart';
import '../theme.dart';
import 'history.dart';
import 'home.dart' show HomeAction;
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
        if (_notice != null) Semantics(liveRegion: true,
          child: Text(_notice!, style: context.tv ? FlickTv.body : FlickText.body)),
        const SizedBox(height: FlickTokens.sectionGap),
        Semantics(header: true, child: Text('Sources', style: context.tv ? FlickTv.railHeading : FlickText.railHeading)),
      ]),
    ),
  ));
}
