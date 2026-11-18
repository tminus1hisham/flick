import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../kit/calibration.dart';
import '../kit/focus.dart';
import '../kit/tv_surface.dart';
import '../theme.dart';

class VolumePanel extends StatelessWidget {
  const VolumePanel({required this.stream, required this.readVolume, required this.onChanged, required this.onMute, super.key});
  final Stream<double> stream;
  final double Function() readVolume;
  final ValueChanged<double> onChanged;
  final VoidCallback onMute;

  @override
  Widget build(BuildContext context) => StreamBuilder<double>(stream: stream, builder: (context, _) {
    final volume = readVolume().clamp(0.0, 100.0);
    void step(double delta) => onChanged((readVolume() + delta).clamp(0.0, 100.0));
    Widget action(IconData icon, String label, VoidCallback callback) => Tooltip(message: label,
      child: FocusFrame.button(iconOnly: true, semanticLabel: label, onActivate: callback,
        child: SizedBox.square(dimension: 48, child: Icon(icon, size: 20))));
    return Padding(padding: const EdgeInsets.all(FlickTokens.railGap),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text('Volume', style: context.tv ? FlickTv.meta : FlickText.button)),
          Text('${volume.round()}%', style: monoStyle),
          action(Icons.close, 'Close volume', () => Navigator.pop(context)),
        ]),
        Semantics(label: 'Volume', value: '${volume.round()} percent',
          increasedValue: volume < 100 ? '${(volume + 5).clamp(0, 100).round()} percent' : null,
          decreasedValue: volume > 0 ? '${(volume - 5).clamp(0, 100).round()} percent' : null,
          onIncrease: volume < 100 ? () => step(5) : null,
          onDecrease: volume > 0 ? () => step(-5) : null,
          child: TvControl(child: Focus(autofocus: true, onKeyEvent: (node, event) {
            if (event is KeyUpEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft || event.logicalKey == LogicalKeyboardKey.arrowRight) {
              step(event.logicalKey == LogicalKeyboardKey.arrowRight ? 5 : -5);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          }, child: LayoutBuilder(builder: (context, box) {
            void point(double x) => onChanged((x / box.maxWidth * 100).clamp(0.0, 100.0).roundToDouble());
            return ExcludeSemantics(child: GestureDetector(behavior: HitTestBehavior.opaque,
              onTapDown: (event) => point(event.localPosition.dx),
              onHorizontalDragUpdate: (event) => point(event.localPosition.dx),
              child: SizedBox(height: 48, child: Center(child: CalibrationRail(value: volume / 100)))));
          })))),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          action(volume == 0 ? Icons.volume_off : Icons.volume_up, volume == 0 ? 'Unmute' : 'Mute', onMute),
          action(Icons.remove, 'Decrease volume', () => step(-5)),
          action(Icons.add, 'Increase volume', () => step(5)),
        ]),
      ]));
  });
}
