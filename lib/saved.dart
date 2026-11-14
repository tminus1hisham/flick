import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addons.dart';
import 'history.dart';

/// Favourites and likes for Discover (addon) titles, kept on this device.
class Saved extends ChangeNotifier {
  late SharedPreferences _prefs;
  List<MetaPreview> favourites = [];
  List<MetaPreview> myList = [];
  Set<String> _likes = {};
  Future<void>? _likeWrite;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    favourites = _read('favourites');
    myList = _read('myList');
    _likes = {...?_prefs.getStringList('likesV2') ??
      _prefs.getStringList('likes')?.map((id) => jsonEncode([id]))};
    // A restore reloads this while screens are listening.
    notifyListeners();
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

  bool isFavourite(String id, {ContentScope? scope, String type = 'movie'}) =>
      favourites.any((f) => _same(f, id, scope, type));
  bool inMyList(MetaPreview p) => myList.any((f) => _same(f, p.id, p.scope, p.type));
  bool _same(MetaPreview f, String id, ContentScope? scope, String type) =>
      f.id == id && (canonicalVideoId(id) || f.type == type && videoScope(f.id, f.scope) == videoScope(id, scope));
  String _likeKey(String id, ContentScope? scope, String type) => jsonEncode(
    videoScope(id, scope) == null ? [id] : [type, id, scope!.provider, scope.titleId]);
  bool isLiked(String id, {ContentScope? scope, String type = 'movie'}) =>
      _likes.contains(_likeKey(id, scope, type));

  Future<void> toggleFavourite(MetaPreview p) => _toggle(p, 'favourites');
  Future<void> toggleMyList(MetaPreview p) => _toggle(p, 'myList');

  Future<void> _toggle(MetaPreview p, String key) async {
    final previous = key == 'myList' ? myList : favourites;
    final items = [...previous];
    if (items.any((f) => _same(f, p.id, p.scope, p.type))) {
      items.removeWhere((f) => _same(f, p.id, p.scope, p.type));
    } else {
      items.insert(0, p);
    }
    if (key == 'myList') { myList = items; } else { favourites = items; }
    notifyListeners();
    try {
      if (!await _prefs.setString(key, jsonEncode([
        for (final f in items)
          {'id': f.id, 'type': f.type, 'name': f.name, 'poster': f.poster, 'releaseInfo': f.releaseInfo,
            'scope': writeContentScope(f.scope)},
      ]))) { throw StateError('Could not save $key'); }
    } catch (_) {
      if (identical(key == 'myList' ? myList : favourites, items)) {
        if (key == 'myList') { myList = previous; } else { favourites = previous; }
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

  @protected
  Future<bool> persistLikes(List<String> value) => _prefs.setStringList('likesV2', value);
}
