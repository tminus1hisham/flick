import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../kit/hover_icon.dart';
import '../kit/route.dart';
import '../kit/focus.dart';
import '../kit/notice.dart' show FlickNotice, LedgerGlyph, NoticeLayout;
import '../kit/pressable.dart' show FlickButton;
import '../history.dart';
import '../addons.dart' show Subtitle, dramaWaveId, DramaWaveException;
import '../addons.dart' as catalog show Video, Meta;
import '../suggestions.dart';
import 'completion.dart';
import '../chapters.dart';
import '../audio_focus.dart';
import '../audio_sync.dart';
import 'audio_sync_row.dart';
import '../data_saver.dart';
import '../net_speed.dart' show hlsLimit;
import '../playback.dart';
import '../companion.dart';
import '../companion_playback.dart';
import '../media_controls.dart';
import 'companion.dart';
import '../player_engine.dart';
import '../desktop_fullscreen.dart';
import '../pip.dart';
import 'desktop_pip.dart';
import '../live.dart';
import '../queue.dart';
import '../kit/sidebar.dart';
import '../kit/sheet.dart';
import '../kit/popover.dart';
import '../kit/choice.dart';
import 'picture_fit.dart';
import 'player_feedback.dart';
import 'player_toast.dart';
import 'lock_layer.dart';
import 'player_tools.dart';
import 'torrent_notice.dart';
import 'live_queue.dart';
import 'live_player.dart';
import 'movie_queue.dart';
import '../player_keys.dart' show LiveSeekRange, liveSeekRange;
import '../skip.dart';
import '../stall.dart';
import '../state.dart';
import '../stream_pick.dart';
import '../stream_start.dart';
import '../subtitle_hash.dart';
import '../subtitles.dart';
import '../swipe_controls.dart';
import '../offline_subtitles.dart';
import '../theme.dart';
import '../torrent.dart';
import '../touch_lock.dart';
import '../upnext.dart';
import '../sleep_timer.dart';
import 'sleep_row.dart';
import '../widgets.dart';
import 'buffering.dart';
import 'phone_bar.dart';
import 'playback_failure.dart';
import '../kit/live_loading.dart';
import 'seek.dart';
import 'skip_button.dart';
import 'speed.dart';
import 'subtitle_adjustments.dart';
import 'offline_subtitles.dart';
import 'upnext.dart';
import 'tv_player.dart';
import 'episodes.dart';
import 'volume.dart';
import 'drama_controls.dart';

/// Phone Live and DramaWave pages are portrait; fullscreen, movies and TV remain immersive.
Future<void> setPlayerPresentation({bool portrait = false}) async {
  // Dispatch both before yielding so a quick Back cannot leave a late rotation lock.
  await Future.wait([
    SystemChrome.setEnabledSystemUIMode(
      portrait ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
    ),
    SystemChrome.setPreferredOrientations(
      portrait
          ? [DeviceOrientation.portraitUp]
          : [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    ),
  ]);
}

typedef Caption = ({
  SubtitleTrack track,

  /// Addon or stream subtitle file; null for embedded tracks and Off.
  String? url,
  String lang,
  String label,
  String detail,
});

const _subtitleLanguages = <String, (String, String)>{
  'eng': ('en', 'English'),
  'spa': ('es', 'Spanish'),
  'fre': ('fr', 'French'),
  'fra': ('fr', 'French'),
  'ger': ('de', 'German'),
  'deu': ('de', 'German'),
  'por': ('pt', 'Portuguese'),
  'ita': ('it', 'Italian'),
  'dut': ('nl', 'Dutch'),
  'nld': ('nl', 'Dutch'),
  'pol': ('pl', 'Polish'),
  'rus': ('ru', 'Russian'),
  'tur': ('tr', 'Turkish'),
  'ara': ('ar', 'Arabic'),
  'swa': ('sw', 'Swahili'),
  'jpn': ('ja', 'Japanese'),
  'chi': ('zh', 'Chinese'),
  'zho': ('zh', 'Chinese'),
  'kor': ('ko', 'Korean'),
  'hin': ('hi', 'Hindi'),
  'ukr': ('uk', 'Ukrainian'),
  'swe': ('sv', 'Swedish'),
  'dan': ('da', 'Danish'),
  'nor': ('no', 'Norwegian'),
  'fin': ('fi', 'Finnish'),
  'ces': ('cs', 'Czech'),
  'cze': ('cs', 'Czech'),
  'ell': ('el', 'Greek'),
  'gre': ('el', 'Greek'),
  'ron': ('ro', 'Romanian'),
  'rum': ('ro', 'Romanian'),
  'hun': ('hu', 'Hungarian'),
  'ind': ('id', 'Indonesian'),
  'vie': ('vi', 'Vietnamese'),
  'tha': ('th', 'Thai'),
  'heb': ('he', 'Hebrew'),
  'und': ('und', 'Unknown language'),
};

/// Stremio uses ISO 639-2; platform locales and some embedded tracks use 639-1.
String subtitleLanguage(String code) {
  final base = code.toLowerCase().split(RegExp('[-_]')).first;
  return _subtitleLanguages[base]?.$1 ?? base;
}

/// One (code, name) per language, for pickers.
final subtitleLanguageChoices = {
  for (final e in _subtitleLanguages.values) e.$1: e.$2,
}.entries.where((e) => e.key != 'und').map((e) => (e.key, e.value)).toList();

String subtitleLanguageName(String code) {
  final normalized = subtitleLanguage(code);
  for (final entry in _subtitleLanguages.values) {
    if (entry.$1 == normalized) return entry.$2;
  }
  return code.isEmpty ? 'Unknown language' : code;
}

/// The saved audio preference that asks for the release's own track rather than a language.
const originalAudio = 'original';

/// Audio and captions are English until Settings > Language says otherwise.
const defaultLanguage = 'en';

/// Silent Retries before a title that never started shows Retry. A test seam.
int silentStartRetries = 3;

/// Match language rather than a track ID, which can change between files/opens.
/// [originalAudio] takes the track the file marks default, which is usually the original, else the first.
AudioTrack? preferredAudioTrack(
  List<AudioTrack> tracks,
  String? preference, {
  AudioTrack? choice,
}) {
  final audio = tracks.where((t) => t.id != 'auto' && t.id != 'no');
  if (choice == null && preference == originalAudio) {
    return audio.where((t) => t.isDefault == true).firstOrNull ??
        audio.firstOrNull;
  }
  final language = subtitleLanguage(
    (choice == null ? preference ?? defaultLanguage : choice.language) ?? 'und',
  );
  if (choice != null) {
    final exact = audio
        .where(
          (t) =>
              t.id == choice.id &&
              subtitleLanguage(t.language ?? 'und') == language,
        )
        .firstOrNull;
    if (exact != null) return exact;
  }
  if (language.isEmpty || language == 'und') {
    return null;
  }
  return audio
      .where((t) => subtitleLanguage(t.language ?? 'und') == language)
      .firstOrNull;
}

/// A per-video choice wins on Retry; persisted preferences match fresh tracks by language.
/// [foreignOnly] leaves captions off when the audio is already in their
/// language; then, or with no preference and same-language audio, [forced]
/// picks a forced track in the audio's language ([forcedIds], or "forced" in
/// its title).
Caption? preferredCaption(
  List<Caption> captions, {
  String? preference,
  Caption? choice,
  required String deviceLanguage,
  required String? audioLanguage,
  required String selectedId,
  Set<String> streamUrls = const {},
  String? savedUrl,
  bool foreignOnly = false,
  bool forced = false,
  Set<String> forcedIds = const {},
}) {
  if (choice?.track.id == 'no' || choice == null && preference == 'off') {
    return (
      track: SubtitleTrack.no(),
      url: null,
      lang: choice?.lang ?? subtitleLanguage(deviceLanguage),
      label: 'Off',
      detail: '',
    );
  }
  if (choice != null) {
    final match = captions
        .where(
          (c) => choice.url != null
              ? c.url == choice.url
              : c.track.id == choice.track.id,
        )
        .firstOrNull;
    if (match != null) return match;
  }
  if (choice == null && savedUrl != null) {
    final saved = captions.where((c) => c.url == savedUrl).firstOrNull;
    if (saved != null) return saved;
  }
  final language = subtitleLanguage(
    choice?.lang ?? preference ?? deviceLanguage,
  );
  bool isForced(Caption c) =>
      forcedIds.contains(c.track.id) ||
      (c.track.title ?? '').toLowerCase().contains('forced');
  final audio = subtitleLanguage(audioLanguage ?? '');
  final engineChose = selectedId != 'auto' && selectedId != 'no';
  final sameAudio = audio == language;
  // Automatic choice only: a manual pick, Off and a saved caption returned above.
  if (choice == null &&
      (preference == null && (sameAudio || engineChose) ||
          foreignOnly && sameAudio)) {
    // No captions wanted, but a forced track still translates the scenes in
    // another language.
    return forced && sameAudio && !engineChose
        ? captions.where((c) => isForced(c) && c.lang == audio).firstOrNull
        : null;
  }
  final matching = captions.where((c) => c.lang == language);
  // A full track before a forced one, which covers only foreign dialogue.
  for (final pool in [
    matching.where((c) => !isForced(c)),
    matching.where(isForced),
  ]) {
    final pick =
        pool.where((c) => streamUrls.contains(c.url)).firstOrNull ??
        pool.where((c) => c.url != null).firstOrNull ??
        pool.firstOrNull;
    if (pick != null) return pick;
  }
  return null;
}

/// The ids of subtitle tracks the file flags forced, from mpv's `track-list`
/// JSON. Anything unreadable gives none.
Set<String> forcedSubtitleIds(String trackList) {
  try {
    final tracks = jsonDecode(trackList);
    if (tracks is! List) return const {};
    return {
      for (final t in tracks)
        if (t is Map && t['type'] == 'sub' && t['forced'] == true) '${t['id']}',
    };
  } on FormatException {
    return const {};
  }
}

/// Embedded subtitle tracks: mpv lists files added by sub-add as numbered tracks
/// too, so leave out the ids in [added].
List<SubtitleTrack> embeddedSubtitles(
  List<SubtitleTrack> tracks,
  Iterable<String> added,
) => [
  for (final t in tracks)
    if (t.id != 'auto' &&
        t.id != 'no' &&
        !t.uri &&
        !t.data &&
        !added.contains(t.id))
      t,
];

/// The id of the subtitle track sub-add just added and selected, or null if it
/// didn't load: mpv then leaves [sid] on the previous track. [trackList] is
/// mpv's `track-list` as JSON; [known] are the ids of files added earlier.
String? addedSubtitle(String trackList, String sid, Iterable<String> known) {
  if (known.contains(sid)) return null;
  final tracks = jsonDecode(trackList);
  return tracks is List &&
          tracks.any(
            (t) =>
                t is Map &&
                t['type'] == 'sub' &&
                '${t['id']}' == sid &&
                t['external'] == true,
          )
      ? sid
      : null;
}

/// Whether playback stopping is a failure rather than the video ending. Past
/// 90% (Stremio's CREDITS_THRESHOLD_COEF) or with an unknown duration it ended:
/// .ts files and some MKVs overstate their duration. Earlier endings need a
/// stream error with an empty buffer, or confirmed terminal completion.
bool stoppedEarly({
  required bool started,
  required bool error,
  required Duration position,
  required Duration duration,
  required Duration buffer,
  bool live = false,
  bool confirmed = false,
}) {
  if (!started) return true;
  if (live) return true;
  if (duration <= Duration.zero || position >= duration * 0.9) return false;
  return confirmed || (error && buffer - position < const Duration(seconds: 1));
}

/// media_kit's top and bottom button bars (`buttonBarHeight`), and a margin the
/// height of its seek bar (`seekBarContainerHeight`) above the bottom one, so a
/// tap aimed at the seek bar never seeks by 10 s.
const _barHeight = 64.0, _seekBarHeight = 36.0;

/// Width of the back 10 s · play/pause · forward 10 s group in the middle of
/// the player.
const primaryBarWidth = FlickTokens.grid * 60;

/// Half the width of the player's middle, where taps never seek: a third of
/// the width, and never narrower than the button group plus a margin, so a
/// double tap on a button can't seek as well. [skew] is how far uneven side
/// insets (a display cutout in media_kit's fullscreen) can move the group.
double seekMiddle(double width, {double skew = 0}) {
  const group = primaryBarWidth + FlickTokens.grid * 8;
  return (width / 3 > group ? width / 3 : group) / 2 + skew;
}

/// Which way a double tap at [p] seeks (design/seek.md): -1 left, 1 right, 0 in
/// the middle ([seekMiddle]) or the [top]/[bottom] control bands.
int seekZone(
  Offset p,
  Size s, {
  required double top,
  required double bottom,
  double skew = 0,
}) {
  if (p.dy < top || p.dy > s.height - bottom) return 0;
  final half = seekMiddle(s.width, skew: skew);
  if (p.dx < s.width / 2 - half) return -1;
  if (p.dx > s.width / 2 + half) return 1;
  return 0;
}

/// Where a ±[seconds] nudge lands: on from a seek still [pending], within the
/// video.
Duration nudgeTarget({
  required Duration position,
  Duration? pending,
  required Duration duration,
  required int seconds,
  Duration start = Duration.zero,
}) {
  final to = (pending ?? position) + Duration(seconds: seconds);
  if (to < start) return start;
  return to > duration ? duration : to;
}

/// One burst of ±10 s nudges (design/seek.md): where it will seek, and the
/// side and running total the ripple shows. The player seeks to [settle] once
/// the taps stop.
class SeekBurst {
  Duration? _target;
  int side = 0, total = 0;

  void cancel() {
    _target = null;
    _landing = null;
    side = 0;
    total = 0;
  }

  /// Adds a nudge; false (nothing to show) without a seekable interval.
  bool nudge(
    int seconds, {
    required Duration position,
    required Duration duration,
    Duration start = Duration.zero,
  }) {
    if (duration <= start) return false;
    _target = nudgeTarget(
      position: position,
      pending: _target,
      duration: duration,
      seconds: seconds,
      start: start,
    );
    final s = seconds.sign;
    total = s == side ? total + seconds.abs() : seconds.abs();
    side = s;
    return true;
  }

  /// Ends the burst: where to seek, or null. [total] stays for the fade-out.
  Duration? settle([DateTime? now]) {
    final target = _target;
    _target = null;
    side = 0;
    if (target != null) {
      _landing = target;
      _settledAt = now ?? DateTime.now();
    }
    return target;
  }

  Duration? _landing;
  DateTime _settledAt = DateTime(0);

  /// Whether position report [p] is current. For a moment after a seek mpv can
  /// still report the time from before it, and the next burst must not count
  /// from that (found on the phone: taps 0.6 s apart lost 10 s on a torrent).
  /// Until a report lands near the target, or 2 s pass, others are stale.
  bool current(Duration p, [DateTime? now]) {
    final landing = _landing;
    if (landing == null) return true;
    final near = (p - landing).abs() <= const Duration(milliseconds: 1500);
    final late =
        (now ?? DateTime.now()).difference(_settledAt) >
        const Duration(seconds: 2);
    if (!near && !late) return false;
    _landing = null;
    return true;
  }
}

/// Which taps seek (design/seek.md). A tap is one pointer, still and short. A
/// double tap on a side opens a burst; while it's open every tap on that side
/// counts. A second pointer, a drag or a cancel voids the tap in progress.
class SeekTaps {
  int? _pointer;
  Offset _down = Offset.zero;
  Duration _downAt = Duration.zero;
  bool _void = false;
  Offset _lastUp = Offset.zero;
  Duration? _lastUpAt;
  int _lastZone = 0;

  void down(int pointer, Offset p, Duration t) {
    if (_pointer != null) {
      _void = true;
      return;
    }
    _pointer = pointer;
    _down = p;
    _downAt = t;
    _void = false;
  }

  void move(int pointer, Offset p) {
    if (pointer == _pointer && (p - _down).distance > kTouchSlop) _void = true;
  }

  void cancel(int pointer) {
    if (pointer != _pointer) return;
    _pointer = null;
    _lastUpAt = null;
  }

  /// The side to seek towards for this tap (-1, 1), or 0. [zone] is
  /// [seekZone] of the tap, [burst] the side of the open burst or 0.
  int up(
    int pointer,
    Offset p,
    Duration t, {
    required int zone,
    required int burst,
  }) {
    if (pointer != _pointer) return 0;
    _pointer = null;
    if (_void ||
        zone == 0 ||
        (p - _down).distance > kTouchSlop ||
        t - _downAt >= kLongPressTimeout) {
      _lastUpAt = null;
      return 0;
    }
    if (zone == burst) return zone;
    final last = _lastUpAt;
    if (last != null &&
        zone == _lastZone &&
        // Like Android: from the first release to the second press.
        _downAt - last <= kDoubleTapTimeout &&
        (p - _lastUp).distance <= kDoubleTapSlop) {
      _lastUpAt = null;
      return zone;
    }
    _lastUp = p;
    _lastUpAt = t;
    _lastZone = zone;
    return 0;
  }
}

enum _TracksView { subtitles, audio, adjustments }

/// The system bars, rotation and desktop window state outside the player.
void restorePlayerChrome() {
  if (device.desktop) {
    _PlayerScreenState._pipFromFullscreen = false;
    final small = PictureInPicture.desktopActive
        ? PictureInPicture.leaveDesktop()
        : Future<void>.value();
    _PlayerScreenState._windowRestore = small
        .then(
          (_) => setDesktopFullscreen(_PlayerScreenState._windowWasFullscreen),
        )
        .catchError((Object e) => debugPrint('restore fullscreen: $e'))
        .whenComplete(() => _PlayerScreenState._windowRestore = null);
  }
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setPreferredOrientations([]);
}

class PlayerScreen extends StatefulWidget {
  /// Set while a player pops for the next episode, so its dispose leaves the
  /// bars, rotation and window fullscreen as they are for the player that follows.
  static bool handingOff = false;

  /// The next desktop player enters fullscreen once it has recorded the
  /// window state to restore on exit (resuming after a GPU reset).
  static bool fullscreenOnOpen = false;

  const PlayerScreen({
    required this.title,
    this.source = '',
    this.starter,
    this.panelShown = false,
    this.headers = const {},
    this.subtitles = const [],
    this.downloadId,
    this.offlineSubtitle,
    this.playback,
    this.start,
    this.restart = false,
    this.partialMeta = false,
    this.filename,
    this.size,
    this.hash,
    this.torrent,
    this.next,
    this.resolveEpisode,
    this.touchLock,
    this.live = false,
    this.resolveLive,
    this.liveEvent,
    this.liveChannel,
    this.liveClient,
    this.onStarted,
    this.exactResume = false,
    this.companionRequest,
    this.engine,
    this.prepared = false,
    this.initialVolume,
    this.initialRate,
    this.onFeedProgress,
    this.onFeedNext,
    this.onFeedSelect,
    this.onFeedSuspend,
    super.key,
  });
  final Playback? playback;
  final String? companionRequest;

  /// Feed sessions own their engines; a prepared engine must not be opened again.
  final PlayerEngine? engine;
  final bool prepared;
  final double? initialVolume, initialRate;
  final void Function(Duration position, bool prepare)? onFeedProgress;
  final Future<void> Function(int direction)? onFeedNext;
  final Future<void> Function(NextStream next)? onFeedSelect;
  final VoidCallback? onFeedSuspend;

  /// Explicit start for this open; Retry continues from the current position.
  final Duration? start;
  final bool restart;
  final bool partialMeta;
  final bool exactResume;
  bool get resumingExact => exactResume || starter?.resume != null;
  final bool live;
  final LiveEvent? liveEvent;
  final LiveChannel? liveChannel;
  final LiveClient? liveClient;
  final VoidCallback? onStarted;
  final Future<LiveSource> Function()? resolveLive;
  final String? filename, hash;
  final int? size;

  /// Shown when there is no [playback], e.g. for a pasted magnet link.
  final String title;
  final Map<String, String> headers;
  final List<Subtitle> subtitles;
  final String? downloadId;
  final OfflineSubtitle? offlineSubtitle;

  /// The torrent behind [source] when it is the engine's loopback stream.
  final ({TorrentEngine engine, int id})? torrent;

  /// The next episode, for Up Next; the route pops with its `resolve()` answer. Null for movies.
  final Future<NextUp?>? next;
  final Future<Object?> Function(catalog.Video)? resolveEpisode;

  /// Shared by the videos `play` moves through; otherwise this screen's own.
  final TouchLock? touchLock;

  /// An addon stream URL, the local torrent stream server or a downloaded file. Empty with a [starter].
  final String source;

  /// Chooses the stream, and the next one when this one fails or is too slow.
  final StreamStarter? starter;

  /// See [BufferingPanel.initiallyShown].
  final bool panelShown;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  late LiveEvent? _currentEvent = widget.liveEvent;
  int? _switchSport;
  int? get _loadingSport =>
      widget.live ? _switchSport ?? _currentEvent?.sport ?? 90 : null;
  late LiveChannel? _currentChannel = widget.liveChannel;
  bool _queueShowing = false,
      _sheetShowing = false,
      _movieAdvancing = false,
      _episodesShowing = false;
  final _queueProgress = MovieQueueProgress();
  String get _displayTitle => widget.live && _currentEvent != null
      ? '${_currentEvent!.name} · ${_currentChannel!.name}'
      : widget.playback?.title ?? widget.title;
  bool get _hasQueue =>
      widget.playback?.type == 'movie' || widget.liveClient != null;
  late LiveSource _source = (url: widget.source, headers: widget.headers);
  // What's playing: the widget's stream, or whichever the starter last adopted.
  late ({TorrentEngine engine, int id})? _torrent = widget.torrent;
  late String? _filename = widget.filename, _hash = widget.hash;
  late int? _size = widget.size;
  late List<Subtitle> _streamSubtitles = widget.subtitles;
  String _quality = 'Unknown';
  // Automatic switching (design/autostream.md).
  bool _starting = false, _switching = false, _failedWhileSwitching = false;
  // Nothing at all is left, or nothing that wouldn't step quality up (a dead stream may still use those).
  bool _noMoreStreams = false, _noSlowerStream = false;
  // Between _open() and the new file loading, position reports still come from the outgoing file.
  bool _loadingFile = false;
  // Reopened for a viewer who had paused: _started is false again, but they haven't asked to play.
  bool _openedPaused = false;
  final _stuck = StuckWatch();
  DateTime? _seekedAt;
  int _switches = 0, _peakRate = 0;
  // Skipping (design/skip.md). A message waits in _toastOnStart until there is a picture to show it over.
  Segments? _segments;
  SkipTracker? _skips;
  final _skipOffer = ValueNotifier<SkipKind?>(null);
  String? _toastOnStart;
  final _toast = ValueNotifier<String?>(null);

  /// The torrent notice is up, so the loading panel steps aside.
  bool _noticeOpen = false;
  Timer? _toastTimer;
  final _openedScreenAt = DateTime.now();
  bool _firstFrameLogged = false;
  late final PlayerEngine _player = widget.engine ?? newPlayerEngine();
  bool _feedForeground = true, _feedEndHandled = false;
  Duration _companionLast = Duration.zero;
  bool _companionAdvancing = false;
  int _companionSamples = 0;
  final _pauseWait = PauseWait();
  final _settle = StartSettle();
  final _earlyEnd = EarlyEndCheck();
  final _downloadOwner = Object();
  late final _downloadManager = downloads;
  bool _downloadPriority = false;
  int? _appliedPauseWait = 3;
  final _subs = <StreamSubscription>[];
  bool _started = false;
  String? _error;
  bool _retrying = false;
  double _unmutedVolume = 100;
  // Buffering panel (addon playback). An episode runs from open() to the first
  // frame or the error screen (_opening), or from a stall's start to its end.
  DateTime? _since;
  bool _opening = false;
  // Where the current Starting episode opened: mpv can report it before the first frame.
  Duration _openedAt = Duration.zero;
  double? _lastProgress;
  bool _online = true;
  Timer? _ticker, _reveal;
  bool _panel = false, _languages = false, _loading = false, _fetched = false;
  bool _manual = false, _autoPicked = false, _bitrateSent = false;
  bool _audioPicked = false, _audioPending = false, _autoPicking = false;
  int _trackGeneration = 0;
  AudioTrack? _audioChoice, _failedAudio;
  String? _audioFailure;
  Caption? _captionChoice;
  Caption? _captionRestore;
  String? _catalogueError, _subtitleError, _notice, _language, _pending;
  String _search = '';
  _TracksView _trackView = _TracksView.subtitles;
  final _languageSearch = TextEditingController();
  List<Subtitle> _catalogue = [];
  final _entryFocus = FocusNode();
  final _speedEntryFocus = FocusNode(debugLabel: 'Playback speed');
  final _speedOpen = ValueNotifier(false);
  bool _speedUsed = false;

  /// media_kit shows its bars on every touch. A swipe or double-tap seek
  /// remounts them hidden, the same remount the speed popover uses.
  final _hush = ValueNotifier(0);
  void _hushBars() {
    _speedUsed = false;
    _hush.value++;
  }

  final _headingFocus = FocusNode();
  final _tvLanguageFocus = FocusNode(debugLabel: 'Subtitle language');
  final _trackCloseFocus = FocusNode(debugLabel: 'Close subtitles');
  late final _tvLanguageChoice = FocusNode(
    debugLabel: 'Selected subtitle language',
    onKeyEvent: (_, event) {
      if (_languages &&
          event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _trackCloseFocus.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
  );
  final _scrolls = <String, ScrollController>{};
  SubtitleTrack? _selected;
  Caption? _failed;
  String? _applicationError;
  String? _lastPlaybackError;
  // Subtitle file text and the mpv track id it was added as, by URL.
  final _subtitleFiles = <String, String>{};
  late OfflineSubtitle? _offlineSubtitle = widget.offlineSubtitle;
  final _added = <String, String>{};
  late SubtitleAppearance _appearance = settings.subtitleAppearance;
  late final _timing = SubtitleTiming(
    (seconds) => _player.setProperty('sub-delay', '$seconds'),
  );
  // open() resets state.position to 0 until mpv reports time-pos; Retry and the stop check use this instead.
  Duration _pos = Duration.zero;
  Timer? _checkpoint;
  Duration? _savedPosition;
  ResumeSource? _savedSource;
  ResumeSource? _lastSource;
  Duration? _resumePosition;
  Duration _duration = Duration.zero;
  bool _restartCommitted = false, _restartSaving = false;
  Future<catalog.Meta?>? _completionMeta;
  catalog.Meta? _knownMeta;
  bool _metadataComplete = false;
  Future<TitleSuggestions>? _suggestions;
  bool _completionHandled = false;
  late bool _nextReady = widget.next == null;
  // ±10 s seek (design/seek.md): taps add up and seek once, 400 ms after the
  // last, so a torrent clears its piece deadlines once per burst.
  final _taps = SeekTaps();
  final _burst = SeekBurst();
  Timer? _seekTimer;
  // (side, total) of the open burst. A notifier: the layer also lives in
  // media_kit's fullscreen route, which this State's setState doesn't reach.
  final _seek = ValueNotifier<(int, int)>((0, 0));
  // Up Next (design/upnext.md). _token invalidates a commit in flight on dispose.
  NextUp? _next;
  Future<Object?>? _resolved;
  UpNextView? _shown;
  Timer? _countdown;
  Duration _counted = Duration.zero;
  bool _dismissed = false, _forced = false, _resolving = false;
  bool _committed = false, _completed = false, _endedEarly = false;
  int _token = 0;
  // media_kit 2.0.1 never rebuilds its button bars when the theme changes
  // (its updateShouldNotify is inverted), so the Next button listens itself.
  final _nextBar = ValueNotifier(0);
  final _tvRefresh = ValueNotifier(0);

  /// The buffering panel alone: its clock, percentage and offline line.
  final _bufferTick = ValueNotifier(0);

  /// The TV controls' bar is up (or a panel, which brings it).
  bool _tvBar = false;
  (int, bool, bool)? _tvShown;

  /// mpv reports the position and buffer with nearly every frame. The controls need a rebuild only when what they show
  /// changes: the second while they are up, and the Up Next card or Live's seekable range coming or going.
  void _tvTick() {
    if (!device.tv) return;
    final next = _next, position = _player.state.position;
    final shown = (
      _tvBar || _pip.active || _seek.value.$1 != 0 ? position.inSeconds : -1,
      next != null && _upNextView(next, position).visible,
      _liveRange.value != null,
    );
    if (shown == _tvShown) return;
    _tvShown = shown;
    _tvRefresh.value++;
  }
  final _controlNotice = ValueNotifier<String?>(null);
  final _liveRange = ValueNotifier<LiveSeekRange?>(null);
  final _inlineQueue = GlobalKey();
  final _video = GlobalKey<VideoState>();
  late final _pip = PictureInPicture(
    onStop: () => _player.pause().catchError(_showError),
    onCommand: (action) => _mediaCommand(action, null).catchError(_showError),
  );
  bool _pipSeekable = true;

  /// Android's mini window greys its seek buttons for Live without a range.
  void _pipRange() {
    final seekable = !widget.live || _liveRange.value != null;
    if (seekable == _pipSeekable) return;
    _pipSeekable = seekable;
    _pip.seekable(seekable);
  }

  bool get _androidPip =>
      !kIsWeb && !device.tv && defaultTargetPlatform == TargetPlatform.android;
  bool get _desktopPip => !kIsWeb && device.desktop;

  /// Whether the window was fullscreen when the mini player opened; shared
  /// with the next episode's player, which inherits the mini window.
  static bool _pipFromFullscreen = false;

  // Only the last player out restores the system bars, rotation and window.
  static int _live = 0;
  static bool _windowWasFullscreen = false;
  static Future<void>? _windowRestore;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    companionPlayback.attach(this, _companionState, _companionCommand);
    if (_mediaOwner) {
      mediaControls.attach(this, _mediaCommand);
      _mediaUpdate();
    }
    audioFocus.attach(
      this,
      pause: () => _player.pause().catchError(_showError),
      resume: () {
        if (mounted && !_player.state.playing) {
          _player.playOrPause().catchError(_showError);
        }
      },
      denied: () {
        if (mounted) _controlNotice.value = audioBusy;
      },
    );
    audioFocus.playing(this, _player.state.playing);
    final playback = widget.playback;
    _knownMeta =
        playback?.meta ??
        (playback == null ? null : downloadedSeriesMeta(playback));
    _metadataComplete = playback?.meta != null && !widget.partialMeta;
    if (!widget.live && playback != null) {
      _pos =
          widget.start ??
          history.position(
            playback.type,
            playback.videoId,
            scope: playback.scope,
          );
      if (_pos > Duration.zero) _resumePosition = _pos;
      _checkpoint = Timer.periodic(const Duration(seconds: 5), (_) {
        _saveProgress();
        _sampleRate();
        _watchStuck();
      });
    }
    if (widget.live) {
      _checkpoint = Timer.periodic(const Duration(seconds: 5), (tick) {
        _watchStuck();
        final smooth = _started && _since == null && _player.state.playing;
        _liveSteady = smooth ? _liveSteady + const Duration(seconds: 5) : Duration.zero;
        if (_liveSteady >= steadyLimit) _liveAttempts = 0;
      });
    }
    widget.starter?.confirmTorrents = () async {
      if (!mounted) return false;
      setState(() => _noticeOpen = !settings.torrentNoticeSeen);
      final accepted = await confirmTorrents(context);
      if (mounted) setState(() => _noticeOpen = false);
      return accepted;
    };
    if (widget.starter != null || widget.live || widget.torrent != null) {
      _dataHandoff.start();
    }
    // Panels and sheets open while paused too, when no position report comes.
    _tvRefresh.addListener(_syncSkip);
    _controlNotice.addListener(_syncSkip);
    _loadSegments();
    // The loading panel shows from the first frame; the rest of _init is asynchronous.
    if (widget.starter != null) {
      _opening = true;
      _since = DateTime.now();
    }
    _openSleep();
    PlayerScreen.handingOff = false;
    if (_live++ == 0 && device.desktop && _windowRestore == null) {
      _windowWasFullscreen = desktopFullscreen.value;
    }
    if (PlayerScreen.fullscreenOnOpen && device.desktop) {
      PlayerScreen.fullscreenOnOpen = false;
      setDesktopFullscreen(
        true,
      ).catchError((Object e) => debugPrint('resume fullscreen: $e'));
    }
    _pagePresentation();
    screenBrightness.open();
    _pip.addListener(_pipChanged);
    if (_androidPip || _desktopPip) _pip.init();
    if (_androidPip) {
      _pipSeekable = !widget.live;
      _pip.seekable(_pipSeekable);
      _liveRange.addListener(_pipRange);
    }
    _subs
      ..add(
        _player.stream.position.listen((p) {
          if (_loadingFile) return;
          final wasPending = _earlyEnd.pending;
          _earlyEnd.position(p);
          if (wasPending && !_earlyEnd.pending) {
            _completed = _endedEarly = false;
          }
          _tvTick();
          // Before the early return: a seek to the start must reset Up Next.
          _upNext(p);
          _prepareCompletion(p);
          final position = watchPosition(
            p,
            started: _started,
            opening: _opening,
            completed: _completed,
          );
          if (position != null && _burst.current(position)) _pos = position;
          final progress = p - _companionLast;
          if (_started &&
              !_opening &&
              _player.state.playing &&
              !_player.state.buffering &&
              progress > Duration.zero &&
              progress <= const Duration(seconds: 5)) {
            _companionSamples++;
            _companionAdvancing = _companionSamples >= 2;
          } else {
            _companionSamples = 0;
            _companionAdvancing = false;
          }
          _companionLast = p;
          if (p <= Duration.zero) return;
          if (_liveDropped &&
              _player.state.playing &&
              !_player.state.buffering) {
            // It wasn't over after all.
            _liveDropped = false;
            _endEpisode();
          }
          if (_stuck.position(p) && !_opening && !_player.state.buffering) {
            _endEpisode();
          }
          _pauseWait.position(p, DateTime.now());
          _syncPauseWait();
          if (!_started) {
            _lastSource = widget.starter?.checkpointSource;
            // Errors before playback started weren't fatal after all.
            _started = true;
            _livePlayed = true;
            _silentRetries = 0;
            if (_queueProgress.started()) {
              widget.onStarted?.call();
              if (widget.onStarted == null &&
                  widget.playback?.type == 'movie') {
                final pending = movieQueue.items
                    .where(
                      (m) => m.sameMovie(
                        widget.playback!.videoId,
                        null,
                        scope: widget.playback!.scope,
                      ),
                    )
                    .firstOrNull;
                if (pending != null) movieQueue.remove(pending);
              }
            }
            _lastPlaybackError = null;
            if (_error != null && mounted) setState(() => _error = null);
            if (!_firstFrameLogged) {
              _firstFrameLogged = true;
              // Device measurement (adb logcat -s flutter): tap to first frame.
              debugPrint(
                'flick-metric tap ${DateTime.now().difference(_openedScreenAt).inMilliseconds} ms',
              );
            }
          }
          if (_opening && p != _openedAt) {
            // A viewer who opened paused has nothing to wait for.
            if (_player.state.playing) _settle.start(p);
            _endEpisode();
            if (_player.state.buffering) _beginEpisode(opening: false);
          } else if (_settle.position(p, buffering: _player.state.buffering) &&
              mounted) {
            setState(() {});
          }
          // Once there is a picture: mpv's first position can come 10 s before
          // one, and the toast would run out behind the title.
          final waiting = _toastOnStart;
          if (waiting != null && !_opening && !_settle.holding) {
            _toastOnStart = null;
            _showToast(waiting);
          }
          _autoPick();
          _syncTiming();
          _checkSkip(p);
          _syncSkip();
          _commitRestart();
        }),
      )
      ..add(
        _player.stream.tracks.listen((_) {
          if (mounted) setState(() {});
          _autoPick();
        }),
      )
      ..add(
        _player.stream.track.listen((_) {
          if (mounted) setState(() {});
          _syncTiming();
        }),
      )
      ..add(
        _player.stream.completed.listen((done) {
          if (done &&
              !widget.live &&
              _started &&
              stoppedEarly(
                started: true,
                error: false,
                confirmed: true,
                position: _pos,
                duration: _player.state.duration,
                buffer: _player.state.buffer,
              )) {
            _completed = true; // ignore mpv's close-to-zero position reset
            _endedEarly = true;
            _countdown?.cancel();
            _countdown = null;
            _earlyEnd.schedule(
              _pos,
              idle: () async => mounted && await _mpvStopped(),
              ended: () {
                if (mounted) _fatalError();
              },
              recovered: () {
                if (mounted) _completed = _endedEarly = false;
              },
            );
            return;
          }
          _earlyEnd.cancel();
          _completed = done;
          _endedEarly = done && _stoppedEarly;
          if (_endedEarly) _fatalError();
          if (done && !_endedEarly && sleepTimer.videoEnded()) {
            _showToast(_sleepToast);
          }
          _upNext();
          if (widget.playback?.type == 'movie' &&
              _queueProgress.completed(
                done: done,
                stoppedEarly: _endedEarly,
                failed:
                    !_started ||
                    _opening ||
                    _error != null ||
                    _lastPlaybackError != null,
                hasNext:
                    movieQueue.items.isNotEmpty &&
                    sleepTimer.allowsAutoplay(true),
                panelOpen: _queueShowing || _panel,
              )) {
            if (mounted && !_queueShowing) _showQueue(context, automatic: true);
          }
          _showCompletion();
        }),
      )
      ..add(
        _player.stream.playing.listen((playing) {
          audioFocus.playing(this, playing);
          if (playing && _controlNotice.value == audioBusy) {
            _controlNotice.value = null;
          }
          if (!playing) _saveProgress();
          _pausedAt = playing ? null : _pausedAt ?? DateTime.now();
          if (!playing && _settle.holding) {
            _settle.cancel();
            if (mounted) setState(() {});
          }
          if (playing) _openedPaused = false;
          _syncSkip();
          if (_androidPip) _pip.playing(playing);
          _mediaUpdate();
          if (device.tv) _tvRefresh.value++;
          if (!playing && _lastPlaybackError != null) _checkStopped();
        }),
      )
      ..add(
        _player.stream.volume.listen((_) {
          if (device.tv) _tvRefresh.value++;
        }),
      )
      ..add(
        _player.stream.duration.listen((d) {
          if (d > Duration.zero) _duration = d;
          if (device.tv) _tvRefresh.value++;
          _mediaUpdate();
          _upNext();
          final t = _torrent, size = _size;
          if (_bitrateSent || t == null || size == null || d.inSeconds <= 0) {
            return;
          }
          _bitrateSent = true;
          // Best-effort: without it the engine assumes 1 MiB/s.
          t.engine.bitrate(t.id, size ~/ d.inSeconds).catchError((_) {});
        }),
      )
      ..add(
        _player.stream.buffer.listen((_) => _tvTick()),
      )
      ..add(_player.stream.buffering.listen(_onBuffering))
      ..add(
        _player.stream.bufferingPercentage.listen((_) {
          if (_since != null) _bufferTick.value++;
        }),
      )
      ..add(_player.stream.rate.listen((_) => _mediaUpdate()))
      ..add(_player.stream.error.listen(_showError));
    _init().catchError(_showError);
    if (widget.playback != null && widget.starter == null) _fetchSubtitles();
    widget.next?.then(
      (next) {
        if (!mounted) return;
        setState(() => _next = next);
        _mediaUpdate();
        _nextReady = true;
        _nextBar.value++;
        _upNext();
        _showCompletion();
      },
      onError: (Object e) {
        _nextReady = true;
        debugPrint('up next: $e');
        _showCompletion();
      },
    );
  }

  Future<void> _commitRestart() async {
    final p = widget.playback, meta = _knownMeta;
    if (_restartCommitted ||
        _restartSaving ||
        !_started ||
        _opening ||
        !_companionAdvancing ||
        p == null ||
        meta == null ||
        p.type != 'series') {
      return;
    }
    final cursor = history.restartCursor(p.type, meta.id, scope: meta.scope);
    if (!widget.restart && (cursor == null || cursor.videoId == p.videoId)) {
      _restartCommitted = true;
      return;
    }
    _restartCommitted = _restartSaving = true;
    try {
      await history.startRestart(
        meta.id,
        WatchProgress(
          type: p.type,
          videoId: p.videoId,
          scope: p.scope,
          title: p.title,
          subtitle: p.subtitle,
          poster: p.poster,
          position: Duration.zero,
          duration: Duration.zero,
          isNext: true,
        ),
        meta.videos.map((v) => v.id),
        titleScope: meta.scope,
      );
    } catch (_) {
      _showToast('Could not save restart progress. Try Restart again.');
    } finally {
      _restartSaving = false;
    }
  }

  Future<catalog.Meta?> _loadCompletionMeta() async {
    final p = widget.playback;
    if (p == null) {
      return null;
    }
    if (p.meta != null && !widget.partialMeta) {
      return p.meta;
    }
    try {
      final id = p.type == 'series'
          ? p.scope?.titleId ?? p.videoId.split(':').first
          : p.videoId;
      final meta = await addons.scopedMeta(p.type, id, p.scope);
      if (mounted) {
        _knownMeta = meta;
        _metadataComplete = true;
      }
      return meta;
    } catch (_) {
      return _knownMeta;
    }
  }

  void _prepareCompletion(Duration position) {
    if (_suggestions != null ||
        widget.live ||
        widget.playback == null ||
        _player.state.duration <= Duration.zero ||
        position < _player.state.duration - const Duration(seconds: 30)) {
      return;
    }
    if (_knownMeta != null &&
        widget.playback!.type == 'series' &&
        nextReleasedVideo(_knownMeta!.videos, widget.playback!.videoId) !=
            null) {
      return;
    }
    _completionMeta ??= _loadCompletionMeta();
    _suggestions = _completionMeta!.then(
      (meta) =>
          meta == null ||
              !_metadataComplete ||
              meta.type == 'series' &&
                  nextReleasedVideo(meta.videos, widget.playback!.videoId) !=
                      null
          ? noSuggestions
          : suggestTitles(meta, addons, history),
    );
  }

  Future<void> _showCompletion() async {
    if (widget.onFeedNext != null) return;
    final p = widget.playback;
    if (!mounted ||
        _completionHandled ||
        !_completed ||
        _endedEarly ||
        _earlyEnd.pending ||
        !_started ||
        _opening ||
        _error != null ||
        _lastPlaybackError != null ||
        widget.live ||
        p == null ||
        !{'movie', 'series'}.contains(p.type) ||
        !_nextReady ||
        _next != null ||
        _committed ||
        _queueShowing ||
        _sheetShowing ||
        _panel ||
        _episodesShowing ||
        p.type == 'movie' && movieQueue.items.isNotEmpty) {
      return;
    }
    _completionHandled = true;
    _sheetShowing = true;
    _tvRefresh.value++;
    try {
      _saveProgress();
      if (_video.currentState?.isFullscreen() == true) {
        await _lock.leave(() => _video.currentState?.exitFullscreen());
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        _completionHandled = false;
        return;
      }
      _completionMeta ??= _loadCompletionMeta();
      if (p.type == 'series' &&
          (widget.starter == null || widget.partialMeta)) {
        final meta = await _completionMeta;
        if (!mounted) return;
        final following = meta == null
            ? null
            : nextReleasedVideo(meta.videos, p.videoId);
        if (following != null) {
          _next = (
            episode: (
              label: episodeLabel(following.season, following.episode),
              title: following.title,
              thumbnail: following.thumbnail,
            ),
            resolve: () async => TitleNext(
              episodePlayback(meta!, following),
              partialMeta: !_metadataComplete,
            ),
          );
          _completionHandled = false;
          _upNext(_pos);
          return;
        }
      }
      _suggestions ??= _completionMeta!.then(
        (meta) => meta == null || !_metadataComplete
            ? noSuggestions
            : suggestTitles(meta, addons, history),
      );
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          !_completed ||
          _endedEarly) {
        return;
      }
      final meta = _knownMeta;
      final result = await showCompletion(
        context,
        (_) => FutureBuilder<catalog.Meta?>(
          future: _completionMeta,
          initialData: meta,
          builder: (_, snapshot) => CompletionPanel(
            playback: p,
            meta: snapshot.data,
            suggestions: _suggestions!,
            downloadedOnly: !_metadataComplete,
          ),
        ),
      );
      if (!mounted) return;
      if (result is ReplayCurrent) {
        _pos = Duration.zero;
        _savedPosition = null;
        _completionHandled = false;
        await _open(Duration.zero);
      } else if (result is TitleNext) {
        _handOff();
        popForNext(context, result);
      } else if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } finally {
      _sheetShowing = false;
      if (mounted) {
        _tvRefresh.value++;
        if (ModalRoute.of(context)?.isCurrent == true) {
          _entryFocus.requestFocus();
        }
      }
    }
  }

  Future<void> _showQueue(
    BuildContext routeContext, {
    bool automatic = false,
  }) async {
    if (_queueShowing || _sheetShowing || _movieAdvancing || _retrying) return;
    if (_panel) _togglePanel(false);
    if (_portraitLive && _video.currentState?.isFullscreen() != true) {
      FocusScope.of(context).unfocus();
      final panel = _inlineQueue.currentContext;
      if (panel != null) await Scrollable.ensureVisible(panel);
      return;
    }
    _queueShowing = true;
    _tvRefresh.value++;
    try {
      if (widget.live) {
        final event = _currentEvent,
            channel = _currentChannel,
            client = widget.liveClient;
        if (event == null || channel == null || client == null) return;
        await showPlaybackSidebar<void>(
          routeContext,
          (_) => LiveQueuePanel(
            client: client,
            event: event,
            channel: channel,
            onSwitch: _switchLive,
          ),
          mobileSheet: false,
        );
      } else {
        final choice = await showPlaybackSidebar<MovieChoice>(
          routeContext,
          (_) => MovieQueueScreen(
            picking: true,
            initial: automatic ? movieQueue.items.firstOrNull : null,
          ),
        );
        if (choice != null && mounted) await _leaveForMovie(choice);
      }
    } finally {
      _queueShowing = false;
      if (widget.liveClient != null) {
        widget.liveClient!.cancelPrepared().catchError((_) {});
      }
      if (mounted) _tvRefresh.value++;
      _resumeMovieQueue();
    }
  }

  void _resumeMovieQueue() {
    if (!_queueProgress.release(panelOpen: _panel || _queueShowing)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _completed &&
          movieQueue.items.isNotEmpty &&
          ModalRoute.of(context)?.isCurrent == true) {
        _showQueue(context, automatic: true);
      }
    });
  }

  Future<void> _leaveForMovie(MovieChoice choice) async {
    _earlyEnd.cancel();
    if (_movieAdvancing || !mounted) return;
    _movieAdvancing = true;
    try {
      await _player.pause();
      if (_video.currentState?.isFullscreen() == true) {
        await _lock.leave(() => _video.currentState?.exitFullscreen());
      }
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _handOff();
        popForNext(context, MovieNext(choice));
      }
    } catch (e) {
      if (mounted) _showError(e);
    } finally {
      _movieAdvancing = false;
    }
  }

  Future<bool> _switchLive(LiveEvent event, LiveChannel channel) async {
    _earlyEnd.cancel();
    if (_retrying || !mounted) return false;
    setState(() {
      _retrying = true;
      _switchSport = event.sport;
    });
    var handedOff = false;
    try {
      final source = await widget.liveClient!.prepare(channel);
      if (!mounted ||
          (!_queueShowing &&
              !(_portraitLive &&
                  !_pip.active &&
                  _video.currentState?.isFullscreen() != true))) {
        return false;
      }
      await widget.liveClient!.commit(source);
      if (!mounted) return false;
      handedOff = true;
      _source = source;
      _resetLive();
      _livePlayed = false;
      _currentEvent = event;
      _currentChannel = channel;
      _liveRange.value = null;
      _added.clear();
      _captionRestore = null;
      _selected = null;
      _timing.clear();
      unawaited(_audioSync.newVideo());
      _lastPlaybackError = null;
      setState(() => _error = null);
      await _open(Duration.zero);
      _tvRefresh.value++;
      return true;
    } catch (e) {
      if (mounted && handedOff) _showError(e);
      return false;
    } finally {
      if (!handedOff) {
        widget.liveClient!.cancelPrepared().catchError((_) {});
      }
      if (mounted) {
        setState(() {
          _retrying = false;
          _switchSport = null;
        });
      }
    }
  }

  void _pipChanged() {
    if (_pip.active) widget.onFeedSuspend?.call();
    if (mounted && !device.tv) {
      _video.currentState?.update(subtitleViewConfiguration: _subtitleView());
    }
    if (mounted) setState(() {});
  }

  Future<void> _enterPip() async {
    if (_desktopPip) return _enterDesktopPip();
    if (_video.currentState?.isFullscreen() == true) {
      await _video.currentState?.exitFullscreen();
    }
    if (!mounted) {
      return;
    }
    if (!await _pip.enter() && mounted) {
      _controlNotice.value =
          'Picture-in-picture is unavailable. Check the app’s picture-in-picture permission in Android settings.';
    }
  }

  Future<void> _enterDesktopPip() async {
    if (_pip.active) return;
    if (_panel) _togglePanel(false);
    _pipFromFullscreen = desktopFullscreen.value;
    await setDesktopFullscreen(false);
    if (!mounted) return;
    final width = _player.state.width, height = _player.state.height;
    final entered = await _pip.enter(
      aspect: width != null && height != null && width > 0 && height > 0
          ? width / height
          : null,
    );
    if (!entered && mounted) {
      _controlNotice.value = 'Picture-in-picture is unavailable.';
    }
  }

  Future<void> _leaveDesktopPip() async {
    final restored = await _pip.exit();
    final fullscreen = _pipFromFullscreen;
    _pipFromFullscreen = false;
    if (!restored) {
      // Fullscreen from a window that never came back would hide the problem.
      if (mounted) {
        _controlNotice.value =
            'The full window didn’t come back. Drag its edge or maximise it.';
      }
      return;
    }
    if (fullscreen) await setDesktopFullscreen(true);
  }

  /// Close in the mini player: the full window returns without the player.
  Future<void> _closeDesktopPip() async {
    _pipFromFullscreen = false;
    await _pip.exit();
    if (mounted) Navigator.pop(context);
  }

  bool get _portraitLive => widget.live && !device.tv;
  bool get _dramaWave =>
      widget.playback?.scope?.provider == 'bundled:$dramaWaveId';

  Future<void> _pagePresentation() => setPlayerPresentation(
    portrait: _portraitLive || _dramaWave && !device.tv,
  );

  UpNextView _upNextView(NextUp next, Duration position) => upNextView(
    position: position,
    duration: _dramaWave ? Duration.zero : _player.state.duration,
    dismissed: _dismissed,
    // Short dramas offer the next episode after the final frame, with no early countdown.
    forced: _forced || _dramaWave && _completed && !_dismissed,
    autoplay: _autoplay,
    counted: _counted,
    resolving: _resolving,
    outro: outroStart(_segments, _player.state.duration),
  );

  /// Re-evaluates Up Next after anything that can change it: resets on a seek
  /// back, prefetches once the card shows, runs the countdown timer only while
  /// the card could count, and plays the next episode after a genuine end.
  void _upNext([Duration? position]) {
    if (_earlyEnd.pending || _retrying) return;
    if (widget.onFeedNext != null) {
      if (!mounted || !_feedForeground || _pip.active || _committed) return;
      if (ModalRoute.of(context)?.isCurrent != true &&
          _video.currentState?.isFullscreen() != true) {
        return;
      }
      final clear =
          !_panel && !_sheetShowing && !_queueShowing && !_episodesShowing;
      widget.onFeedProgress?.call(
        position ?? _player.state.position,
        clear &&
            _autoplay &&
            _player.state.playing &&
            !_player.state.buffering &&
            !_completed,
      );
      if (!_completed) _feedEndHandled = false;
      if (_completed &&
          !_endedEarly &&
          _started &&
          clear &&
          _autoplay &&
          !_feedEndHandled) {
        _feedEndHandled = true;
        unawaited(_feedMove(1, automatic: true));
      }
      return;
    }
    final next = _next;
    if (!mounted) return;
    if (next == null) {
      _showCompletion();
      return;
    }
    final p = position ?? _player.state.position;
    final at = upNextAt(
      _player.state.duration,
      outro: outroStart(_segments, _player.state.duration),
    );
    // Not at 0: open() (Retry) reports 0 until mpv seeks to
    // its start, and that is no seek back.
    if (at != null && p > Duration.zero && p < at) {
      _counted = Duration.zero;
      _dismissed = false;
    }
    final view = _upNextView(next, p);
    // From 80% in, so the next episode's torrent (added by resolve) has its
    // metadata and peers long before the hand-off.
    final total = _player.state.duration;
    if (view.visible || (total > Duration.zero && p >= total * 0.8)) {
      _prefetch(next);
    }
    if (view.visible && _shown?.visible != true) {
      // media_kit's fullscreen is a route above this one: leave it so the
      // card (and its stop controls) can be seen while it counts.
      if (_video.currentState?.isFullscreen() == true) {
        _lock.leave(() => _video.currentState?.exitFullscreen());
      }
    } else if (!view.visible && _shown?.visible == true) {
      // The card's controls are gone: hand focus back to the player.
      if (!device.tv) _entryFocus.requestFocus();
    }
    if (view.visible && _autoplay && !_committed) {
      _countdown ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } else {
      _countdown?.cancel();
      _countdown = null;
    }
    if (_completed &&
        !_committed &&
        onCompletion(
              stoppedEarly: _endedEarly,
              visible: view.visible,
              autoplay: _autoplay,
              dismissed: _dismissed,
              panel: _panel || _episodesShowing,
            ) ==
            CompletionStep.now) {
      _commit();
      return;
    }
    if (view != _shown) setState(() => _shown = view);
    _syncSkip();
  }

  void _tick() {
    if (_episodesShowing || _retrying) return;
    if (device.desktop && ModalRoute.of(context)?.isCurrent != true) return;
    final next = _next;
    if (next == null || !mounted) return;
    final eligible = countdownEligible(
      visible: _upNextView(next, _player.state.position).visible,
      autoplay: _autoplay,
      committed: _committed,
      playing: _player.state.playing,
      buffering: _player.state.buffering,
      panel: _panel,
    );
    if (eligible && _counted < countdownLength) {
      _counted += const Duration(seconds: 1);
    }
    if (eligible && _counted >= countdownLength) {
      _commit();
    } else {
      _upNext();
    }
  }

  /// Another player follows this one: keep the sleep timer and the screen state.
  void _handOff() {
    sleepTimer.handOff();
    PlayerScreen.handingOff = true;
    // Registered now: the popped route is disposed a frame later, and the
    // next player must not start before that teardown is done.
    if (_retired == null) retirePlayer((_retired = Completer<void>()).future);
  }

  Completer<void>? _retired;

  /// Calls resolve() once and caches it; the error, if any, reaches _commit.
  Future<Object?> _prefetch(NextUp next) =>
      _resolved ??= Future.sync(next.resolve)..ignore();

  Future<void> _showEpisodes(BuildContext routeContext) async {
    final meta = widget.playback?.meta;
    final resolve = widget.resolveEpisode;
    if (meta == null ||
        resolve == null ||
        _episodesShowing ||
        _committed ||
        _retrying) {
      return;
    }
    _sheetShowing = _episodesShowing = true;
    _tvRefresh.value++;
    try {
      final result = await showPlaybackSidebar<Object?>(
        routeContext,
        (_) => EpisodesPanel(
          meta: meta,
          current: widget.playback!.videoId,
          resolve: resolve,
          position: _player.state.position,
          duration: _player.state.duration,
        ),
        mobileSheet: false,
        barrierLabel: 'Close episodes',
        aboveBar: true,
      );
      if (result == null || !mounted || _committed) return;
      if (result is NextStream && widget.onFeedSelect != null) {
        try {
          await widget.onFeedSelect!(result);
        } catch (_) {
          if (mounted) {
            _controlNotice.value = 'Could not open this episode. Try again.';
          }
        }
        return;
      }
      _committed = true;
      _earlyEnd.cancel();
      _cancelSeek();
      await _player.pause().catchError(_showError);
      if (_video.currentState?.isFullscreen() == true) {
        await _lock.leave(() => _video.currentState?.exitFullscreen());
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      _handOff();
      popForNext(context, result);
    } finally {
      _sheetShowing = _episodesShowing = false;
      if (mounted) {
        _tvRefresh.value++;
        if (!_committed) _upNext();
      }
    }
  }

  /// The one way to the next episode: bar button, card button, countdown end
  /// and completion. Pops with the resolved answer if this route is still on top.
  Future<void> _commit({bool forced = false}) async {
    if (widget.onFeedNext != null) {
      await _feedMove(1);
      return;
    }
    if (device.desktop && ModalRoute.of(context)?.isCurrent != true) return;
    _earlyEnd.cancel();
    final next = _next;
    if (next == null || _committed || _retrying || !mounted) return;
    final token = ++_token;
    _countdown?.cancel();
    _countdown = null;
    setState(() {
      _committed = true;
      _forced = forced;
      _resolving = true;
    });
    _nextBar.value++;
    _syncSkip();
    _player.pause().catchError((Object e) => debugPrint('pause: $e'));
    Object? result;
    var ok = false;
    try {
      result = await _prefetch(next);
      ok = true;
    } catch (e) {
      debugPrint('up next resolve: $e');
    }
    // media_kit's fullscreen is a route of its own above this one.
    if (ok && mounted && _video.currentState?.isFullscreen() == true) {
      await _lock.leave(() => _video.currentState?.exitFullscreen());
    }
    if (!mounted || token != _token) return;
    if (ok && ModalRoute.of(context)?.isCurrent == true) {
      if (result is! PickStream) _handOff();
      popForNext(context, result);
      return;
    }
    // Failed (or covered by another route): hide the card so nothing retries
    // by itself; the bar button tries again.
    setState(() {
      if (!ok) _resolved = null;
      _committed = _forced = _resolving = false;
      _dismissed = true;
      _counted = Duration.zero;
    });
    _nextBar.value++;
    _upNext();
  }

  Future<void> _setAutoplay(bool on) async {
    try {
      await settings.saveAutoplayNext(on);
    } catch (_) {
      await settings.restoreSaved();
      if (mounted) {
        _controlNotice.value = 'Could not save autoplay. Try again.';
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _counted = Duration.zero;
    });
    _upNext();
  }

  bool get _stoppedEarly => stoppedEarly(
    live: widget.live,
    started: _started,
    error: _lastPlaybackError != null,
    position: _pos,
    duration: _player.state.duration,
    buffer: _player.state.buffer,
  );

  /// Live recovery: attempts since playback was last steady, and the stall being timed.
  int _liveAttempts = 0;
  Duration _liveSteady = Duration.zero, _liveStall = Duration.zero;
  Timer? _liveRetry;

  /// This channel has shown a picture, so it is worth reopening unasked.
  bool _livePlayed = false;

  /// The stream ended or failed by itself: the player reads as paused, but nobody paused it.
  bool _liveDropped = false;
  DateTime? _pausedAt;

  void _resetLive() {
    _liveRetry?.cancel();
    _liveAttempts = 0;
    _liveSteady = _liveStall = Duration.zero;
    _liveDropped = false;
    _hlsCeiling = null;
  }

  /// Out of sight on a phone or TV, where nothing may start playing. A dropped stream has no pause to show for it.
  bool get _away =>
      !device.desktop &&
      const {
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      }.contains(WidgetsBinding.instance.lifecycleState);

  bool get _livePaused =>
      _openedPaused ||
      _away ||
      (!_liveDropped && !_loadingFile && !_player.state.playing);

  /// Whether the drop hit a player that was playing. mpv reports the end of the file as a pause, so only a pause
  /// that was already there counts as one.
  bool get _wasPlaying {
    final at = _pausedAt;
    return at == null ||
        DateTime.now().difference(at) < const Duration(seconds: 2);
  }

  /// Opens the same channel again at the live edge, or asks once the attempts are used up.
  void _recoverLive() {
    if (_liveRetry?.isActive == true) return;
    final delay = _livePlayed ? liveRetryDelay(_liveAttempts) : null;
    if (delay == null) {
      // Stop it first: a stream recovering behind the failure screen would play unseen.
      _player.pause().catchError((Object e) => debugPrint('pause: $e'));
      _liveDropped = false;
      _showFailure();
      return;
    }
    _liveRetry = Timer(delay, () {
      // Recovered, paused, offline or already being replaced: _poll asks again if it still needs to.
      if (!mounted ||
          _since == null ||
          !_online ||
          _livePaused ||
          _retrying ||
          _error != null) {
        return;
      }
      _liveAttempts++;
      debugPrint('flick-metric live retry $_liveAttempts');
      _retry(auto: true);
    });
  }

  void _fatalError() {
    if (!mounted) return;
    if (widget.live &&
        _livePlayed &&
        _error == null &&
        (_liveDropped || _opening || _wasPlaying)) {
      // _poll takes it from here, once it knows whether the network is up.
      _liveDropped = true;
      if (_since == null) _beginEpisode(opening: false);
      return;
    }
    if (widget.resumingExact && !_starting && !_retrying) {
      _showFailure();
      return;
    }
    switch (onStreamFailure(
      hasStarter: widget.starter != null,
      switching: _switching,
      starting: _starting,
      retrying: _retrying,
      noMoreStreams: _noMoreStreams,
      switches: _switches,
    )) {
      case FailureStep.note:
        _failedWhileSwitching = true;
      case FailureStep.ignore:
        break;
      case FailureStep.show:
        _showFailure();
      case FailureStep.trySwitch:
        // Offline, no stream would do better, and trying them would use them up.
        networkOnline().then((online) {
          if (!mounted) return;
          _online = online;
          if (!online) {
            _showFailure();
          } else if (!_switching && !_retrying) {
            _switchStream(failed: true);
          }
        });
    }
  }

  /// Silent Retries a title gets before its first frame, before the viewer is asked.
  int _silentRetries = 0;
  Timer? _silentRetry;

  void _showFailure() {
    // One attempt can report its failure twice (a failed open, then mpv idle).
    if (_silentRetry?.isActive == true) return;
    if (mounted &&
        !widget.live &&
        !_started &&
        _silentRetries < silentStartRetries) {
      final attempt = ++_silentRetries;
      // Backs off 2, 4, 6 s.
      _silentRetry = Timer(Duration(seconds: 2 * attempt), () {
        if (mounted && !_started && !_retrying && _error == null) _retry();
      });
      return;
    }
    if (mounted) {
      if (widget.resumingExact && _player.state.playing) {
        unawaited(
          _player.pause().catchError((Object e) => debugPrint('pause: $e')),
        );
      }
      setState(() {
        _error = 'playback';
        _panel = false;
      });
      _lock.unlock();
      _syncSkip();
      _endEpisode();
      if (_portraitLive && _video.currentState?.isFullscreen() == true) {
        _video.currentState?.exitFullscreen();
      }
    }
  }

  /// Starts a buffering episode: Starting when [opening], else a stall.
  void _beginEpisode({required bool opening}) {
    _endTimers();
    if (opening) _settle.cancel();
    _opening = opening;
    _since = DateTime.now();
    _liveStall = Duration.zero;
    _stallContext = opening
        ? ''
        : ' at ${_player.state.position.inSeconds} s'
              ' ${WidgetsBinding.instance.lifecycleState?.name ?? 'unknown'}'
              '${_pip.active ? ' pip' : ''}'
              '${_pauseWait.seeking ? ' seek' : ''}'
              '${_stuck.stuck ? ' frozen' : ''}';
    _lastProgress = null;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    // A stall's panel appears at 600 ms, not at the next tick.
    if (!opening) {
      _reveal = Timer(const Duration(milliseconds: 600), () {
        if (mounted) _bufferTick.value++;
      });
    }
    _poll();
  }

  /// What the player was doing when the stall began, for flick.log: on Windows `inactive` means another window had focus.
  String _stallContext = '';

  void _endEpisode() {
    final since = _since;
    if (since != null) {
      // Device measurement (adb logcat -s flutter): time to first frame, stall length.
      final kind = _error != null ? 'failed' : (_opening ? 'start' : 'stall');
      final ms = DateTime.now().difference(since).inMilliseconds;
      debugPrint('flick-metric $kind $ms ms$_stallContext');
    }
    _endTimers();
    _opening = false;
    _since = null;
    if (mounted) setState(() {});
  }

  void _endTimers() {
    // A new stall gets its own full wait.
    _liveRetry?.cancel();
    _ticker?.cancel();
    _reveal?.cancel();
  }

  /// Advances the episode's wait and refreshes the torrent status and network state.
  void _poll() {
    if (!mounted || _since == null) return;
    // Only the buffering panel shows any of this: rebuilding the page each second costs frames a stalled player needs.
    _bufferTick.value++;
    networkOnline().then((on) {
      if (!mounted || _online == on) return;
      _online = on;
      _bufferTick.value++;
    });
    if (widget.live) {
      _pollLive();
      return;
    }
    _sampleRate();
    _considerSwitch();
    final since = _since;
    if (widget.starter != null &&
        stallGaveUp(
          online: _online,
          busy: _starting || _switching || _retrying || _error != null,
          paused: _openedPaused || (_started && !_player.state.playing),
          exhausted:
              _noMoreStreams || _noSlowerStream || _switches >= maxSwitches,
          waited: since == null ? null : DateTime.now().difference(since),
        )) {
      if (!_noMoreStreams && _switches < maxSwitches) {
        // Nothing slower was found, but this stream is dead: a higher quality beats nothing.
        _switchStream(failed: true);
      } else {
        // Stop it first: a stream recovering behind the failure screen would play unseen.
        _player.pause().catchError((Object e) => debugPrint('pause: $e'));
        _showFailure();
      }
    }
  }

  void _pollLive() {
    if (!_online || _livePaused) {
      // Back online or unpaused, the stream gets its full time to recover by itself.
      _liveStall = Duration.zero;
      return;
    }
    if (_retrying || _error != null) return;
    _liveStall += const Duration(seconds: 1);
    if (_liveDropped || liveStalled(opening: _opening, waited: _liveStall)) {
      _recoverLive();
    }
  }

  void _watchStuck() {
    if (!_started || _opening || _completed || _since != null) {
      if (_since == null) _stuck.reset();
      return;
    }
    if (_stuck.tick(
      _player.state.position,
      playing: _player.state.playing,
      now: DateTime.now(),
    )) {
      _beginEpisode(opening: false);
    }
  }

  void _sampleRate() {
    final t = _torrent;
    t?.engine.status(t.id).then((s) {
      if (s != null && s.rate > _peakRate) _peakRate = s.rate;
    }, onError: (Object e) => debugPrint('torrent status: $e'));
  }

  void _considerSwitch() {
    final since = _since;
    if (widget.starter != null &&
        switchDue(
          online: _online,
          busy:
              _starting ||
              _switching ||
              _retrying ||
              _committed ||
              _error != null,
          paused: _openedPaused || (_started && !_player.state.playing),
          switches: _noMoreStreams || _noSlowerStream ? maxSwitches : _switches,
          repeatedStalls: _pauseWait.stallsEscalated,
          opening: _opening,
          seeking:
              _pauseWait.seeking ||
              (_seekedAt != null &&
                  DateTime.now().difference(_seekedAt!) < seekLimit),
          waited: since == null ? null : DateTime.now().difference(since),
        )) {
      _switchStream();
    }
  }

  /// Moves playback to [next], keeping the position; language preferences reapply to its tracks.
  Future<void> _adopt(StartedStream next) async {
    _captionRestore = null;
    _source = (url: next.url, headers: next.headers);
    _torrent = next.torrent;
    _filename = next.filename;
    _hash = next.hash;
    _size = next.size;
    _streamSubtitles = next.subtitles;
    _quality = next.quality;
    _bitrateSent = false;
    await _player
        .setProperty('network-timeout', next.torrent != null ? '120' : '30')
        .catchError((Object e) => debugPrint('network-timeout: $e'));
    if (_downloadPriority) {
      _downloadManager
          .beginPlayback(_downloadOwner, torrentId: next.torrent?.id)
          .catchError((Object e) => debugPrint('playback priority: $e'));
    }
    if (widget.playback != null) _fetchSubtitles(force: true);
  }

  /// [quality] is the viewer's choice from Player tools: it goes past an exact
  /// resume and the automatic switch budget, and the current video plays on
  /// until the new one is ready.
  Future<void> _switchStream({bool failed = false, String? quality}) async {
    final starter = widget.starter;
    if (starter == null || _switching || !mounted) return;
    final chosen = quality != null;
    if (widget.resumingExact && !chosen) {
      unawaited(
        _player.pause().catchError((Object e) => debugPrint('pause: $e')),
      );
      _showFailure();
      return;
    }
    _switching = true;
    if (!chosen) _switches++;
    _failedWhileSwitching = failed;
    final from = _quality;
    final repeated = _pauseWait.stallsEscalated;
    var tryAnyQuality = false;
    try {
      final next = await starter.start(
        duration: _duration,
        maxQuality: failed || chosen ? null : qualityRank(from),
        quality: quality,
      );
      if (!mounted) return;
      if (next == null) {
        if (chosen) {
          if (!_failedWhileSwitching) {
            _showToast('No $quality stream is working right now');
          } else if (_switches < maxSwitches) {
            tryAnyQuality = true;
          } else {
            _showFailure();
          }
        } else if (failed) {
          _noMoreStreams = true;
        } else {
          _noSlowerStream = true;
        }
        if (_failedWhileSwitching) {
          // It died while only slower streams were being tried: the others are still there.
          if (failed || _switches >= maxSwitches) {
            _showFailure();
          } else {
            tryAnyQuality = true;
          }
        }
        return;
      }
      if (_committed && !_failedWhileSwitching) {
        await starter.keepPrevious();
        return;
      }
      if (!_failedWhileSwitching && !chosen) {
        // The race can take a minute: is the switch still wanted?
        final online = await networkOnline();
        if (!mounted) return;
        _online = online;
        if (!online || (!repeated && _since == null)) {
          await starter.keepPrevious();
          return;
        }
      }
      final resume =
          !_openedPaused &&
          (_failedWhileSwitching || !_started || _player.state.playing);
      await _adopt(next);
      if (!mounted) return;
      _qualityChosen = chosen;
      // Drift belongs to a release. Not in _adopt: Retry goes through there too.
      unawaited(_audioSync.newVideo());
      _added.clear();
      _lastPlaybackError = null;
      setState(() {
        _error = null;
        _selected = null;
      });
      // Device measurement (adb logcat -s flutter).
      debugPrint(
        'flick-metric switch $from to ${next.quality} '
        '(${failed
            ? 'failed'
            : chosen
            ? 'chosen'
            : 'slow'})',
      );
      // Set first: the first frame can arrive before open() returns.
      _toastOnStart = next.quality == 'Unknown' || next.quality == from
          ? 'Switched to another stream'
          : 'Switched to ${next.quality}';
      _failedWhileSwitching = false;
      await _open(_pos, play: resume);
      unawaited(starter.retirePrevious());
    } catch (e) {
      debugPrint('stream switch: $e');
      if (_failedWhileSwitching) _showFailure();
    } finally {
      _switching = false;
      if (mounted && tryAnyQuality) {
        _switchStream(failed: true);
      } else if (mounted && _failedWhileSwitching && _error == null) {
        // A failure that came in while the new file was opening: look again now.
        _checkStopped();
      }
    }
  }

  void _loadSegments() {
    final p = widget.playback;
    if (widget.live || p == null || !settings.skipSegments) return;
    final video = p.meta?.videos.where((v) => v.id == p.videoId).firstOrNull;
    final ref = imdbRef(p.type, p.videoId, video?.imdb);
    if (ref == null) return;
    skipClient.segments(ref).then((segments) {
      if (!mounted || segments == null) return;
      _lookup = segments;
      _applySegments();
    });
  }

  void _checkSkip(Duration p) {
    final skips = _skips;
    if (skips == null || _opening || !mounted) return;
    final kind = skips.position(p);
    if (kind == null) return;
    final duration = _player.state.duration;
    if (duration > Duration.zero && skips.end(kind) >= duration) return;
    _skip(kind);
  }

  /// The only way to leave a segment: the button, the remote's Up and auto-skip.
  /// Nothing announces it: the viewer pressed the button or chose auto-skip, and
  /// seeking back offers the button again.
  void _skip(SkipKind kind) {
    // A double-tap burst still waiting would seek back over this.
    _cancelSeek();
    final skips = _skips!;
    final end = skips.end(kind);
    skips
      ..moved(end)
      ..leaving(kind);
    _seekTo(end);
    _syncSkip();
  }

  void _skipOffered() {
    final kind = _skipOffer.value;
    if (kind != null) _skip(kind);
  }

  /// Off a notifier, because the button also lives in media_kit's fullscreen
  /// route and must not rebuild the player on each position report.
  void _syncSkip() {
    final skips = _skips;
    _skipOffer.value =
        skips == null || _opening || _settle.holding || !_videoClear
        ? null
        : skips.offer(_player.state.position, _player.state.duration);
  }

  Widget _skipLayer() => ValueListenableBuilder(
    valueListenable: _skipOffer,
    builder: (_, kind, _) => SafeArea(
      child: Padding(
        // Just above the bar's 48 dp buttons, centred in its 64 dp, whether it
        // shows or not: media_kit keeps the controls' visibility private.
        padding: const EdgeInsets.only(
          right: FlickTokens.railGap,
          bottom: _barHeight - FlickTokens.grid * 2,
        ),
        child: Align(
          alignment: Alignment.bottomRight,
          child: SkipButton(kind: kind, onPressed: _skipOffered),
        ),
      ),
    ),
  );

  void _showToast(String message) {
    _toastTimer?.cancel();
    _toast.value = message;
    _toastTimer = Timer(const Duration(seconds: 5), () => _toast.value = null);
  }

  /// Nothing over the video, so the Skip button can show and the remote's Up
  /// can take it.
  bool get _videoClear {
    final next = _next;
    return tvSkipOpen(
      panel: _panel,
      modal: _queueShowing || _sheetShowing || _controlNotice.value != null,
      upNext: next != null && _upNextView(next, _player.state.position).visible,
      failed: _error != null,
    );
  }

  Widget _toastLayer() => ValueListenableBuilder(
    valueListenable: _toast,
    builder: (_, message, _) => PlayerToastLayer(message: message),
  );

  BufferView get _bufferView {
    final since = _since;
    final now = DateTime.now();
    final settling = _settle.holding && _error == null && !_completed;
    final BufferView view = since == null && !settling
        ? (phase: BufferPhase.hidden, progress: null)
        : bufferView(
            started: !_opening,
            settling: settling,
            buffering:
                _player.state.buffering || _stuck.stuck || _liveDropped,
            waited: since == null ? Duration.zero : now.difference(since),
            percent: _player.state.bufferingPercentage,
            lastProgress: _lastProgress,
            online: _online,
          );
    _lastProgress = view.progress;
    return view;
  }

  /// media_kit runs mpv with keep-open, so a stream that ends early pauses at eof-reached and never goes idle. A failed
  /// load goes idle. A transient end of file during a seek has cleared by the time this is asked.
  Future<bool> _mpvStopped() async {
    final mpv = _player;
    return await mpv.getProperty('idle-active') == 'yes' ||
        await mpv.getProperty('eof-reached') == 'yes';
  }

  Future<void> _checkStopped() async {
    try {
      if (await _mpvStopped() && mounted && _stoppedEarly) _fatalError();
    } catch (e) {
      debugPrint('player stop check: $e');
    }
  }

  void _showError(Object e) {
    debugPrint(widget.live ? 'live playback error' : 'player: $e');
    final message = '$e'.toLowerCase();
    if (message.contains('subtitle') || message.contains('sub-add')) {
      // _choose reports a file that failed to load; these never end playback.
      if (_pending != null) _applicationError = '$e';
      return;
    }
    _lastPlaybackError = '$e';
    if (widget.resumingExact && (!_started || _retrying)) {
      _showFailure();
      return;
    }
    // Before the first frame too, only a stopped player is a failure.
    _checkStopped();
    // mpv logs the error before it goes idle and media_kit reports no
    // stop after a failed load, so look again shortly.
    if (!_started) {
      for (final s in [1, 3]) {
        Timer(Duration(seconds: s), () {
          if (mounted && !_started && _lastPlaybackError != null) {
            _checkStopped();
          }
        });
      }
    }
  }

  /// Only a downloaded file or the torrent engine's own stream is hashed, never a remote server.
  bool get _hashable =>
      _torrent != null ||
      widget.downloadId != null && !_source.url.startsWith('http');

  String? get _localName => _torrent == null && _hashable
      ? _source.url.split(RegExp(r'[\\/]')).last
      : null;

  // The last successful hash, so Retry and "find online" don't read the file again.
  ({String url, FileHash file})? _hashed;

  /// Null when an addon already gave a hash, for any other source, or when hashing fails or takes over 15 s.
  Future<FileHash?> _fileHash() async {
    final url = _source.url;
    if (_hash != null || url.isEmpty || !_hashable) return null;
    final known = _hashed;
    if (known != null && known.url == url) return known.file;
    final file = _torrent != null
        ? await hashUrl(Uri.parse(url), size: _size)
        : await hashFile(url);
    if (file != null) _hashed = (url: url, file: file);
    return file;
  }

  Future<void> _fetchSubtitles({bool force = false}) async {
    if (widget.live) return;
    if (_offlineSubtitle != null && !force) return;
    if (_loading || _fetched && !force) return;
    final p = widget.playback;
    if (p == null) return;
    setState(() {
      _loading = true;
      _catalogueError = null;
    });
    try {
      final file = await _fileHash();
      final entries = await addons.subtitles(
        p.type,
        p.videoId,
        hash: _hash ?? file?.hash,
        size: _size ?? file?.size,
        filename: _filename ?? _localName,
      );
      if (!mounted) return;
      setState(() {
        _catalogue = entries;
        _fetched = true;
      });
    } catch (e) {
      if (mounted) setState(() => _catalogueError = friendlyError(e));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        _autoPick();
      }
    }
  }

  List<Caption> get _captions {
    final result = <Caption>[];
    for (final t in embeddedSubtitles(
      _player.state.tracks.subtitle,
      _added.values,
    )) {
      result.add((
        track: t,
        url: null,
        lang: subtitleLanguage(t.language ?? 'und'),
        label:
            t.title ??
            '${subtitleLanguageName(t.language ?? 'und')} · Embedded',
        detail: 'Embedded',
      ));
    }
    final seen = <String>{};
    for (final s in [
      ?_offlineSubtitle?.subtitle,
      ..._streamSubtitles,
      ..._catalogue,
    ]) {
      if (!seen.add(s.url)) continue;
      final lang = subtitleLanguage(s.lang);
      // Subtitle records carry no release metadata; only show a supplied URL filename.
      final uri = Uri.tryParse(s.url);
      final name = uri != null && uri.pathSegments.isNotEmpty
          ? uri.pathSegments.last
          : '';
      final filename = RegExp(
        r'\.(srt|ass|ssa|vtt|sub)$',
        caseSensitive: false,
      ).hasMatch(name);
      result.add((
        // Until _choose loads the file, the URL stands in for its track id.
        track: SubtitleTrack(_added[s.url] ?? s.url, s.id, s.lang),
        url: s.url,
        lang: lang,
        label: s.url == _offlineSubtitle?.subtitle.url
            ? 'Saved offline · ${_offlineSubtitle!.label}'
            : filename
            ? name
            : '${subtitleLanguageName(lang)} · File ${result.where((c) => c.lang == lang).length + 1}',
        detail: s.url == _offlineSubtitle?.subtitle.url
            ? 'Available offline'
            : filename
            ? subtitleLanguageName(lang)
            : '',
      ));
    }
    return result;
  }

  Future<void> _chooseAudio(AudioTrack track, {bool automatic = false}) async {
    if (_audioPending) return;
    final generation = _trackGeneration;
    setState(() {
      _audioPending = true;
      _audioFailure = null;
      _audioPicked = true;
    });
    try {
      await _player.setAudioTrack(track);
      if (!mounted || generation != _trackGeneration) return;
      _failedAudio = null;
      if (!automatic) {
        _audioChoice = track;
        await _rememberLanguage(track.language, audio: true);
      }
    } catch (e) {
      if (mounted && generation == _trackGeneration) {
        setState(() {
          _audioFailure = friendlyError(e);
          _failedAudio = track;
        });
      }
    } finally {
      if (mounted && generation == _trackGeneration) {
        setState(() => _audioPending = false);
      }
    }
  }

  Future<void> _rememberLanguage(
    String? language, {
    bool audio = false,
    bool off = false,
  }) async {
    final normalized = subtitleLanguage(language ?? 'und');
    if (!off && (normalized.isEmpty || normalized == 'und')) {
      if (mounted) {
        setState(
          () => _notice =
              'Unknown language: this choice applies only to this video.',
        );
      }
      return;
    }
    try {
      if (audio) {
        await settings.saveAudioLanguage(normalized);
      } else {
        await settings.saveSubtitleLanguage(off ? 'off' : normalized);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _notice =
              'Could not save this preference. Select the track again to retry.',
        );
      }
    }
  }

  Future<void> _autoPick() async {
    if (!mounted ||
        (!_started && !_openedPaused) ||
        _retrying ||
        _autoPicking) {
      return;
    }
    final generation = _trackGeneration;
    _autoPicking = true;
    try {
      if (!_audioPicked && !_audioPending) {
        final selected = preferredAudioTrack(
          _player.state.tracks.audio,
          settings.audioLanguage,
          choice: _audioChoice,
        );
        if (selected != null) await _chooseAudio(selected, automatic: true);
      }
      if (!mounted || generation != _trackGeneration) return;
      // An unreadable track list means no forced tracks, not no automatic pick.
      _forcedIds = await _player
          .getProperty('track-list')
          .then(forcedSubtitleIds, onError: (Object _) => const <String>{});
      if (!mounted || generation != _trackGeneration) return;
      _autoPickSubtitle();
    } catch (e) {
      // A missing/broken preferred track must never prevent video playback.
      debugPrint('track preference: $e');
    } finally {
      _autoPicking = false;
    }
  }

  /// Subtitle tracks the file flags forced, read with each automatic pick.
  Set<String> _forcedIds = const {};

  void _autoPickSubtitle() {
    if (!mounted ||
        (!_started && !_openedPaused) ||
        _manual ||
        _autoPicked ||
        _pending != null) {
      return;
    }
    final preference = settings.subtitleLanguage;
    final choice = _captionChoice;
    const locale = defaultLanguage;
    final caption = preferredCaption(
      _captions,
      preference: preference,
      choice: choice,
      deviceLanguage: locale,
      audioLanguage: _player.state.track.audio.language,
      selectedId: _player.state.track.subtitle.id,
      streamUrls: _streamSubtitles.map((s) => s.url).toSet(),
      savedUrl: _offlineSubtitle?.subtitle.url,
      foreignOnly: settings.subtitlesForeignOnly,
      forced: settings.forcedSubtitles,
      forcedIds: _forcedIds,
    );
    if (caption != null) {
      _autoPicked = true;
      _choose(caption, automatic: true);
    } else if (_fetched || widget.playback == null) {
      _autoPicked = true;
      final language = subtitleLanguage(choice?.lang ?? preference ?? locale);
      // Foreign-only left them off on purpose, so missing ones aren't news.
      final unwanted =
          settings.subtitlesForeignOnly &&
          subtitleLanguage(_player.state.track.audio.language ?? '') ==
              language;
      if (!unwanted && !_captions.any((c) => c.lang == language)) {
        setState(
          () =>
              _notice = 'No ${subtitleLanguageName(language)} subtitles found',
        );
      }
    }
  }

  Future<void> _toggleCaptions() async {
    if (_pending != null) return;
    final active = _selected ?? _player.state.track.subtitle;
    if (active.id != 'no' && active.id != 'auto') {
      _captionRestore =
          _captions.where((c) => c.track.id == active.id).firstOrNull ??
          _captionRestore;
      await _choose((
        track: SubtitleTrack.no(),
        url: null,
        lang: _language ?? 'und',
        label: 'Off',
        detail: '',
      ));
    } else {
      final restore = _captionRestore;
      if (restore != null &&
          _captions.any(
            (c) => restore.url != null
                ? c.url == restore.url
                : c.track.id == restore.track.id,
          )) {
        await _choose(restore);
      } else {
        _togglePanel(true);
      }
    }
  }

  Future<void> _choose(Caption caption, {bool automatic = false}) async {
    if (!automatic) _manual = true;
    if (_pending != null) return;
    final generation = _trackGeneration;
    final previous = _selected ?? _player.state.track.subtitle;
    final previousTiming = _timing.key;
    _applicationError = null;
    setState(() {
      _selected = previous;
      _pending = caption.url ?? caption.track.id;
      _subtitleError = null;
      _notice = null;
    });
    try {
      var track = caption.track;
      final url = caption.url;
      if (url != null && !_added.containsKey(url)) {
        final text = await _subtitleText(url);
        if (!mounted || generation != _trackGeneration) return;
        await _player.setSubtitleTrack(
          SubtitleTrack.data(
            text,
            title: track.title,
            language: track.language,
          ),
        );
        final mpv = _player;
        final sid = addedSubtitle(
          await mpv.getProperty('track-list'),
          await mpv.getProperty('sid'),
          _added.values,
        );
        if (!mounted || generation != _trackGeneration) return;
        if (sid == null) throw StateError('Subtitle did not load');
        _added[url] = sid;
        track = SubtitleTrack(sid, track.title, track.language);
      } else {
        await _player.setSubtitleTrack(track);
      }
      if (!mounted || generation != _trackGeneration) return;
      if (_applicationError != null) throw StateError(_applicationError!);
      if (automatic && _manual) {
        await _player.setSubtitleTrack(previous);
        return;
      }
      if (!mounted) return;
      await _timing.select(
        track.id == 'no' || track.id == 'auto'
            ? null
            : caption.url == null
            ? 'track:${track.id}'
            : 'file:${caption.url}',
      );
      if (!mounted || generation != _trackGeneration) return;
      setState(() {
        _selected = track;
        if (track.id != 'no' && track.id != 'auto') _captionRestore = caption;
        _failed = null;
        _language = caption.lang;
      });
      if (!automatic) {
        _captionChoice = caption;
        HapticFeedback.selectionClick();
        await _rememberLanguage(caption.lang, off: track.id == 'no');
      }
    } catch (e) {
      if (!mounted || generation != _trackGeneration) return;
      debugPrint('subtitle: $e');
      try {
        await _player.setSubtitleTrack(previous);
        if (!mounted || generation != _trackGeneration) return;
        await _timing.select(previousTiming);
      } catch (e) {
        debugPrint('subtitle restore: $e');
      }
      if (mounted && generation == _trackGeneration) {
        setState(() {
          _selected = previous;
          _failed = caption;
          _subtitleError = 'Couldn’t load this subtitle file';
        });
      }
    } finally {
      if (mounted && generation == _trackGeneration) {
        setState(() => _pending = null);
      }
    }
  }

  String? get _timingKey {
    final track = _selected ?? _player.state.track.subtitle;
    if (track.id == 'no' || track.id == 'auto') return null;
    final url = _added.entries
        .where((entry) => entry.value == track.id)
        .firstOrNull
        ?.key;
    return url == null ? 'track:${track.id}' : 'file:$url';
  }

  void _syncTiming() {
    if (!mounted ||
        !_started ||
        _pending != null ||
        _timing.key == _timingKey) {
      return;
    }
    _timing
        .select(_timingKey)
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((Object _) {
          if (mounted) {
            setState(
              () => _subtitleError =
                  'Could not restore subtitle timing. Select the subtitle again to retry.',
            );
          }
        });
  }

  Future<void> _setSubtitleDelay(int value) async {
    await _timing.set(value);
    if (mounted) {
      setState(() {});
      _tvRefresh.value++;
    }
  }

  Future<void> _setSubtitleAppearance(SubtitleAppearance value) async {
    if (!mounted) return;
    setState(() => _appearance = value);
    _video.currentState?.update(subtitleViewConfiguration: _subtitleView());
    _tvRefresh.value++;
    await settings.saveSubtitleAppearance(value);
  }

  Widget _subtitleAdjustments({bool expanded = false}) => SubtitleAdjustments(
    initiallyExpanded: expanded,
    key: ValueKey(_timing.key),
    appearance: _appearance,
    delay: _timing.milliseconds,
    timingEnabled: _started && _pending == null && _timing.key != null,
    onDelay: _setSubtitleDelay,
    onAppearance: _setSubtitleAppearance,
  );

  Widget _offlineSubtitleControls() {
    final active = (_selected ?? _player.state.track.subtitle).id;
    final external = _captions
        .where(
          (c) =>
              c.url != null &&
              c.url != _offlineSubtitle?.subtitle.url &&
              _added[c.url] == active,
        )
        .firstOrNull;
    return OfflineSubtitleControls(
      key: ValueKey(external?.url),
      saved: _offlineSubtitle != null,
      save: external == null || _pending != null
          ? null
          : () async {
              final text = await _subtitleText(external.url!);
              final saved = await downloads.saveSubtitle(
                widget.downloadId!,
                text: text,
                label: external.label,
                lang: external.lang,
              );
              if (mounted) setState(() => _offlineSubtitle = saved);
            },
      remove: () async {
        await downloads.removeSubtitle(widget.downloadId!);
        if (mounted) setState(() => _offlineSubtitle = null);
      },
      findOnline: () => _fetchSubtitles(force: true),
    );
  }

  Future<void> _openTracks() async {
    // The track panel belongs to this route, below media_kit's separate fullscreen route.
    if (_video.currentState?.isFullscreen() == true) {
      await _video.currentState?.exitFullscreen();
    }
    if (mounted) _togglePanel();
  }

  /// Fetched here rather than by mpv, which would send the stream's request
  /// headers (e.g. a debrid token) to the third-party subtitle host.
  Future<String> _subtitleText(String url) async {
    if (_subtitleFiles[url] case final text?) return text;
    return _subtitleFiles[url] = url == _offlineSubtitle?.subtitle.url
        ? await _offlineSubtitle!.read()
        : await readExternalSubtitle(url);
  }

  void _togglePanel([bool? open]) {
    _languageSearch.clear();
    setState(() {
      _panel = open ?? !_panel;
      if (_panel) _trackView = _TracksView.subtitles;
      _languages = false;
      _search = '';
    });
    _tvRefresh.value++;
    if (_panel) _fetchSubtitles();
    // Closing the panel releases a held countdown or a completion waiting on it.
    _upNext();
    _resumeMovieQueue();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !device.tv && !_queueShowing) {
        (_panel ? _headingFocus : _entryFocus).requestFocus();
      }
    });
  }

  bool get _canRefresh =>
      !_loadingFile &&
      (_started || _openedPaused || _error != null) &&
      !_starting &&
      !_switching &&
      !_retrying &&
      !_committed &&
      !_movieAdvancing &&
      !_sheetShowing &&
      !_queueShowing &&
      !_panel &&
      !_episodesShowing &&
      !_audioPending &&
      _pending == null &&
      _controlNotice.value == null;

  Future<void> _refresh() async {
    if (!mounted || !_canRefresh || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final position = _pos;
    final playing = _player.state.playing;
    final rate = _player.state.rate, volume = _player.state.volume;
    final audio = _player.state.track.audio;
    final subtitle = _selected ?? _player.state.track.subtitle;
    if (audio.id != 'auto') _audioChoice = audio;
    _captionChoice = subtitle.id == 'no'
        ? (
            track: SubtitleTrack.no(),
            url: null,
            lang: 'und',
            label: 'Off',
            detail: '',
          )
        : _captions.where((c) => c.track.id == subtitle.id).firstOrNull ??
              _captionChoice;
    _saveProgress();
    _countdown?.cancel();
    _countdown = null;
    setState(() {
      _retrying = true;
      _error = null;
      _selected = null;
    });
    _tvRefresh.value++;
    _added.clear();
    _lastPlaybackError = null;
    try {
      await _open(position, play: playing);
      if (!mounted) return;
      await _player.setRate(rate);
      if (!mounted) return;
      await _player.setVolume(volume);
    } catch (e) {
      if (mounted) _showFailure();
      debugPrint('player refresh: $e');
    } finally {
      if (mounted) {
        setState(() => _retrying = false);
        _tvRefresh.value++;
        _autoPick();
        _upNext();
      }
    }
  }

  /// [auto] is Live recovering by itself; anything else is the viewer asking, which starts the attempts afresh.
  Future<void> _retry({bool auto = false}) async {
    if (_retrying) return;
    if (!auto) _resetLive();
    if (auto) await _lowerHls();
    if (!mounted || _retrying) return;
    final retryPosition = _pos;
    _toastOnStart = null;
    _earlyEnd.cancel();
    _cancelSeek();
    setState(() => _retrying = true);
    try {
      if (widget.resolveLive != null || widget.liveClient != null) {
        final source = widget.liveClient != null && _currentChannel != null
            ? await widget.liveClient!.resolve(_currentChannel!)
            : await widget.resolveLive!();
        if (!mounted) return;
        if (auto && _livePaused) {
          // Paused or left while the channel was looked up. _poll picks it up again when playback is wanted.
          _liveAttempts--;
          return;
        }
        _source = source;
      }
      if (widget.starter case final starter?) {
        starter.reset();
        _switches = 0;
        _noMoreStreams = _noSlowerStream = false;
        final next = await starter.start(duration: _duration);
        if (!mounted) return;
        if (next == null) {
          if (starter.declined) {
            Navigator.pop(context);
          } else {
            _showFailure();
          }
          return;
        }
        await _adopt(next);
        if (!mounted) return;
      }
      setState(() {
        _error = null;
        // Reloading the file drops the subtitle files added to it.
        _selected = null;
      });
      _added.clear();
      _lastPlaybackError = null;
      await _open(widget.live ? Duration.zero : retryPosition);
      unawaited(widget.starter?.retirePrevious());
    } catch (e) {
      if (widget.live &&
          _error == null &&
          _since == null &&
          _player.state.playing) {
        // The stream on screen is fine; only the lookup failed.
        if (!auto) _showToast("Couldn't reopen the live stream. Try again.");
      } else if (widget.live) {
        _fatalError();
      } else {
        _showError(e);
      }
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _init() async {
    final uri = Uri.tryParse(_source.url);
    if (widget.starter != null ||
        uri?.scheme == 'http' ||
        uri?.scheme == 'https') {
      _downloadPriority = true;
      try {
        await _downloadManager.beginPlayback(
          _downloadOwner,
          torrentId: _torrent?.id,
        );
      } catch (e) {
        debugPrint('playback priority: $e');
      }
    }
    if (!mounted) return;
    final mpv = _player;
    if (widget.live) {
      await mpv.observeProperty('demuxer-cache-state', (cache) async {
        if (!mounted) return;
        _liveRange.value = liveSeekRange(cache, _player.state.position);
        _tvTick();
      });
    } else {
      await _watchChapters();
    }
    // Buffer hard up front and after a stall instead of stuttering.
    for (final (k, v) in [
      ('demuxer-max-bytes', '${128 * 1024 * 1024}'),
      ('demuxer-max-back-bytes', '${16 * 1024 * 1024}'),
      ('cache-pause-initial', 'yes'),
      // Resumes sooner; _onBuffering raises it if stalls repeat.
      ('cache-pause-wait', '${_pauseWait.seconds}'),
      // The torrent server holds a request open until its piece downloads, so outwait
      // media_kit's 5 s network-timeout, and reconnect at the current offset if it drops an idle one.
      ('network-timeout', _torrent != null ? '120' : '30'),
      // A CDN that closes the connection after each segment turns ffmpeg's reuse of it into a reconnect wait per segment.
      // Phone, same source and Wi-Fi: 20-50 KB/s with audio errors and corrupted frames, 500-750 KB/s without reuse.
      ('demuxer-lavf-o', 'http_persistent=0'),
      ('audio-channels', settings.stereoAudio ? 'stereo' : 'auto-safe'),
      // Reaches sub-text, which media_kit draws, for files added by sub-add too.
      ('sub-filter-sdh', settings.cleanSubtitles ? 'yes' : 'no'),
      (
        'stream-lavf-o',
        'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=5',
      ),
    ]) {
      if (!mounted) return;
      await mpv.setProperty(k, v);
    }
    if (!mounted) return;
    if (settings.dialogueBoost) await _setDialogue(true);
    if (!mounted) return;
    if (widget.prepared && widget.starter?.current != null) {
      final source = widget.starter!.current!;
      await _adopt(source);
      if (!mounted) return;
      await _player.setProperty('demuxer-readahead-secs', '20');
      await _player.setProperty('cache-secs', '20');
      if (widget.initialRate != null) {
        await _player.setRate(widget.initialRate!);
      }
      if (widget.initialVolume != null) {
        await _player.setVolume(widget.initialVolume!);
      }
      if (!mounted) return;
      _duration = _player.state.duration;
      _beginEpisode(opening: true);
      _openedPaused = true;
      await _autoPick();
      // Android surface initialization can move a paused HLS clock before promotion.
      if (_player.state.position > Duration.zero) {
        await _player.seek(Duration.zero);
      }
      if (!_player.state.playing) await _player.playOrPause();
      return;
    }
    if (widget.starter case final starter?) {
      _starting = true;
      _beginEpisode(opening: true);
      final StartedStream? next;
      try {
        next = await starter.start();
      } finally {
        _starting = false;
      }
      if (!mounted) return;
      if (next == null) {
        if (starter.declined) {
          Navigator.pop(context);
        } else {
          _showFailure();
        }
        return;
      }
      await _adopt(next);
      if (!mounted) return;
    }
    if (_resumePosition == null) {
      _pos = startPastIntro(_segments, _pos, auto: settings.autoSkip);
    }
    if (widget.initialRate != null) await _player.setRate(widget.initialRate!);
    if (widget.initialVolume != null) {
      await _player.setVolume(widget.initialVolume!);
    }
    await _open(_pos);
  }

  Future<void> _open(Duration start, {bool play = true}) async {
    _skipOffer.value = null;
    _earlyEnd.cancel();
    _completed = _endedEarly = false;
    _pauseWait.reset();
    _stuck.reset();
    _syncPauseWait();
    _cancelSeek();
    _trackGeneration++;
    _started = false;
    _manual = false;
    _autoPicked = false;
    _audioPicked = false;
    _audioPending = false;
    _audioFailure = null;
    _failedAudio = null;
    _pending = null;
    _liveRange.value = null;
    _openedAt = start;
    _liveDropped = false;
    _beginEpisode(opening: true);
    try {
      await _timing.select(null);
    } catch (_) {
      _subtitleError =
          'Could not reset subtitle timing. Select the subtitle again to retry.';
    }
    if (!mounted) return;
    _openedPaused = !play;
    // First: the old file still reports positions while mpv takes the limit.
    _loadingFile = true;
    try {
      await _limitHls();
      if (!mounted) return;
      await _player.open(
        Media(
          _source.url,
          start: widget.live ? null : start,
          httpHeaders: _source.headers,
        ),
        play: play,
      );
    } finally {
      _loadingFile = false;
    }
  }

  /// mpv picks one variant of an HLS stream when it opens and never changes it: the highest, unless told otherwise.
  /// Bits per second; null leaves it at that.
  int? _hlsCeiling;

  /// A quality the viewer chose is not second-guessed.
  bool _qualityChosen = false;

  Future<void> _limitHls() async {
    try {
      final limit = _qualityChosen
          ? null
          : _hlsCeiling ?? hlsLimit(metered: await networkMetered());
      if (!mounted) return;
      await _player.setProperty('hls-bitrate', limit == null ? 'max' : '$limit');
    } catch (e) {
      debugPrint('hls-bitrate: $e');
    }
  }

  /// A Live stream that stalled comes back a step lower, when there is a lower one.
  Future<void> _lowerHls() async {
    try {
      final now = int.tryParse(
        await _player.getProperty('current-tracks/video/hls-bitrate'),
      );
      if (now != null && now > 0) _hlsCeiling = now * 3 ~/ 5;
    } catch (e) {
      debugPrint('hls-bitrate: $e');
    }
  }

  void _onBuffering(bool buffering) {
    final escalated = _pauseWait.buffering(buffering, DateTime.now());
    _syncPauseWait();
    if (_started && !_opening) {
      if (buffering && _since == null) _beginEpisode(opening: false);
      // mpv also stops buffering when the stream ends.
      if (!buffering && _since != null && !_liveDropped) _endEpisode();
    }
    if (escalated) _considerSwitch();
  }

  void _syncPauseWait() {
    final seconds = _pauseWait.seconds;
    if (_appliedPauseWait != seconds) {
      _appliedPauseWait = seconds;
      _player.setProperty('cache-pause-wait', '$seconds').catchError((
        Object e,
      ) {
        _appliedPauseWait = null;
        debugPrint('cache-pause-wait: $e');
      });
    }
  }

  @override
  void dispose() {
    companionPlayback.detach(this);
    mediaControls.detach(this);
    audioFocus.detach(this);
    _silentRetry?.cancel();
    _liveRetry?.cancel();
    _earlyEnd.cancel();
    if (_downloadPriority) {
      _downloadManager
          .endPlayback(_downloadOwner)
          .catchError((Object e) => debugPrint('playback priority: $e'));
    }
    _saveProgress();
    _saveSpeed();
    _checkpoint?.cancel();
    _toastTimer?.cancel();
    _toast.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _swipe.dispose();
    screenBrightness.close();
    _pip.removeListener(_pipChanged);
    _pip.dispose();
    _entryFocus.dispose();
    _speedEntryFocus.dispose();
    _speedOpen.dispose();
    _hush.dispose();
    _headingFocus.dispose();
    _tvLanguageFocus.dispose();
    _tvLanguageChoice.dispose();
    _trackCloseFocus.dispose();
    _languageSearch.dispose();
    for (final controller in _scrolls.values) {
      controller.dispose();
    }
    _endTimers();
    _dataHandoff.stop();
    _countdown?.cancel();
    _seekTimer?.cancel();
    _seek.dispose();
    _sleepTicker?.cancel();
    _liveRange.dispose();
    _token++;
    _nextBar.dispose();
    _tvRefresh.dispose();
    _bufferTick.dispose();
    _dialogueFailure.dispose();
    _dialogueTick.dispose();
    _skipOffer.dispose();
    _fit.dispose();
    _controlNotice.dispose();
    _audioSync.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    final teardown = widget.engine == null
        ? _player.dispose()
        : Future<void>.value();
    _retired?.complete(teardown);
    // Handing off to the next episode keeps the bars, rotation and window
    // fullscreen; play() restores them if no player follows after all.
    if (--_live == 0 && !PlayerScreen.handingOff) restorePlayerChrome();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _feedForeground = state == AppLifecycleState.resumed;
    if (state != AppLifecycleState.resumed) _saveProgress();
  }

  /// This session's best torrent rate teaches the picker what the connection can do.
  bool get _companionSupported =>
      !widget.live &&
      widget.downloadId == null &&
      widget.playback != null &&
      companionTitle({
        'type': widget.playback!.type,
        'videoId': widget.playback!.videoId,
        'position': 0,
      });

  Widget _companionButton() {
    final session = companionPlayback.session;
    return CompanionButton(
      playback: widget.playback,
      position: () => _pos,
      pause: () async {
        if (!mounted || companionPlayback.session != session) {
          throw const CompanionException(
            'Your phone changed video. It was left playing.',
          );
        }
        await _player.pause();
      },
    );
  }

  Map<String, dynamic> _companionState() {
    final p = widget.playback, state = _player.state;
    final captions = _captions;
    final selected = _selected ?? state.track.subtitle;
    return {
      'title': p?.title ?? 'Video on screen',
      if (p?.subtitle != null) 'subtitle': p!.subtitle,
      if (_companionSupported) ...{
        'type': p!.type,
        'videoId': p.videoId,
        if (p.poster != null && Uri.tryParse(p.poster!)?.userInfo == '')
          'poster': p.poster,
      },
      'startRequest': widget.companionRequest,
      'advancing':
          _companionAdvancing &&
          _started &&
          !_opening &&
          state.playing &&
          !state.buffering,
      'playing': state.playing,
      'buffering': _opening || state.buffering,
      'position': _pos.inMilliseconds.clamp(0, 604800000),
      'duration': state.duration.inMilliseconds.clamp(0, 604800000),
      'volume': (_sleepFade.base ?? state.volume).clamp(0, 100),
      'canControl': _companionSupported,
      'canSeek':
          _companionSupported &&
          _started &&
          !_opening &&
          state.duration > Duration.zero,
      'canNext':
          _companionSupported && _next != null && !_resolving && !_committed,
      if (_error != null)
        'error': 'This video could not start. Try again on the screen.',
      if (_companionSupported)
        'captions': [
          {'id': 'off', 'label': 'Off', 'selected': selected.id == 'no'},
          for (final (i, c) in captions.indexed)
            {
              'id': '$_trackGeneration:$i',
              'label': c.label,
              'selected':
                  selected.id == c.track.id ||
                  c.url != null && _added[c.url] == selected.id,
            },
        ],
      if (_companionSupported)
        'audio': [
          for (final (i, t) in _audioTracks.indexed)
            {
              'id': '$_trackGeneration:$i',
              'label': t.title ?? subtitleLanguageName(t.language ?? 'und'),
              'selected': t.id == state.track.audio.id,
            },
        ],
    };
  }

  List<AudioTrack> get _audioTracks => _player.state.tracks.audio
      .where((t) => t.id != 'no' && t.id != 'auto')
      .toList();

  Future<Map<String, dynamic>> _companionCommand(
    Map<String, dynamic> message,
  ) async {
    if (!mounted) {
      throw const CompanionException('Playback changed. Try again.');
    }
    final action = message['action'];
    final args = Map<String, dynamic>.from(message['args'] as Map);
    if (!_companionSupported && action != 'stop') {
      throw const CompanionException(
        'This player cannot be controlled from a phone yet.',
      );
    }
    switch (action) {
      case 'pause':
        await _player.pause();
      case 'resume':
        if (!_player.state.playing) await _player.playOrPause();
      case 'seek':
        if (_companionState()['canSeek'] != true || args['position'] is! int) {
          throw const CompanionException('Seeking is unavailable.');
        }
        await _seekTo(
          Duration(
            milliseconds: (args['position'] as int).clamp(
              0,
              _player.state.duration.inMilliseconds,
            ),
          ),
        );
      case 'nudge':
        if (_companionState()['canSeek'] != true ||
            !const [-10, 10].contains(args['seconds'])) {
          throw const CompanionException('Seeking is unavailable.');
        }
        _nudge(args['seconds'] as int);
      case 'volume':
        final volume = args['volume'];
        if (volume is! num || !volume.isFinite || volume < 0 || volume > 100) {
          throw const CompanionException('Invalid player volume.');
        }
        await _setVolume(volume.toDouble());
      case 'subtitle':
        if (_pending != null) {
          throw const CompanionException(
            'Wait for the current subtitle selection.',
          );
        }
        final id = args['id'];
        if (id == 'off') {
          await _choose((
            track: SubtitleTrack.no(),
            url: null,
            lang: 'und',
            label: 'Off',
            detail: '',
          ));
        } else {
          final captions = _captions;
          final index = captions.indexed
              .where((e) => '$_trackGeneration:${e.$1}' == id)
              .firstOrNull;
          if (index == null) {
            throw const CompanionException('Subtitles changed. Choose again.');
          }
          await _choose(index.$2);
        }
        if (_subtitleError != null || _applicationError != null) {
          throw const CompanionException(
            'The subtitle could not load. Try another.',
          );
        }
      case 'audio':
        if (_audioPending) {
          throw const CompanionException('Wait for the current audio change.');
        }
        final track = _audioTracks.indexed
            .where((e) => '$_trackGeneration:${e.$1}' == args['id'])
            .firstOrNull;
        if (track == null) {
          throw const CompanionException('Audio tracks changed. Choose again.');
        }
        await _chooseAudio(track.$2);
        if (_audioFailure != null) {
          throw const CompanionException(
            'That audio track could not load. Try another.',
          );
        }
      case 'next':
        if (_companionState()['canNext'] != true) {
          throw const CompanionException('Next episode is unavailable.');
        }
        await _commit(forced: true);
      case 'stop':
        await _player.pause();
        _saveProgress();
        if (_video.currentState?.isFullscreen() == true) {
          await _lock.leave(() => _video.currentState?.exitFullscreen());
        }
        if (!mounted) return {};
        final route = ModalRoute.of(context);
        final navigator = Navigator.of(context);
        navigator.popUntil((r) => r == route || r.isFirst);
        if (route?.isCurrent == true) navigator.pop();
        companionPlayback.detach(this);
      default:
        throw const CompanionException('That control is unavailable.');
    }
    companionPlayback.publish();
    return {};
  }

  void _saveSpeed() {
    final sample = _peakRate;
    if (sample <= 0) return;
    networkMetered()
        .then(
          (metered) => settings.saveSpeed(
            blendSpeed(settings.savedSpeed(metered: metered), sample),
            metered: metered,
          ),
        )
        .catchError((Object e) => debugPrint('playback speed: $e'));
  }

  void _saveProgress() {
    if (_restartSaving) return;
    final p = widget.playback;
    final source = widget.downloadId == null
        ? widget.starter?.checkpointSource ?? _lastSource
        : ResumeSource('download', widget.downloadId!);
    // The card or its countdown moved on, which the bar's Next button doesn't count as finishing.
    final handedOff = _committed && !_forced;
    // open() emits temporary zeroes; a failed open must leave the previous checkpoint intact.
    if (widget.live ||
        p == null ||
        !_started ||
        _opening ||
        _switching ||
        _retrying ||
        _savedPosition == _pos && _savedSource == source && !handedOff) {
      return;
    }
    _savedPosition = _pos;
    _savedSource = source;
    _lastSource = source;
    final progress = WatchProgress(
      type: p.type,
      videoId: p.videoId,
      scope: p.scope,
      title: p.title,
      subtitle: p.subtitle,
      poster: p.poster,
      source: source,
      artwork:
          p.meta?.videos
              .where((v) => v.id == p.videoId)
              .firstOrNull
              ?.thumbnail ??
          p.meta?.background,
      position: checkpointPosition(_pos, _duration, handedOff: handedOff),
      duration: _duration,
    );
    history
        .save(
          progress,
          next: progress.finished
              ? nextUpFor(
                  _knownMeta == null
                      ? p
                      : (
                          title: p.title,
                          subtitle: p.subtitle,
                          logo: p.logo,
                          poster: p.poster,
                          type: p.type,
                          videoId: p.videoId,
                          season: p.season,
                          episode: p.episode,
                          scope: p.scope,
                          meta: _knownMeta,
                        ),
                )
              : null,
          restartTitleId: _knownMeta?.id,
          restartScope: _knownMeta?.scope,
        )
        .catchError((Object e) {
          _savedPosition = null;
          debugPrint('viewing progress: $e');
        });
  }

  Future<void> _toggleMute() =>
      _setVolume(_player.state.volume > 0 ? 0 : _unmutedVolume);

  Future<void> _setVolume(double volume) async {
    if (volume == 0 && _player.state.volume > 0) {
      _unmutedVolume = _sleepFade.base ?? _player.state.volume;
    }
    try {
      await _player.setVolume(_sleepFade.adjust(volume, sleepTimer.level));
    } catch (e) {
      debugPrint('volume: $e');
    }
  }

  /// Wi-Fi dropped during playback. Spec: design/data-controls.md.
  late final _dataHandoff = DataHandoff(
    mode: () => settings.meteredPlayback,
    metered: networkMetered,
    onHandoff: _onDataHandoff,
  );

  Future<void> _onDataHandoff() async {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    await _player.pause();
    // Pausing mpv doesn't stop a torrent fetching the rest of the file.
    final torrent = widget.starter?.current?.torrent ?? widget.torrent;
    await torrent?.engine
        .holdStream(torrent.id, true)
        .catchError((Object _) {});
    void release() =>
        torrent?.engine.holdStream(torrent.id, false).catchError((Object _) {});
    // Stay paused still ends with the viewer pressing play.
    late final StreamSubscription<bool> played;
    played = _player.stream.playing.listen((playing) {
      if (!playing) return;
      release();
      played.cancel();
    });
    _subs.add(played);
    if (!mounted) return;
    final primary = await _sheet<bool>(
      context,
      (_) => NoticeSheet.of(handoffNotice, announce: true),
    );
    if (!mounted || !noticeGoes(handoffNotice, primary)) return;
    if (settings.meteredPlayback == MeteredPlayback.ask) {
      dataSession.answered = true;
    }
    if (!_player.state.playing) await _player.playOrPause();
  }

  /// Hold player controls while a bounded tool surface owns input.
  Future<T?> _sheet<T>(BuildContext context, WidgetBuilder builder) async {
    if (_sheetShowing || _queueShowing) return null;
    if (_panel) _togglePanel(false);
    _sheetShowing = true;
    _tvRefresh.value++;
    try {
      if (device.desktop ||
          device.tv ||
          MediaQuery.sizeOf(context).width >
              MediaQuery.sizeOf(context).height) {
        return await showFlickPopover<T>(context, builder);
      }
      return await showFlickSheet<T>(context, builder);
    } finally {
      _sheetShowing = false;
      if (mounted) {
        _tvRefresh.value++;
        if (widget.onFeedNext != null) _upNext();
      }
    }
  }

  Future<void> _showVolume(BuildContext context) async {
    await _sheet<void>(
      context,
      (_) => VolumePanel(
        stream: _player.stream.volume,
        readVolume: () => _player.state.volume,
        onChanged: _setVolume,
        onMute: _toggleMute,
      ),
    );
  }

  Future<void> _showSpeed(BuildContext context) async {
    if (_sheetShowing || _queueShowing) return;
    if (_panel) _togglePanel(false);
    _sheetShowing = true;
    _speedUsed = true;
    _speedOpen.value = true;
    _tvRefresh.value++;
    try {
      await showSpeedPopover(
        context,
        rate: _player.state.rate,
        onChanged: (rate) async {
          if (!mounted) return;
          await _player.setRate(rate);
        },
      );
    } finally {
      _sheetShowing = false;
      if (mounted) {
        _speedOpen.value = false;
        _tvRefresh.value++;
        if (!device.tv && !device.desktop) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _speedEntryFocus.requestFocus();
          });
        }
      }
    }
  }

  /// mpv's dynamic loudness normaliser. Nothing else in the app sets `af`, so off is an empty chain.
  static const _dialogueFilter = 'lavfi=[dynaudnorm=f=250:g=31:p=0.5:m=10]';

  /// Set when this mpv build refuses the filter: dialogue boost then reads Off for the rest of the session.
  bool _dialogueUnavailable = false;
  final _dialogueFailure = ValueNotifier<String?>(null);
  final _dialogueTick = ValueNotifier(0);

  Future<bool> _setDialogue(bool on) async {
    try {
      await _player.setProperty('af', on ? _dialogueFilter : '');
      return true;
    } catch (e) {
      debugPrint('dialogue boost: $e');
      if (on && mounted) {
        _dialogueUnavailable = true;
        _dialogueFailure.value =
            'Dialogue boost is not available on this device.';
        try {
          await _player.setProperty('af', '');
        } catch (_) {}
      }
      return false;
    }
  }

  Future<void> _toggleDialogue() async {
    final want = !(settings.dialogueBoost && !_dialogueUnavailable);
    _dialogueFailure.value = null;
    if (want) {
      _dialogueUnavailable = false;
      if (!await _setDialogue(true)) return;
    } else if (!await _setDialogue(false)) {
      return;
    }
    try {
      await settings.saveDialogueBoost(want);
      if (mounted) _dialogueTick.value++;
    } catch (_) {
      await settings.restoreSaved();
      await _setDialogue(settings.dialogueBoost && !_dialogueUnavailable);
      if (!mounted) return;
      _dialogueFailure.value =
          'Could not save Dialogue boost. Still ${settings.dialogueBoost ? 'On' : 'Off'}.';
      _dialogueTick.value++;
    }
  }

  Widget _dialogueRow() => ListenableBuilder(
    listenable: Listenable.merge([_dialogueFailure, _dialogueTick]),
    builder: (_, _) => ToolRow(
      icon: Icons.record_voice_over,
      label: 'Dialogue boost',
      value: settings.dialogueBoost && !_dialogueUnavailable ? 'On' : 'Off',
      failure: _dialogueFailure.value,
      onTap: _toggleDialogue,
    ),
  );

  Future<void> _showTools(BuildContext context) => _sheet<void>(
    context,
    (sheetContext) => PlayerToolsPanel(
      rows: [
        if (_dramaWave && !device.tv) ...[
          ToolRow(
            icon: Icons.speed,
            label: 'Playback speed',
            value: speedLabel(_player.state.rate),
            onTap: () {
              Navigator.pop(sheetContext);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _showSpeed(context);
              });
            },
          ),
          ToolRow(
            icon: Icons.volume_up,
            label: 'Volume',
            onTap: () {
              Navigator.pop(sheetContext);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _showVolume(context);
              });
            },
          ),
          if (_pip.supported)
            ToolRow(
              icon: Icons.picture_in_picture_alt,
              label: 'Picture-in-picture',
              onTap: () {
                Navigator.pop(sheetContext);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _enterPip();
                });
              },
            ),
        ],
        if (!widget.live)
          ToolRow(
            icon: Icons.tune,
            label: 'Playback options',
            child: PlaybackOptions(
              onChanged: () {
                if (!mounted) return;
                _counted = Duration.zero;
                _applySegments();
                if (settings.skipSegments && _lookup == null) _loadSegments();
                _upNext();
                _tvRefresh.value++;
              },
            ),
          ),
        _dialogueRow(),
        ?_qualityRow(),
        ?_fitRow(),
        ?_sleepRow(),
        ?_syncRow(),
        ?_chaptersRow(),
        ?_lockRow(),
      ],
    ),
  );

  // Looked up once: the starter keeps the ranked list, so reopening is instant.
  Future<List<String>>? _qualities;

  /// Switching resolution means another release at that quality, the best
  /// ranked for this connection (stream_pick.dart), loaded while this plays.
  Widget? _qualityRow() {
    final starter = widget.starter;
    if (widget.live || starter == null) return null;
    final busy = _switching || _starting || _retrying;
    final note = (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(
      color: FlickTokens.textSecondary,
    );
    return Builder(
      builder: (tools) => ToolRow(
        icon: Icons.high_quality,
        label: 'Quality',
        value: busy ? 'Switching…' : (_quality == 'Unknown' ? null : _quality),
        child: FutureBuilder<List<String>>(
          future: _qualities ??= starter.qualities(duration: _duration),
          builder: (_, found) {
            final qualities = found.data;
            if (qualities == null && !found.hasError) {
              return Text('Finding qualities…', style: note);
            }
            if (qualities == null ||
                qualities.isEmpty ||
                (qualities.length == 1 && qualities.single == _quality)) {
              return Text('No other quality found', style: note);
            }
            return ToolChoices<String>(
              label: 'Quality',
              options: [for (final q in qualities) (q, q)],
              value: _quality,
              onChanged: busy
                  ? null
                  : (q) {
                      Navigator.pop(tools);
                      _switchStream(quality: q);
                    },
            );
          },
        ),
      ),
    );
  }

  // One stub per item in morefeature.md: each branch replaces only its own.
  /// Held here, not read from settings on each build: Video re-applies a
  /// changed `fit`, so a failed save rolling the setting back would move the
  /// picture. The notifier is shared with media_kit's fullscreen route.
  late final ValueNotifier<BoxFit> _fit = ValueNotifier(
    _dramaWave ? BoxFit.contain : settings.videoFit,
  )..addListener(() => _video.currentState?.update(fit: _fit.value));

  Future<void> _chooseFit(BoxFit fit) async {
    if (await choosePictureFit(_fit, fit) || !mounted) return;
    // Under the open sheet the notice would go unheard, so it waits for the
    // close, which _sheet reports through _tvRefresh.
    void show() {
      if (_sheetShowing) return;
      _tvRefresh.removeListener(show);
      _controlNotice.value =
          'Could not save the picture choice. It applies to this video only.';
    }

    _tvRefresh.addListener(show);
    show();
  }

  Widget? _fitRow() => PictureFitRow(picture: _fit, onChanged: _chooseFit);

  Widget? _sleepRow() => SleepRow(
    timer: sleepTimer,
    live: widget.live,
    onChanged: (choice) {
      sleepTimer.choose(choice);
      _syncSleep();
      _upNext();
    },
  );

  static const _sleepToast = 'Paused by sleep timer';
  final _sleepFade = SleepFade();
  Timer? _sleepTicker;

  bool get _autoplay => sleepTimer.allowsAutoplay(settings.autoplayNext);

  void _openSleep() {
    sleepTimer.opened(live: widget.live);
    _syncSleep();
  }

  /// Runs the fade and the expiry while a countdown is on. The fade writes the
  /// volume directly: through _setVolume each step would become the new base.
  void _syncSleep() {
    // Leaving for the next video: the next player takes over.
    if (_committed || _movieAdvancing || sleepTimer.handingOff) return;
    if (sleepTimer.left == null) {
      _sleepTicker?.cancel();
      _sleepTicker = null;
    } else {
      _sleepTicker ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _syncSleep(),
      );
    }
    final volume = _sleepFade.step(sleepTimer.level, _player.state.volume);
    if (volume != null) {
      _player
          .setVolume(volume)
          .catchError((Object e) => debugPrint('sleep fade: $e'));
    }
    // A video still opening would start playing after the pause.
    if (sleepTimer.expired && _started && !_opening) _sleepExpired();
  }

  Future<void> _sleepExpired() async {
    sleepTimer.choose(SleepChoice.off);
    _sleepTicker?.cancel();
    _sleepTicker = null;
    try {
      await _player.pause();
      // Only once paused, or the volume comes back over a playing video.
      final volume = _sleepFade.end();
      if (volume != null) await _player.setVolume(volume);
    } catch (e) {
      debugPrint('sleep timer: $e');
    }
    if (mounted) _showToast(_sleepToast);
  }

  late final _audioSync = AudioSync(
    (seconds) => _player.setProperty('audio-delay', '$seconds'),
  );

  Widget? _syncRow() => AudioSyncRow(sync: _audioSync);

  List<Chapter> _chapters = const [];
  Segments? _lookup;

  /// mpv reports this on every file start, load and end, so a retry or a source
  /// switch can't keep the last file's chapters.
  Future<void> _watchChapters() =>
      _player.observeProperty('chapter-list', (list) async {
        if (!mounted) return;
        _chapters = parseChapters(list);
        _applySegments();
        if (device.tv) _tvRefresh.value++;
      });

  /// The lookup and this file's chapters arrive in either order, and a retry
  /// brings the chapters again, so the tracker keeps its history unless the
  /// segments really changed.
  void _applySegments() {
    final segments = settings.skipSegments
        ? mergeSegments(_lookup, chapterSegments(_chapters))
        : null;
    if (segments == _segments &&
        (segments == null || _skips?.auto == settings.autoSkip)) {
      return;
    }
    _segments = segments;
    _skips = segments == null
        ? null
        : SkipTracker(
            segments,
            auto: settings.autoSkip,
            resume: _resumePosition,
          );
    _upNext();
    _syncSkip();
  }

  Widget? _chaptersRow() {
    if (widget.live || !hasChapterList(_chapters)) return null;
    final chapters = _chapters;
    return Builder(
      builder: (tools) => ToolRow(
        icon: Icons.format_list_bulleted,
        label: 'Chapters',
        value: '${chapters.length}',
        child: ChapterPanel(
          chapters: chapters,
          positions: _player.stream.position,
          position: _pos,
          embedded: true,
          onSelect: (start) {
            Navigator.pop(tools);
            _cancelSeek();
            _seekTo(start);
          },
        ),
      ),
    );
  }

  late final _lock = widget.touchLock ?? TouchLock();

  Widget? _lockRow() => device.tv
      ? null
      : Builder(
          builder: (sheet) => ToolRow(
            icon: Icons.lock_outline,
            label: 'Lock screen',
            onTap: () {
              Navigator.pop(sheet);
              HapticFeedback.mediumImpact();
              _lock.lock();
            },
          ),
        );

  /// A refused Back still calls this: media_kit's PopScope ignores didPop.
  Future<void> _exitedFullscreen() async {
    if (!_lock.holdsBack) {
      await _pagePresentation();
      if (mounted && _dramaWave) {
        _video.currentState?.update(
          subtitleViewConfiguration: _subtitleView(portrait: true),
        );
      }
    }
  }

  /// The picture-in-picture window is too small for a phone's caption size, so it keeps media_kit's own scaling.
  SubtitleViewConfiguration _captionView() => subtitleView(
    _appearance,
    screen: device.tv || _pip.active ? null : MediaQuery.sizeOf(context),
  );

  SubtitleViewConfiguration _subtitleView({bool? portrait}) {
    final view = _captionView();
    if (!_dramaWave ||
        widget.onFeedNext == null ||
        device.tv ||
        _pip.active ||
        !(portrait ?? (_video.currentState?.isFullscreen() != true))) {
      return view;
    }
    return SubtitleViewConfiguration(
      style: view.style,
      textScaler: view.textScaler,
      padding: EdgeInsets.fromLTRB(
        FlickTokens.railGap,
        0,
        72,
        120 + MediaQuery.paddingOf(context).bottom,
      ),
    );
  }

  void _cancelSeek() {
    _seekTimer?.cancel();
    _burst.cancel();
    _seek.value = (0, 0);
  }

  void _nudge(int seconds) {
    final range = _liveRange.value;
    if (widget.live && range == null) return;
    // From _pos, not state.position: open() reports 0 until mpv seeks.
    final counted = _burst.nudge(
      seconds,
      position: _pos,
      duration: widget.live ? range!.end : _player.state.duration,
      start: widget.live ? range!.start : Duration.zero,
    );
    if (!counted) return;
    HapticFeedback.selectionClick();
    _seek.value = (_burst.side, _burst.total);
    _seekTimer?.cancel();
    _seekTimer = Timer(const Duration(milliseconds: 400), () {
      final target = _burst.settle();
      if (target != null) {
        _seekTo(target);
      }
      _seek.value = (0, _burst.total);
    });
  }

  Future<void> _seekTo(Duration target) async {
    _earlyEnd.cancel();
    _completed = _endedEarly = false;
    _pauseWait.seek(DateTime.now());
    _seekedAt = DateTime.now();
    _syncPauseWait();
    if (widget.live) {
      final range = _liveRange.value;
      if (range == null) return;
      target = target < range.start
          ? range.start
          : target > range.end
          ? range.end
          : target;
    }
    _pos = target;
    await _player.seek(target).catchError(_showError);
    _mediaUpdate();
  }

  /// Single videos only; Live and the DramaWave feed own their own transport.
  bool get _mediaOwner => !widget.live && widget.onFeedNext == null;

  /// The system session needs the state, not every position tick: it extrapolates from the last position.
  void _mediaUpdate() {
    if (!_mediaOwner || !mounted) return;
    final p = widget.playback, state = _player.state, poster = p?.poster;
    mediaControls.update(
      this,
      title: p?.title ?? widget.title,
      subtitle: p?.subtitle,
      artwork: poster != null && poster.startsWith(RegExp('https?://'))
          ? poster
          : null,
      playing: state.playing,
      positionMs: _pos.inMilliseconds,
      durationMs: state.duration.inMilliseconds,
      canNext: _next != null && !_resolving && !_committed,
      rate: state.rate,
    );
  }

  Future<void> _mediaCommand(String action, int? positionMs) async {
    if (!mounted) return;
    final playing = _player.state.playing, duration = _player.state.duration;
    switch (action) {
      case 'play':
        if (!playing) await _player.playOrPause();
      case 'pause' || 'stop':
        if (playing) await _player.pause();
      case 'toggle':
        await _player.playOrPause();
      case 'seekForward':
        _nudge(10);
      case 'seekBackward':
        _nudge(-10);
      case 'seekTo':
        if (positionMs != null && duration > Duration.zero) {
          await _seekTo(
            Duration(
              milliseconds: positionMs.clamp(0, duration.inMilliseconds),
            ),
          );
        }
      case 'next':
        if (_next != null && !_resolving && !_committed) {
          await _commit(forced: true);
        }
    }
  }

  /// media_kit's controls with the double-tap seek layer on top, in the page
  /// and in media_kit's fullscreen route. While a burst is open its side
  /// takes the taps itself, so media_kit doesn't flash the controls on each.
  Widget _controls(VideoState state) => ListenableBuilder(
    listenable: _pip,
    builder: (_, _) => _pip.active
        ? const SizedBox.shrink()
        : _dramaWave && widget.onFeedNext != null && !state.isFullscreen()
        ? _dramaControls(state)
        : _portraitLive && !state.isFullscreen()
        ? Stack(
            children: [
              KeyedSubtree(
                key: ValueKey(MediaQuery.accessibleNavigationOf(context)),
                child: MaterialVideoControls(state),
              ),
              Positioned.fill(child: _toastLayer()),
              Positioned.fill(child: _controlFeedback()),
            ],
          )
        : _touchControls(state),
  );

  bool get _feedClear =>
      !_panel &&
      !_sheetShowing &&
      !_queueShowing &&
      !_episodesShowing &&
      !_pip.active &&
      !_committed &&
      !_retrying &&
      !_lock.locked;

  Future<void> _feedMove(int direction, {bool automatic = false}) async {
    if (widget.onFeedNext == null ||
        !_feedForeground ||
        _pip.active ||
        _committed ||
        (!automatic && !_feedClear)) {
      return;
    }
    setState(() {
      _committed = true;
      _forced = !automatic;
    });
    try {
      if (_video.currentState?.isFullscreen() == true) {
        await _lock.leave(() => _video.currentState?.exitFullscreen());
      }
      if (!mounted || !_feedForeground || _pip.active) return;
      await widget.onFeedNext!(direction);
    } catch (error) {
      if (mounted) {
        _controlNotice.value = error is DramaWaveException
            ? error.toString()
            : error is StateError
            ? error.message.toString()
            : 'Could not open the episode. Try Next again.';
      }
    } finally {
      if (mounted) setState(() => _committed = false);
    }
  }

  Widget _dramaControls(VideoState state) => ListenableBuilder(
    listenable: Listenable.merge([_tvRefresh, _lock]),
    builder: (context, _) => Stack(
      children: [
        StreamBuilder<bool>(
          stream: _player.stream.playing,
          initialData: _player.state.playing,
          builder: (context, snapshot) => DramaPortraitControls(
            title: _displayTitle,
            subtitle: widget.playback?.subtitle,
            playing: snapshot.data ?? false,
            loading: _committed,
            enabled: _feedClear,
            onToggle: () => _player.playOrPause().catchError(_showError),
            onPrevious: () => _feedMove(-1),
            onNext: () => _feedMove(1),
            onBack: () => Navigator.maybePop(context),
            onRewind: () => _nudge(-10),
            onForward: () => _nudge(10),
            companion: _companionSupported ? _companionButton() : null,
            timeline: IgnorePointer(
              ignoring: !_feedClear,
              child: Semantics(
                label: 'Playback position',
                onIncrease: _feedClear ? () => _nudge(10) : null,
                onDecrease: _feedClear ? () => _nudge(-10) : null,
                child: MaterialVideoControlsTheme(
                  normal: MaterialVideoControlsTheme.of(context).normal
                      .copyWith(
                        seekBarMargin: EdgeInsets.zero,
                        seekBarContainerHeight: 48,
                        seekBarAlignment: Alignment.center,
                      ),
                  fullscreen: MaterialVideoControlsTheme.of(context).fullscreen,
                  child: MaterialSeekBar(onSeekStart: _cancelSeek),
                ),
              ),
            ),
            position: const MaterialPositionIndicator(),
            actions: [
              FlickButton.icon(
                Icons.video_library_outlined,
                label: 'Episodes',
                tooltip: 'Episodes',
                onPressed: _feedClear && widget.resolveEpisode != null
                    ? () => _showEpisodes(context)
                    : null,
              ),
              FlickButton.icon(
                Icons.closed_caption_outlined,
                label: 'Subtitles',
                tooltip: 'Subtitles',
                onPressed: _feedClear ? _openTracks : null,
              ),
              FlickButton.icon(
                Icons.skip_next,
                label: 'Next episode',
                tooltip: 'Next episode',
                onPressed: _feedClear ? () => _feedMove(1) : null,
              ),
              FlickButton.icon(
                Icons.fullscreen,
                label: 'Fullscreen',
                tooltip: 'Fullscreen',
                onPressed: _feedClear ? () => state.enterFullscreen() : null,
              ),
              FlickButton.icon(
                Icons.tune,
                label: 'Player tools',
                tooltip: 'Player tools',
                onPressed: _feedClear ? () => _showTools(context) : null,
              ),
            ],
          ),
        ),
        Positioned.fill(child: _skipLayer()),
        Positioned.fill(child: _toastLayer()),
        Positioned.fill(child: _controlFeedback()),
      ],
    ),
  );

  late final _swipe = SwipeControl(
    enabled: () =>
        settings.swipeControls &&
        !device.tv &&
        !_panel &&
        !_sheetShowing &&
        !_queueShowing &&
        !_pip.active,
    read: (kind) async {
      if (kind == GestureKind.brightness) return screenBrightness.read();
      _swipeFromVolume = _player.state.volume;
      return _swipeFromVolume / 100;
    },
    write: (kind, level) {
      if (kind == GestureKind.brightness) {
        screenBrightness.write(level);
        return;
      }
      _setVolume(level * 100);
      // Mute's restore level is where the swipe began, not its last step before 0.
      if (level == 0 && _swipeFromVolume > 0) {
        _unmutedVolume = _swipeFromVolume;
      }
    },
    announce: (message) {
      if (!mounted) return;
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        TextDirection.ltr,
      );
    },
    onCommit: (pointer) {
      _taps.cancel(pointer);
      _hushBars();
    },
  );
  double _swipeFromVolume = 0;

  Widget _touchControls(VideoState state) => Stack(
    children: [
      ListenableBuilder(
        listenable: Listenable.merge([_speedOpen, _hush]),
        builder: (context, _) {
          final held = _speedOpen.value;
          final theme = MaterialVideoControlsTheme.of(context);
          MaterialVideoControlsThemeData hold(
            MaterialVideoControlsThemeData data,
          ) => data.copyWith(
            visibleOnMount: _speedUsed || data.visibleOnMount,
            // shortcut: media_kit has no timer hold API; one day covers this popover, replace when it exposes one.
            controlsHoverDuration: held
                ? const Duration(days: 1)
                : data.controlsHoverDuration,
          );
          return MaterialVideoControlsTheme(
            normal: hold(theme.normal),
            fullscreen: hold(theme.fullscreen),
            child: KeyedSubtree(
              key: ValueKey((
                held,
                _hush.value,
                MediaQuery.accessibleNavigationOf(context),
              )),
              child: MaterialVideoControls(state),
            ),
          );
        },
      ),
      Positioned.fill(
        child: IgnorePointer(
          ignoring: _panel,
          child: LayoutBuilder(
            builder: (context, box) {
              final size = box.biggest;
              final pad = MediaQuery.paddingOf(context);
              final barHeight = _dramaWave && !state.isFullscreen()
                  ? _barHeight * 2
                  : _barHeight;
              final top = barHeight + pad.top;
              final bottom = barHeight + _seekBarHeight + pad.bottom;
              final skew = (pad.left - pad.right).abs() / 2;
              final side = size.width / 2 - seekMiddle(size.width, skew: skew);
              return Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (e) {
                  _taps.down(e.pointer, e.localPosition, e.timeStamp);
                  _swipe.down(e, size, top: top, bottom: bottom);
                },
                onPointerMove: (e) {
                  _taps.move(e.pointer, e.localPosition);
                  _swipe.move(e);
                },
                onPointerCancel: (e) {
                  _taps.cancel(e.pointer);
                  _swipe.cancel(e);
                },
                onPointerUp: (e) {
                  _swipe.up(e);
                  final side = _taps.up(
                    e.pointer,
                    e.localPosition,
                    e.timeStamp,
                    zone: seekZone(
                      e.localPosition,
                      size,
                      top: top,
                      bottom: bottom,
                      skew: skew,
                    ),
                    burst: _seek.value.$1,
                  );
                  if (side != 0) {
                    if (_seek.value.$1 == 0) _hushBars();
                    _nudge(side * 10);
                  }
                },
                child: ValueListenableBuilder(
                  valueListenable: _seek,
                  builder: (_, seek, _) => Stack(
                    children: [
                      // Between the bands: the bars and the time stay readable.
                      Positioned(
                        left: 0,
                        right: 0,
                        top: top,
                        bottom: bottom,
                        child: IgnorePointer(
                          child: SeekRipple(side: seek.$1, seconds: seek.$2),
                        ),
                      ),
                      if (seek.$1 != 0)
                        Positioned(
                          left: seek.$1 < 0 ? 0 : size.width - side,
                          width: side,
                          top: top,
                          bottom: bottom,
                          child: const Listener(
                            behavior: HitTestBehavior.opaque,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
      Positioned.fill(child: SwipeHud(_swipe)),
      Positioned.fill(child: _skipLayer()),
      Positioned.fill(child: _toastLayer()),
      Positioned.fill(child: _controlFeedback()),
      // Last, above every other layer. The page has its own, and this route covers it.
      Positioned.fill(
        child: Builder(
          builder: (context) => isFullscreen(context)
              ? TouchLockLayer(lock: _lock)
              : const SizedBox.shrink(),
        ),
      ),
    ],
  );

  Widget _controlFeedback() => ValueListenableBuilder<String?>(
    valueListenable: _controlNotice,
    builder: (_, message, _) => message == null
        ? const SizedBox.shrink()
        : PlayerFeedback(
            message: message,
            onDismiss: () => _controlNotice.value = null,
          ),
  );

  @override
  Widget build(BuildContext context) {
    if (context.tv) return _buildTv();
    final next = _next;
    final bar = <Widget>[
      ListenableBuilder(
        listenable: _tvRefresh,
        builder: (_, _) => _TopBar(
          title: _displayTitle,
          subtitle: widget.playback?.subtitle,
          buffer: _BufferAhead(_player),
          screen: _companionSupported ? _companionButton() : null,
          subtitles: _portraitLive || _dramaWave
              ? null
              : Semantics(
                  label: 'Subtitles, $_activeSubtitle',
                  button: true,
                  child: TextButton.icon(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
                    focusNode: _entryFocus,
                    style: TextButton.styleFrom(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
                      fixedSize: const Size(96, 48),
                      padding: EdgeInsets.zero,
                      foregroundColor: FlickTokens.textPrimary,
                      textStyle: FlickText.button,
                    ),
                    onPressed: _openTracks,
                    icon: const Icon(Icons.closed_caption_outlined, size: 20),
                    label: const Text('Subtitles'),
                  ),
                ),
        ),
      ),
    ];
    final tools = Builder(
      builder: (routeContext) => HoverIcon(
        child: IconButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
          tooltip: 'Player tools',
          onPressed: () => _showTools(routeContext),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.tune),
        ),
      ),
    );
    // Only a raw touch reveals media_kit's bars, which TalkBack can't send, so
    // they stay up while it is on.
    final reader = MediaQuery.accessibleNavigationOf(context);
    final theme = MaterialVideoControlsThemeData(
      visibleOnMount: reader,
      controlsHoverDuration: reader
          ? const Duration(days: 1)
          : const Duration(seconds: 1),
      displaySeekBar: !widget.live,
      topButtonBar: bar,
      topButtonBarMargin: EdgeInsets.zero,
      buttonBarHeight: _barHeight,
      // Stateless: media_kit never rebuilds its bars (see _nextBar).
      // A fixed width, so the group stays inside seekZone's middle.
      primaryButtonBar: [
        SizedBox(
          width: primaryBarWidth,
          child: ValueListenableBuilder(
            valueListenable: _liveRange,
            builder: (_, range, _) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _SeekButton(
                  _player,
                  back: true,
                  onPressed: !widget.live || range != null
                      ? () => _nudge(-10)
                      : null,
                ),
                PhonePlayButton(_player),
                _SeekButton(
                  _player,
                  back: false,
                  onPressed: !widget.live || range != null
                      ? () => _nudge(10)
                      : null,
                ),
              ],
            ),
          ),
        ),
      ],
      bottomButtonBar: [
        if (_hasQueue)
          Builder(
            builder: (routeContext) => HoverIcon(
              child: IconButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
                tooltip: widget.live
                    ? 'Live queue and servers'
                    : 'Playback queue',
                onPressed: () => _showQueue(routeContext),
                icon: const Icon(Icons.playlist_play),
              ),
            ),
          ),
        if (widget.live)
          GoLiveButton(onPressed: _retry)
        else
          PhonePosition(_player, onNudge: _nudge),
        const Spacer(),
        if (!widget.live)
          StreamBuilder<double>(
            stream: _player.stream.rate,
            builder: (context, _) => TextButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
              focusNode: _speedEntryFocus,
              style: TextButton.styleFrom(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
                foregroundColor: FlickTokens.textPrimary,
                minimumSize: const Size(48, 48),
              ),
              onPressed: () => _showSpeed(context),
              child: Tooltip(
                message: 'Playback speed',
                child: Text(speedLabel(_player.state.rate)),
              ),
            ),
          ),
        StreamBuilder<double>(
          stream: _player.stream.volume,
          builder: (context, _) {
            // The controls reuse this widget after hiding, so read live state.
            final muted = _player.state.volume == 0;
            return HoverIcon(
              child: IconButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
                tooltip: muted ? 'Volume (muted)' : 'Volume',
                onPressed: () => _showVolume(context),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
              ),
            );
          },
        ),
        HoverIcon(
          child: IconButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
            tooltip: 'Subtitles',
            focusNode: _portraitLive ? _entryFocus : null,
            onPressed: _openTracks,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.closed_caption_outlined),
          ),
        ),
        tools,
        if (widget.resolveEpisode != null)
          Builder(
            builder: (routeContext) => HoverIcon(
              child: IconButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
                tooltip: 'Episodes',
                onPressed: () => _showEpisodes(routeContext),
                icon: const Icon(Icons.video_library_outlined),
              ),
            ),
          ),
        if (widget.next != null)
          ListenableBuilder(
            listenable: _nextBar,
            builder: (_, _) => _next == null
                ? const SizedBox.shrink()
                : NextEpisodeButton(
                    onPressed: _resolving ? null : () => _commit(forced: true),
                  ),
          ),
        const PhoneFullscreenButton(),
        ListenableBuilder(
          listenable: _pip,
          builder: (_, _) => !_pip.supported
              ? const SizedBox.shrink()
              : StreamBuilder<bool>(
                  stream: _player.stream.playing,
                  initialData: _player.state.playing,
                  builder: (_, playing) => HoverIcon(
                    child: IconButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
                      tooltip: 'Picture-in-picture',
                      onPressed: playing.data == true ? _enterPip : null,
                      icon: const Icon(Icons.picture_in_picture_alt),
                    ),
                  ),
                ),
        ),
      ],
      seekBarColor: FlickTokens.textPrimary.withValues(alpha: 0.2),
      seekBarBufferColor: FlickTokens.textPrimary.withValues(alpha: 0.45),
      seekBarPositionColor: FlickTokens.accent,
      seekBarThumbColor: FlickTokens.accent,
      // Addon playback shows BufferingPanel instead.
      bufferingIndicatorBuilder: (_) => const SizedBox.shrink(),
    );
    final surface = MaterialVideoControlsTheme(
      normal: _portraitLive
          ? theme.copyWith(
              topButtonBar: const [],
              buttonBarHeight: 48,
              primaryButtonBar: [
                SizedBox(
                  width: primaryBarWidth,
                  child: ValueListenableBuilder(
                    valueListenable: _liveRange,
                    builder: (_, range, _) => Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _SeekButton(
                          _player,
                          back: true,
                          onPressed: range == null ? null : () => _nudge(-10),
                        ),
                        PhonePlayButton(_player),
                        _SeekButton(
                          _player,
                          back: false,
                          onPressed: range == null ? null : () => _nudge(10),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              // No room inline; the tools appear once fullscreen.
              bottomButtonBar: [
                for (final item in theme.bottomButtonBar)
                  if (!identical(item, tools)) item,
              ],
              bottomButtonBarMargin: EdgeInsets.zero,
            )
          : _dramaWave
          ? theme.copyWith(
              topButtonBarMargin: MediaQuery.paddingOf(
                context,
              ).copyWith(bottom: 0),
              bottomButtonBarMargin:
                  theme.bottomButtonBarMargin +
                  MediaQuery.paddingOf(context).copyWith(top: 0),
              buttonBarHeight: _barHeight * 2,
              seekBarMargin: EdgeInsets.only(
                left: FlickTokens.railGap + MediaQuery.paddingOf(context).left,
                right:
                    FlickTokens.railGap + MediaQuery.paddingOf(context).right,
                bottom: _barHeight * 2 + MediaQuery.paddingOf(context).bottom,
              ),
              bottomButtonBar: [
                Expanded(
                  child: PortraitPlayerToolbar(
                    children: [
                      for (final item in theme.bottomButtonBar)
                        if (item is! Spacer) item,
                    ],
                  ),
                ),
              ],
            )
          : theme,
      fullscreen: theme,
      child: Stack(
        children: [
          ExcludeFocus(
            excluding: _panel,
            child: ExcludeSemantics(
              excluding: _panel,
              child: _player.video(
                key: _video,
                fit: _fit.value,
                subtitleViewConfiguration: _subtitleView(),
                // Android onStop pauses playback after PiP is dismissed.
                pauseUponEnteringBackgroundMode:
                    !device.desktop && !_androidPip,
                controls: _controls,
                // media_kit's default shows the bars and unlocks rotation.
                onEnterFullscreen: () async {
                  if (_dramaWave) {
                    _video.currentState?.update(
                      subtitleViewConfiguration: _captionView(),
                    );
                  }
                  await setPlayerPresentation();
                },
                onExitFullscreen: _exitedFullscreen,
              ),
            ),
          ),
          if (!_portraitLive && !_pip.active && _error == null)
            Positioned.fill(
              child: ExcludeFocus(
                excluding: _panel,
                child: ExcludeSemantics(
                  excluding: _panel,
                  child: TickerMode(
                    enabled: !_panel,
                    child: ValueListenableBuilder(
                      valueListenable: _bufferTick,
                      builder: (_, _, _) => BufferingPanel(
                        liveSport: _loadingSport,
                        view: _bufferView,
                        waiting: _since != null,
                        title: _displayTitle,
                        logo: widget.playback?.logo,
                        poster: widget.playback?.poster,
                        initiallyShown: widget.panelShown,
                        held: _noticeOpen,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (!_pip.active && next != null && widget.onFeedNext == null)
            Positioned.fill(
              child: SafeArea(
                child: Padding(
                  // Clears the bottom bar whether it shows or not:
                  // media_kit keeps the controls' visibility private.
                  padding: EdgeInsets.only(
                    right: FlickTokens.railGap,
                    bottom:
                        (_dramaWave ? _barHeight * 2 : _barHeight) +
                        FlickTokens.railGap,
                  ),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: ExcludeFocus(
                      excluding: _panel,
                      child: ExcludeSemantics(
                        excluding: _panel,
                        child: UpNextCard(
                          view: _upNextView(next, _player.state.position),
                          episode: next.episode,
                          autoplay: settings.autoplayNext,
                          onNext: _commit,
                          onDismiss: () {
                            setState(() => _dismissed = true);
                            _upNext();
                          },
                          onAutoplay: _setAutoplay,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            key: const ValueKey('failure-slot'),
            child: FailureSlot(
              show: !_portraitLive && !_pip.active && _error != null,
              failure: _playbackFailure,
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: !_panel,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_panel) return;
        if (_languages) {
          setState(() {
            _languages = false;
            _search = '';
          });
        } else {
          _togglePanel(false);
        }
      },
      child: Scaffold(
        backgroundColor: FlickTokens.background,
        body: Stack(
          children: [
            Positioned.fill(
              child: ExcludeFocus(
                excluding: _panel,
                child: ExcludeSemantics(
                  excluding: _panel,
                  child: _portraitLive && !_pip.active
                      ? LivePlayerPage(
                          video: surface,
                          title: _displayTitle,
                          event: _currentEvent,
                          channel: _currentChannel,
                          onLive: _retry,
                          queue:
                              _currentEvent != null &&
                                  _currentChannel != null &&
                                  widget.liveClient != null
                              ? LiveQueuePanel(
                                  key: _inlineQueue,
                                  client: widget.liveClient!,
                                  event: _currentEvent!,
                                  channel: _currentChannel!,
                                  onSwitch: _switchLive,
                                  embedded: true,
                                )
                              : const SizedBox.shrink(),
                          feedback: _error != null
                              ? _playbackFailure()
                              : TickerMode(
                                  enabled: !_panel,
                                  child: ValueListenableBuilder(
                                    valueListenable: _bufferTick,
                                    builder: (_, _, _) => BufferingPanel(
                                      liveSport: _loadingSport,
                                      view: _bufferView,
                                      waiting: _since != null,
                                      title: _displayTitle,
                                    ),
                                  ),
                                ),
                        )
                      : surface,
                ),
              ),
            ),
            if (!_pip.active && _panel)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: () => _togglePanel(false),
                ),
              ),
            if (!_pip.active)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor:
                        _portraitLive ||
                            MediaQuery.sizeOf(context).aspectRatio < 1
                        ? 1
                        : .5,
                    heightFactor: 1,
                    child: AnimatedSlide(
                      offset: _panel ? Offset.zero : const Offset(1, 0),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : FlickTokens.sheetDuration,
                      curve: _panel
                          ? FlickTokens.curveIn
                          : FlickTokens.curveOut,
                      child: IgnorePointer(
                        ignoring: !_panel,
                        child: ExcludeFocus(
                          excluding: !_panel,
                          child: ExcludeSemantics(
                            excluding: !_panel,
                            child: _tracksPanel(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              key: const ValueKey('touch-lock'),
              child: TouchLockLayer(lock: _lock, pip: _pip.active),
            ),
          ],
        ),
      ),
    );
  }

  Widget _playbackFailure() {
    final playback = widget.playback;
    return PlaybackFailure(
      cause: "The source didn't respond or the file can't be played.",
      retrying: _retrying,
      onRetry: _retry,
      escapeLabel: widget.resumingExact
          ? 'Choose another server'
          : widget.live && _hasQueue
          ? 'Choose another source'
          : 'Back',
      onEscape: widget.resumingExact
          ? () => Navigator.pop(context, const ChooseResumeServer())
          : widget.live && _hasQueue
          ? () => _showQueue(context)
          : () => Navigator.pop(context),
      episode: failureEpisode(playback),
      context: failureContext(playback),
      poster: playback?.poster,
      live: widget.live && _retrying
          ? LiveLoading(
              sport: _loadingSport!,
              label: 'Opening live stream…',
              compact: true,
            )
          : null,
    );
  }

  Widget _buildTv() => Scaffold(
    backgroundColor: FlickTokens.background,
    body: Stack(
      children: [
        _player.video(
          key: _video,
          fit: _fit.value,
          subtitleViewConfiguration: subtitleView(_appearance),
          controls: NoVideoControls,
          pauseUponEnteringBackgroundMode: !device.desktop,
          onExitFullscreen: setPlayerPresentation,
        ),
        Positioned.fill(
          child: ListenableBuilder(
            listenable: Listenable.merge([
              _tvRefresh,
              _controlNotice,
              _skipOffer,
              _seek,
              _bufferTick,
            ]),
            builder: (context, _) {
              final next = _next;
              final view = next == null
                  ? null
                  : _upNextView(next, _player.state.position);
              final skip = _skipOffer.value;
              if (_pip.active) {
                return DesktopPipControls(
                  playing: _player.state.playing,
                  position: _player.state.position,
                  duration: _player.state.duration,
                  failed: _error != null,
                  onToggle: () => _player.playOrPause().catchError(_showError),
                  onExpand: _leaveDesktopPip,
                  onClose: _closeDesktopPip,
                  onDrag: _pip.drag,
                  onResize: _pip.resize,
                  onNudge:
                      (widget.live
                          ? _liveRange.value != null
                          : _player.state.duration > Duration.zero)
                      ? _nudge
                      : null,
                  onSeek: widget.live
                      ? null
                      : (target) {
                          // A pending nudge would seek back over this.
                          _cancelSeek();
                          _seekTo(target);
                        },
                  pending: _seek.value.$1 * _seek.value.$2,
                );
              }
              return TvPlayerControls(
                onSkip: skip == null ? null : _skipOffered,
                skip: SkipButton(kind: skip, onPressed: _skipOffered),
                onQueue: _hasQueue ? () => _showQueue(context) : null,
                modal:
                    _queueShowing ||
                    _sheetShowing ||
                    _controlNotice.value != null,
                onChooseSource: widget.resumingExact
                    ? () => Navigator.pop(context, const ChooseResumeServer())
                    : widget.live && _hasQueue
                    ? () => _showQueue(context)
                    : null,
                onSpeed: widget.live ? null : _showSpeed,
                onTools: _showTools,
                onEpisodes: widget.resolveEpisode == null
                    ? null
                    : () => _showEpisodes(context),
                episodesOpen: _episodesShowing,
                onFullscreen: device.desktop
                    ? () => Actions.invoke(context, const FullscreenIntent())
                    : null,
                onPip: _desktopPip && _pip.supported ? _enterPip : null,
                chapters: _chapters,
                live: widget.live,
                liveRange: _liveRange.value,
                onLive: _retry,
                title: _displayTitle,
                subtitle: widget.playback?.subtitle,
                position: _player.state.position,
                now: () => (
                  position: _player.state.position,
                  range: _liveRange.value,
                ),
                onBar: (shown) => _tvBar = shown,
                duration: _player.state.duration,
                buffer: _player.state.buffer,
                playing: _player.state.playing,
                muted: _player.state.volume == 0,
                onVolume: _showVolume,
                onVolumeStep: (delta) => _setVolume(
                  ((_sleepFade.base ?? _player.state.volume) + delta).clamp(
                    0.0,
                    100.0,
                  ),
                ),
                onToggleCaptions: _toggleCaptions,
                onMute: _toggleMute,
                panel: _panel,
                tracks: _panel ? _tracksPanelTv() : const SizedBox(),
                buffering: _bufferView,
                liveSport: _loadingSport,
                waiting: _since != null,
                logo: widget.playback?.logo,
                poster: widget.playback?.poster,
                panelShown: widget.panelShown,
                panelHeld: _noticeOpen,
                error: _error,
                failureEpisode: failureEpisode(widget.playback),
                failureContext: failureContext(widget.playback),
                retrying: _retrying,
                subtitlesOn: _activeSubtitle != 'Off',
                onToggle: () => _player.playOrPause().catchError(_showError),
                onSeek: _seekTo,
                onExit: () => Navigator.pop(context),
                onRetry: _retry,
                onRefresh: device.desktop && _canRefresh ? _refresh : null,
                onTracks: () => _togglePanel(true),
                onCloseTracks: () {
                  if (_languages) {
                    _tvLanguages(false);
                  } else if (_trackView != _TracksView.subtitles) {
                    setState(() => _trackView = _TracksView.subtitles);
                  } else {
                    _togglePanel(false);
                  }
                },
                onNext: next == null || _resolving
                    ? null
                    : () => _commit(forced: true),
                upNextVisible: view?.visible ?? false,
                upNext: next == null
                    ? null
                    : UpNextCard(
                        view: view!,
                        episode: next.episode,
                        autoplay: settings.autoplayNext,
                        onNext: _commit,
                        onDismiss: () {
                          setState(() => _dismissed = true);
                          _upNext();
                        },
                        onAutoplay: _setAutoplay,
                      ),
              );
            },
          ),
        ),
        if (!_pip.active) ...[
          Positioned.fill(child: _toastLayer()),
          Positioned.fill(child: _controlFeedback()),
        ],
      ],
    ),
  );

  void _tvLanguages(bool open) {
    setState(() => _languages = open);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _panel) {
        (open ? _tvLanguageChoice : _tvLanguageFocus).requestFocus();
      }
    });
  }

  Widget _tracksPanelTv() {
    final captions = _captions;
    final languages = captions.map((c) => c.lang).toSet();
    final language = _language ?? languages.firstOrNull;
    final active = _selected ?? _player.state.track.subtitle;
    final audio = _audioTracks;
    Widget retryNotice(
      String sentence,
      String label,
      VoidCallback? onTap,
      LedgerGlyph glyph,
    ) => FlickNotice(
      sentence: sentence,
      glyph: glyph,
      layout: NoticeLayout.inline,
      actions: [FlickButton(label, notice: true, onPressed: onTap)],
    );

    Widget row(
      String label,
      VoidCallback? onTap, {
      bool selected = false,
      String? detail,
      FocusNode? node,
    }) {
      final item = Semantics(
        selected: selected,
        child: RevealArea(
          child: FocusFrame.button(  // stock:allow row
            compact: false,
            semanticLabel: [label, ?detail].join(', '),
            onActivate: onTap,
            focusNode: node,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Container(
                decoration: BoxDecoration(
                  color: selected ? FlickTokens.surface2 : null,
                  borderRadius: BorderRadius.circular(
                    FlickTokens.controlRadius,
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: FlickTokens.grid),
                      child: Visibility(
                        visible: selected,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: const SlashMarker(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: context.tv
                                  ? FlickTv.body
                                  : FlickText.button,
                            ),
                            if (detail != null && detail.isNotEmpty)
                              Text(
                                detail,
                                style:
                                    (context.tv
                                            ? FlickTv.meta
                                            : FlickText.metadata)
                                        .copyWith(
                                          color: FlickTokens.textSecondary,
                                        ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return selected ? InitialFocus(child: item) : item;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (_languages || _trackView == _TracksView.adjustments)
              FlickButton.icon(
                Icons.arrow_back,
                label: 'Back to subtitles',
                onPressed: () {
                  if (_languages) {
                    _tvLanguages(false);
                  } else {
                    setState(() => _trackView = _TracksView.subtitles);
                  }
                },
              ),
            Expanded(
              child: Focus(
                focusNode: _headingFocus,
                child: Semantics(
                  header: true,
                  child: Text(
                    _languages
                        ? 'Languages'
                        : _trackView == _TracksView.adjustments
                        ? 'Subtitle adjustments'
                        : 'Subtitles & audio',
                    style: context.tv
                        ? FlickTv.railHeading
                        : FlickText.cardTitle,
                  ),
                ),
              ),
            ),
            FlickButton.icon(
              Icons.close,
              label: 'Close subtitles',
              tooltip: 'Close subtitles',
              focusNode: _trackCloseFocus,
              onPressed: () => _togglePanel(false),
            ),
          ],
        ),
        if (!_languages && _trackView != _TracksView.adjustments) ...[
          const SizedBox(height: FlickTokens.railGap),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (view, label, value) in [
                (_TracksView.subtitles, 'Subtitles', _activeSubtitle),
                (_TracksView.audio, 'Audio', _activeAudio),
              ])
                Expanded(
                  child: FlickChoice(
                    label: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label),
                        Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (context.tv ? FlickTv.meta : FlickText.metadata)
                                  .copyWith(color: FlickTokens.textSecondary),
                        ),
                      ],
                    ),
                    selected: _trackView == view,
                    onSelected: (_) => setState(() => _trackView = view),
                  ),
                ),
            ],
          ),
          const SizedBox(height: FlickTokens.railGap),
        ] else if (_languages)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextField(
              controller: _languageSearch,
              onChanged: (value) => setState(() => _search = value),
              decoration: const InputDecoration(
                labelText: 'Search languages',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
        Expanded(
          child: ListView(
            key: ValueKey((_languages, _trackView, language)),
            controller: _scrolls.putIfAbsent(
              '${_languages ? 'languages' : _trackView.name}:$language',
              ScrollController.new,
            ),
            padding: const EdgeInsets.all(FlickTv.gridPad),
            children: [
              if (_languages) ...[
                for (final lang in languages.where(
                  (code) => subtitleLanguageName(
                    code,
                  ).toLowerCase().contains(_search.toLowerCase()),
                ))
                  row(
                    subtitleLanguageName(lang),
                    () {
                      _language = lang;
                      _tvLanguages(false);
                    },
                    selected: lang == language,
                    node: lang == language ? _tvLanguageChoice : null,
                  ),
                if (!languages.any(
                  (code) => subtitleLanguageName(
                    code,
                  ).toLowerCase().contains(_search.toLowerCase()),
                ))
                  row('No subtitle languages available', null),
              ] else if (_trackView == _TracksView.adjustments) ...[
                _subtitleAdjustments(expanded: true),
              ] else if (_trackView == _TracksView.audio) ...[
                for (final track in audio)
                  row(
                    track.title ??
                        subtitleLanguageName(track.language ?? 'und'),
                    _audioPending ? null : () => _chooseAudio(track),
                    selected: track.id == _player.state.track.audio.id,
                  ),
                if (audio.isEmpty) row('No alternate audio tracks', null),
                if (_audioFailure != null)
                  retryNotice(
                    _audioFailure!,
                    'Retry audio',
                    _failedAudio == null
                        ? null
                        : () => _chooseAudio(_failedAudio!),
                    LedgerGlyph.playback,
                  ),
              ] else ...[
                row(
                  'Off',
                  _pending == null
                      ? () => _choose((
                          track: SubtitleTrack.no(),
                          url: null,
                          lang: language ?? 'und',
                          label: 'Off',
                          detail: '',
                        ))
                      : null,
                  selected: active.id == 'no' || active.id == 'auto',
                ),
                row(
                  'Language',
                  languages.isEmpty ? null : () => _tvLanguages(true),
                  node: _tvLanguageFocus,
                  detail: language == null
                      ? 'Choose language'
                      : subtitleLanguageName(language),
                ),
                row(
                  'Adjustments',
                  () => setState(() => _trackView = _TracksView.adjustments),
                  detail: 'Appearance & timing',
                ),
                if (widget.downloadId != null) _offlineSubtitleControls(),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Skeleton(height: 48),
                  ),
                if (_catalogueError != null)
                  retryNotice(
                    _catalogueError!,
                    'Retry subtitles',
                    _fetchSubtitles,
                    LedgerGlyph.source,
                  ),
                if (_subtitleError != null)
                  retryNotice(_subtitleError!, 'Retry subtitle file', () {
                    if (_failed case final caption?) _choose(caption);
                  }, LedgerGlyph.playback),
                if (_notice != null)
                  retryNotice(
                    _notice!,
                    'Choose language',
                    languages.isEmpty ? null : () => _tvLanguages(true),
                    LedgerGlyph.empty,
                  ),
                if (!_loading && _catalogueError == null && captions.isEmpty)
                  retryNotice(
                    'No subtitles found for this episode',
                    'Retry subtitles',
                    () {
                      _fetched = false;
                      _fetchSubtitles();
                    },
                    LedgerGlyph.empty,
                  ),
                for (final caption in captions.where((c) => c.lang == language))
                  row(
                    caption.label,
                    _pending == null ? () => _choose(caption) : null,
                    selected: active.id == caption.track.id,
                    detail: _pending == (caption.url ?? caption.track.id)
                        ? 'Opening subtitles…'
                        : caption.detail,
                  ),
              ],
              if (!_languages && _next != null)
                row(
                  'Autoplay next episode',
                  _resolving
                      ? null
                      : () => _setAutoplay(!settings.autoplayNext),
                  detail: settings.autoplayNext ? 'On' : 'Off',
                ),
              row(_languages ? 'Back to subtitles' : 'Close', () {
                if (_languages) {
                  _tvLanguages(false);
                } else {
                  _togglePanel(false);
                }
              }),
            ],
          ),
        ),
      ],
    );
  }

  String get _activeAudio {
    final track = _player.state.track.audio;
    if (track.id == 'no') return 'Off';
    if (track.language != null) return subtitleLanguageName(track.language!);
    return track.title?.trim().isNotEmpty == true ? track.title! : 'Automatic';
  }

  String get _activeSubtitle {
    final track = _selected ?? _player.state.track.subtitle;
    return track.id == 'no' || track.id == 'auto'
        ? 'Off'
        : subtitleLanguageName(track.language ?? 'und');
  }

  Widget _tracksPanel() => FocusScope(
    child: Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: Material(
        color: FlickTokens.surface1.withValues(alpha: .85),
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(FlickTokens.controlRadius),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(FlickTokens.railGap),
          child: _tracksPanelTv(),
        ),
      ),
    ),
  );
}

/// A ±10 s bar button. media_kit fades its middle bar out while buffering, and
/// mpv buffers briefly after every seek, so the button stays tappable then: a
/// second press a second after the first must still count (found on the
/// phone). It leaves TalkBack alone while it can't be seen. It listens itself:
/// media_kit never rebuilds its bars.
class _SeekButton extends StatelessWidget {
  const _SeekButton(this.player, {required this.back, required this.onPressed});

  final PlayerEngine player;
  final bool back;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: player.stream.buffering,
    initialData: player.state.buffering,
    builder: (_, buffering) {
      return ExcludeSemantics(
        excluding: buffering.data ?? false,
        child: HoverIcon(
          child: IconButton(  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
            tooltip: back ? 'Back 10 seconds' : 'Forward 10 seconds',
            onPressed: onPressed,
            iconSize: 28,
            color: FlickTokens.textPrimary,
            constraints: const BoxConstraints(
              minWidth: FlickTokens.minTouchTarget,
              minHeight: FlickTokens.minTouchTarget,
            ),
            icon: Icon(back ? Icons.replay_10 : Icons.forward_10),
          ),
        ),
      );
    },
  );
}

/// How far the buffer runs ahead of the playhead.
class _BufferAhead extends StatelessWidget {
  const _BufferAhead(this.player);
  final PlayerEngine player;

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
    stream: player.stream.buffer,
    builder: (_, _) {
      final ahead = player.state.buffer - player.state.position;
      final s = ahead.isNegative ? Duration.zero : ahead;
      return Text.rich(
        TextSpan(
          style: const TextStyle(
            color: FlickTokens.textSecondary,
            fontSize: 12,
          ),
          children: [
            const TextSpan(text: 'Buffered '),
            TextSpan(
              text:
                  '${s.inMinutes}:${(s.inSeconds % 60).toString().padLeft(2, '0')}',
              style: monoStyle.copyWith(
                color: FlickTokens.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Back target, title block (with buffer readout) and the subtitles entry over a soft scrim.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    this.subtitle,
    required this.buffer,
    this.subtitles,
    this.screen,
  });
  final String title;
  final String? subtitle;
  final Widget buffer;
  final Widget? subtitles;
  final Widget? screen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              FlickTokens.background.withValues(alpha: 0.7),
              FlickTokens.background.withValues(alpha: 0),
            ],
          ),
        ),
        child: Row(
          children: [
            const SizedBox(width: 4),
            SizedBox.square(
              dimension: 48,
              child: BackButton(
                color: FlickTokens.textPrimary,
                style: IconButton.styleFrom(minimumSize: const Size.square(48)),  // stock:allow media_kit bar (out of scope, design/stock-brief.md)
              ),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: subtitle == null ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleSmall?.copyWith(
                      color: FlickTokens.textPrimary,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.labelMedium?.copyWith(
                        color: FlickTokens.textSecondary,
                      ),
                    ),
                  buffer,
                ],
              ),
            ),
            ?subtitles,
            ?screen,
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}
