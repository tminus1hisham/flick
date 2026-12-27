import 'package:flick/addons.dart';
import 'package:flick/screens/title.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Addons extends Addons {
  @override
  Future<Meta> meta(String type, String id) async => (id: id, type: type, name: 'Film',
    poster: null, background: null, logo: null, description: null, scope: null, releaseInfo: null,
    runtime: null, imdbRating: null, credits: null, genres: <String>[], trailers: <Trailer>[], videos: <Video>[]);
  @override
  List<Addon> streamSources(String type, String videoId) => [];
}

void main() {
  testWidgets('failed like and unlike saves show feedback and retry from the title action', (tester) async {
    var fail = true;
    final stored = <String, Object>{};
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return stored;
      if (call.method == 'setStringList') {
        if (fail) return false;
        final args = call.arguments as Map;
        stored[args['key'] as String] = args['value'] as Object;
        return true;
      }
      throw PlatformException(code: 'unexpected', message: call.method);
    });
    final original = addons;
    addTearDown(() {
      addons = original;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
    addons = _Addons();
    await saved.load();
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const film = (id: 'tt123', type: 'movie', name: 'Film', poster: null, scope: null, releaseInfo: null);
    await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: const TitleScreen(film)));
    await tester.pumpAndSettle();
    for (final liked in [false, true]) {
      final action = liked ? 'Unlike title' : 'Like title';
      fail = true;
      await tester.tap(find.bySemanticsLabel(action)); await tester.pumpAndSettle();
      expect(saved.isLiked(film.id), liked);
      expect(find.text('Could not save. Try the action again.'), findsOneWidget);
      expect(find.bySemanticsLabel(action), findsOneWidget);
      fail = false;
      await tester.tap(find.bySemanticsLabel(action)); await tester.pumpAndSettle();
      expect(saved.isLiked(film.id), !liked);
      expect(find.text('Could not save. Try the action again.'), findsNothing);
    }
    expect(stored['flutter.likesV2'], isEmpty);
    expect(tester.takeException(), isNull);
  });
}
