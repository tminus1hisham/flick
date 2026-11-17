import 'dart:async';

import 'package:flutter/material.dart';

import '../sleep_timer.dart';
import '../theme.dart';
import 'player_tools.dart';

/// The Sleep timer row in the player tools sheet. The sheet's builder runs once, so the row keeps its own time left.
class SleepRow extends StatefulWidget {
  const SleepRow({required this.timer, required this.live, required this.onChanged, super.key});

  final SleepTimer timer;
  final bool live;
  final ValueChanged<SleepChoice> onChanged;

  @override
  State<SleepRow> createState() => _SleepRowState();
}

class _SleepRowState extends State<SleepRow> {
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  String get _value {
    final left = widget.timer.left;
    if (left != null) return sleepLeftLabel(left);
    return widget.timer.choice == SleepChoice.endOfVideo ? 'End of video' : SleepChoice.off.label;
  }

  @override
  Widget build(BuildContext context) => ToolRow(
    icon: Icons.bedtime_outlined,
    label: 'Sleep timer',
    value: _value,
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Stops · $_value', style: monoStyle),
      const SizedBox(height: 8),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: ToolChoices<SleepChoice>(
      label: 'Sleep timer',
      options: [for (final choice in sleepChoices(live: widget.live)) (choice, choice.label)],
      value: widget.timer.choice,
      onChanged: (choice) {
        widget.onChanged(choice);
        setState(() {});
      },
    )),
    ]),
  );
}
