import 'dart:async';

import 'stream_pick.dart';

/// What playback does on a metered network. Spec: design/data-controls.md.
enum MeteredPlayback {
  ask('Ask first'),
  limit('720p or lower'),
  block("Don't stream");

  const MeteredPlayback(this.label);
  final String label;

  /// A missing or unknown saved value reads as the default.
  static MeteredPlayback parse(String? name) => values.asNameMap()[name] ?? ask;
}

enum DataPrompt { ask, blocked }

/// The sheet to show before spending mobile data, or null to go ahead. [answered]: Ask first was already accepted.
DataPrompt? dataPrompt(MeteredPlayback mode, {required bool answered}) => switch (mode) {
  MeteredPlayback.ask => answered ? null : DataPrompt.ask,
  MeteredPlayback.limit => null,
  MeteredPlayback.block => DataPrompt.blocked,
};

/// Ask first's answer holds until Flick next sees an unmetered network.
class DataSession {
  bool answered = false;
  void note({required bool metered}) {
    if (!metered) answered = false;
  }
}

final dataSession = DataSession();

/// The highest quality rank automatic choice may use on a metered network, or null for no limit.
int? dataCap(MeteredPlayback mode) => mode == MeteredPlayback.limit ? qualityRank('720p') : null;

/// [primaryGoes]: the primary button spends data. Otherwise the secondary one does.
typedef DataNotice = ({String title, String body, String primary, String secondary, bool primaryGoes});

DataNotice startNotice(DataPrompt prompt, {String? size}) => switch (prompt) {
  DataPrompt.ask => (
    title: "You're on mobile data",
    body: size == null ? 'Streaming can use several GB.' : 'This video is $size.',
    primary: 'Continue', secondary: 'Not now', primaryGoes: true,
  ),
  DataPrompt.blocked => (
    title: 'Streaming is off on mobile data',
    body: 'You can change this in Settings.',
    primary: 'Not now', secondary: 'Play this one', primaryGoes: false,
  ),
};

DataNotice overLimitNotice(String quality, {String? size}) => (
  title: 'No 720p version',
  body: size == null ? 'The smallest one is $quality.' : 'The smallest one is $quality, $size.',
  primary: 'Not now', secondary: 'Play it', primaryGoes: false,
);

const DataNotice handoffNotice = (
  title: 'Wi-Fi dropped',
  body: 'Playback is paused. Carrying on uses mobile data.',
  primary: 'Stay paused', secondary: 'Keep watching', primaryGoes: false,
);

/// Whether a sheet's result spends data. [primary] is null when it was dismissed, which never does.
bool noticeGoes(DataNotice notice, bool? primary) => primary != null && primary == notice.primaryGoes;

const _mb = 1 << 20, _gb = 1 << 30;

String _amount(int bytes, String mb, String gb) =>
    bytes >= _gb ? '${(bytes / _gb).toStringAsFixed(1)} $gb' : '${bytes ~/ _mb} $mb';

/// The counter's value. It reads the whole phone's mobile data, so it says so.
String dataUsedText(int bytes) => bytes < _mb ? 'None yet' : 'About ${_amount(bytes, 'MB', 'GB')}, all apps';

String dataUsedSpoken(int bytes) => bytes < _mb
    ? 'Mobile data this session, none yet'
    : 'Mobile data this session, about ${_amount(bytes, 'megabytes', 'gigabytes')}, all apps';

/// Watches for playback moving from an unmetered network to a metered one. Starting on metered already passed the
/// gate, so only the change counts. A failed check reads as unmetered, as [networkMetered] does.
class DataHandoff {
  DataHandoff({required this.mode, required this.metered, required this.onHandoff, this.every = const Duration(seconds: 5)});

  final MeteredPlayback Function() mode;
  final Future<bool> Function() metered;
  final Future<void> Function() onHandoff;
  final Duration every;

  Timer? _timer;
  bool? _was;
  bool _open = false;

  void start() {
    unawaited(check());
    _timer = Timer.periodic(every, (_) => unawaited(check()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> check() async {
    final now = await metered();
    dataSession.note(metered: now);
    final moved = _was == false && now;
    _was = now;
    if (!moved || _open || dataPrompt(mode(), answered: dataSession.answered) == null) return;
    _open = true;
    try {
      await onHandoff();
    } finally {
      _open = false;
    }
  }
}
