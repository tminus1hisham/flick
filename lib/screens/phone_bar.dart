import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../player_engine.dart';
import '../player_keys.dart' show playerTime;
import '../theme.dart';

// media_kit's phone bar buttons carry no labels, so TalkBack read them all as "button". Each of these wraps one and
// says what it does. They listen for themselves: media_kit never rebuilds its bars.

class PhonePlayButton extends StatelessWidget {
  const PhonePlayButton(this.player, {this.child = const MaterialPlayOrPauseButton(iconSize: FlickTokens.grid * 12), super.key});
  final PlayerEngine player;
  final Widget child;

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: player.stream.playing,
    initialData: player.state.playing,
    builder: (_, playing) => Semantics(container: true, button: true, excludeSemantics: true,
      label: playing.data == true ? 'Pause' : 'Play', onTap: player.playOrPause, child: child));
}

class PhoneFullscreenButton extends StatelessWidget {
  const PhoneFullscreenButton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(container: true, button: true, excludeSemantics: true,
    label: isFullscreen(context) ? 'Exit fullscreen' : 'Fullscreen',
    onTap: () => toggleFullscreen(context), child: const MaterialFullscreenButton());
}

/// The time text, which also stands in for the seek bar: media_kit builds that itself, where no label can reach it.
class PhonePosition extends StatelessWidget {
  const PhonePosition(this.player, {required this.onNudge, this.child = const MaterialPositionIndicator(), super.key});
  final PlayerEngine player;
  final void Function(int seconds) onNudge;
  final Widget child;

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
    stream: player.stream.position,
    builder: (_, _) {
      final position = player.state.position, end = player.state.duration;
      final seekable = end > Duration.zero;
      String at(int seconds) {
        final to = position + Duration(seconds: seconds);
        return playerTime(to < Duration.zero ? Duration.zero : to > end ? end : to);
      }
      return Semantics(container: true, slider: true, excludeSemantics: true, label: 'Playback position',
        value: seekable ? '${playerTime(position)} of ${playerTime(end)}' : playerTime(position),
        increasedValue: seekable ? at(10) : null, decreasedValue: seekable ? at(-10) : null,
        onIncrease: seekable ? () => onNudge(10) : null, onDecrease: seekable ? () => onNudge(-10) : null,
        child: child);
    });
}
