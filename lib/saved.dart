import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addons.dart';
import 'history.dart';

/// My List and likes for Discover (addon) titles, kept on this device.
class Saved extends ChangeNotifier {
  late SharedPreferences _prefs;
  List<MetaPreview> myList = [];
  Set<String> _likes = {};
  Future<void>? _likeWrite;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    myList = _read('myList');
    await _mergeFavourites();
    _likes = {...?_prefs.getStringList('likesV2') ??
      _prefs.getStringList('likes')?.map((id) => jsonEncode([id]))};
    // A restore reloads this while screens are listening.
    notifyListeners();
  }

  /// Favourites were a second saved list until December 2026; an older install or backup still brings them. Saving
  /// My List forgets them, so a failed save keeps both and the next launch tries again.
  Future<void> _mergeFavourites() async {
    if (!_prefs.containsKey('favourites')) return;
    final merged = [...myList];
    for (final f in _read('favourites')) {
      if (!merged.any((m) => _same(m, f.id, f.scope, f.type))) merged.add(f);
    }
    myList = merged;
    try {
      await _saveMyList(merged);
    } catch (_) { /* Both lists stay on disk. */ }
  }

  List<MetaPreview> _read(String key) {
    final result = <MetaPreview>[];
    try {
      for (final value in jsonDecode(_prefs.getString(key) ?? '[]') as List) {
        try {
          final j = value as Map;
          result.add(
        (
          id: j['id'] as String,
          type: j['type'] as String,
          name: j['name'] as String,
          poster: j['poster'] as String?,
          scope: readContentScope(j['scope']), releaseInfo: j['releaseInfo'] as String?,
        ));
        } catch (_) { /* Keep other saved titles when one entry is damaged. */ }
      }
    } catch (_) { /* A damaged collection must not prevent startup. */ }
    return result;
  }

  bool inMyList(MetaPreview p) => myList.any((f) => _same(f, p.id, p.scope, p.type));
  bool _same(MetaPreview f, String id, ContentScope? scope, String type) =>
      f.id == id && (canonicalVideoId(id) || f.type == type && videoScope(f.id, f.scope) == videoScope(id, scope));
  String _likeKey(String id, ContentScope? scope, String type) => jsonEncode(
    videoScope(id, scope) == null ? [id] : [type, id, scope!.provider, scope.titleId]);
  bool isLiked(String id, {ContentScope? scope, String type = 'movie'}) =>
      _likes.contains(_likeKey(id, scope, type));

  /// Newest first. An id the catalogs share carries neither a type nor an owner.
  List<({String id, String? type, ContentScope? scope})> get likesLatestFirst => [
    for (final key in _likes.toList().reversed)
      ?_like(key),
  ];

  static ({String id, String? type, ContentScope? scope})? _like(String key) {
    try {
      return switch (jsonDecode(key)) {
        [final String id] => (id: id, type: null, scope: null),
        [final String type, final String id, final String provider, final String titleId] =>
          (id: id, type: type, scope: (provider: provider, titleId: titleId)),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  Future<void> toggleMyList(MetaPreview p) async {
    final previous = myList;
    final items = [...previous];
    if (items.any((f) => _same(f, p.id, p.scope, p.type))) {
      items.removeWhere((f) => _same(f, p.id, p.scope, p.type));
    } else {
      items.insert(0, p);
    }
    myList = items;
    notifyListeners();
    try {
      if (!await _saveMyList(items)) throw StateError('Could not save My List');
    } catch (_) {
      if (identical(myList, items)) {
        myList = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> toggleLike(String id, {ContentScope? scope, String type = 'movie'}) {
    final key = _likeKey(id, scope, type);
    // Commit each change after saving so a failed write cannot leak into a later toggle.
    final write = (_likeWrite ?? Future<void>.value()).then((_) async {
      final next = {..._likes};
      if (!next.remove(key)) next.add(key);
      if (!await persistLikes([...next])) throw StateError('Could not save likes');
      _likes = next;
      notifyListeners();
    });
    final settled = write.then<void>((_) {}, onError: (Object _, StackTrace stack) {});
    _likeWrite = settled;
    settled.then((_) { if (identical(_likeWrite, settled)) _likeWrite = null; });
    return write;
  }

  Future<bool> _saveMyList(List<MetaPreview> items) async {
    if (!await persistMyList(items)) return false;
    if (_prefs.containsKey('favourites')) await _prefs.remove('favourites');
    return true;
  }

  @protected
  Future<bool> persistMyList(List<MetaPreview> items) => _prefs.setString('myList', jsonEncode([
    for (final f in items)
      {'id': f.id, 'type': f.type, 'name': f.name, 'poster': f.poster, 'releaseInfo': f.releaseInfo,
        'scope': writeContentScope(f.scope)},
  ]));

  @protected
  Future<bool> persistLikes(List<String> value) => _prefs.setStringList('likesV2', value);
}
