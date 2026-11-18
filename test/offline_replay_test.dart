import 'dart:io';

import 'package:flick/downloads.dart';
import 'package:flick/playback.dart';
import 'package:flick/state.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'completion_test.dart' show film;
import 'restart_test.dart' show episode, show;
import 'package:flick/screens/replay.dart' show titlePlayback;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Downloads before;
  late Directory directory;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    before = app.downloads;
    app.downloads = Downloads();
    directory = await Directory.systemTemp.createTemp('flick-replay-');
  });
  tearDown(() async { app.downloads = before; await directory.delete(recursive: true); });

  test('matching completed local download is reused; a missing file is never returned', () async {
    final file = await File('${directory.path}/film.mp4').writeAsString('fixture');
    final p = titlePlayback(film);
    final download = Download(hash: 'fixture', magnet: 'magnet:fixture', file: 0, playback: p,
      path: file.path, state: DownloadState.done);
    app.downloads.items.add(download);
    final local = await localReplay(p);
    expect(local?.path, file.path);
    expect(local?.id, download.taskId);
    await file.delete();
    expect(await localReplay(p), isNull);
  });

  test('saved episodes form an offline picker without mixing shows or custom owners', () {
    final meta = show([episode(1), episode(2)]);
    final current = episodePlayback(meta, meta.videos.first);
    final next = episodePlayback(meta, meta.videos.last);
    app.downloads.items.add(Download(hash: 'episode', magnet: 'magnet:fixture', file: 1,
      playback: next, state: DownloadState.done));
    final known = downloadedSeriesMeta(current)!;
    expect(known.id, meta.id);
    expect(known.videos.map((v) => v.id), ['tt1:1:1', 'tt1:1:2']);
    expect(downloadedSeriesMeta(titlePlayback(film)), isNull);
  });
}
