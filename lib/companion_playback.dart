import 'dart:async';
import 'package:flutter/widgets.dart';

import 'companion.dart';
import 'playback.dart';
import 'state.dart';

final companionPlayback = CompanionPlayback();

bool companionTitle(Map<String, dynamic> value) {
  final id = value['videoId'], type = value['type'], position = value['position'];
  return id is String && position is int && position >= 0 && position <= 604800000 &&
      (type == 'movie' && RegExp(r'^tt\d{5,12}$').hasMatch(id) ||
       type == 'series' && RegExp(r'^tt\d{5,12}:\d{1,3}:\d{1,4}$').hasMatch(id));
}

/// One active player, owned by its route; a late dispose must not detach the next episode.
class CompanionPlayback {
  Object? _owner;
  Map<String, dynamic> Function()? _read;
  Future<Map<String, dynamic>> Function(Map<String, dynamic>)? _command;
  Timer? _timer;
  Companion? _service;
  bool _starting = false;
  String? session;
  Future<Map<String, dynamic>> Function(Map<String, dynamic>)? onStart;
  Map<String, dynamic> get snapshot => {'session': session, ...?_read?.call()};

  void attach(Object owner, Map<String, dynamic> Function() read,
      Future<Map<String, dynamic>> Function(Map<String, dynamic>) command) {
    _timer?.cancel();
    _timer = null;
    _service?.removeListener(_receivingChanged);
    _service = companion;
    _owner = owner; _read = read; _command = command;
    _starting = false;
    session = '${DateTime.now().microsecondsSinceEpoch}';
    _service!.addListener(_receivingChanged);
    _receivingChanged();
    publish();
  }

  void _receivingChanged() {
    if (_service?.enabled == true && _timer == null) {
      publish();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => publish());
    } else if (_service?.enabled != true) { _timer?.cancel(); _timer = null; }
  }

  void publish() => companion.publish(snapshot);
  void detach(Object owner) {
    if (_owner != owner) return;
    _service?.removeListener(_receivingChanged); _service = null;
    _timer?.cancel(); _timer = null; _owner = null; _read = null; _command = null; session = null;
    publish();
  }

  Future<Map<String, dynamic>> handle(Map<String, dynamic> message) async {
    if (message['session'] != session) throw const CompanionException('Playback changed. Try again.');
    if (message['action'] == 'start') {
      if (onStart == null) throw const CompanionException('Playback is unavailable.');
      if (_starting) throw const CompanionException('A title is already opening on this screen.');
      _starting = true;
      try { return await onStart!(message); }
      catch (_) { _starting = false; rethrow; }
    }
    if (_command == null) throw const CompanionException('Nothing is playing on this screen.');
    return _command!(message);
  }

  void cancelStart() { _starting = false; }
}

/// Resolve on the receiver before replacing playback, using only its own configured sources.
Future<Map<String, dynamic>> startCompanionPlayback(Map<String, dynamic> message, GlobalKey<NavigatorState> navigator) async {
  final args = Map<String, dynamic>.from(message['args'] as Map);
  if (!companionTitle(args)) throw const CompanionException('Only Stremio movies and episodes can be sent to this screen.');
  final host = companionPlayback;
  if (host.session != null && args['replace'] != true) throw const CompanionException('Confirm replacing the current video first.');
  final videoId = args['videoId'] as String, type = args['type'] as String;
  addons.warmStreams(type, videoId);
  final meta = await addons.meta(type, videoId.split(':').first).timeout(const Duration(seconds: 18),
    onTimeout: () => throw const CompanionException('Title details took too long. Try again.'));
  Playback playback;
  if (type == 'movie') {
    playback = (scope: null, title: meta.name, subtitle: null, logo: meta.logo, poster: meta.poster,
      type: type, videoId: videoId, season: null, episode: null, meta: meta);
  } else {
    final video = meta.videos.where((v) => v.id == videoId).firstOrNull;
    if (video == null) throw const CompanionException('This episode is unavailable on this screen.');
    playback = episodePlayback(meta, video);
  }
  if (addons.autoSources(type, videoId).isEmpty) throw const CompanionException('Set up a playable source on this screen first.');
  // A local remote/keyboard action may have changed the player while metadata was loading.
  if (message['session'] != host.session) throw const CompanionException('Playback changed. Try again.');
  final authorized = message['_authorized'];
  if (authorized is bool Function() && !authorized()) throw const CompanionException('The controlling phone disconnected.');
  if (host.session != null) await host.handle({'session': host.session, 'action': 'stop', 'args': {}});
  if (authorized is bool Function() && !authorized()) throw const CompanionException('The controlling phone disconnected.');
  final context = navigator.currentState?.overlay?.context;
  if (context == null || !context.mounted) throw const CompanionException('The screen is not ready.');
  final request = message['request'] as String;
  unawaited(play(context, null, playback, start: Duration(milliseconds: args['position']), companionRequest: request)
    .catchError((Object _) { host.cancelStart(); companion.publish({'session': host.session, 'error': 'The title could not start on this screen.'}); }));
  return {'request': request};
}
