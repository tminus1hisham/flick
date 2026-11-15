import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flick/downloads.dart';
import 'package:flick/offline_subtitles.dart';
import 'package:flick/torrent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine implements TorrentEngine {
  final priorities = <(bool, List<int>)>[];
  var nativeReads = 0;
  @override
  Future<void> setPlaybackPriority(bool active, List<int> ids) async => priorities.add((active, ids));
  @override
  Future<Map<String, Object?>> downloadEnvironment() async { nativeReads++; return {'allowed': true}; }
  @override
  Future<List<KeptTorrent>> resumeKept() async { nativeReads++; return []; }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Subtitles extends OfflineSubtitles {
  @override
  Future<void> remove(String id) async {}
}

class _Database implements Database {
  final rows = <TaskRecord>[];
  @override
  Stream<TaskRecord> get updates => const Stream.empty();
  @override
  Future<List<TaskRecord>> allRecords({String? group}) async => List.of(rows);
  void status(String id, TaskStatus status) {
    final i = rows.indexWhere((r) => r.taskId == id);
    final old = rows[i];
    rows[i] = TaskRecord(old.task, status, old.progress, old.expectedFileSize);
  }
  @override
  Future<void> deleteRecordWithId(String id) async => rows.removeWhere((r) => r.taskId == id);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Downloader implements FileDownloader {
  @override
  final _Database database = _Database();
  final calls = <String>[];
  final configs = <dynamic>[];
  final nonresumable = <String>{};
  bool pauseOK = true, resumeOK = true;
  Completer<bool>? pauseResult;
  @override
  Future<List<(String, String)>> configure({dynamic globalConfig, dynamic androidConfig,
      dynamic iOSConfig, dynamic desktopConfig}) async {
    configs.add(globalConfig);
    return [(globalConfig.$1 as String, '')];
  }
  @override
  Future<void> start({bool doTrackTasks = true, bool markDownloadedComplete = true,
      bool doRescheduleKilledTasks = true, bool autoCleanDatabase = false}) async {}
  @override
  Future<bool> requireWiFi(RequireWiFi requirement, {dynamic rescheduleRunningTasks = true,
      dynamic alsoRestartUploads = false}) async => true;
  @override
  Future<bool> taskCanResume(Task task) async => !nonresumable.contains(task.taskId);
  @override
  Future<bool> pause(DownloadTask task) async {
    calls.add('pause ${task.taskId}');
    final ok = await (pauseResult?.future ?? Future.value(pauseOK));
    if (ok) database.status(task.taskId, TaskStatus.paused);
    return ok;
  }
  @override
  Future<bool> resume(DownloadTask task) async {
    calls.add('resume ${task.taskId}');
    if (resumeOK) database.status(task.taskId, TaskStatus.enqueued);
    return resumeOK;
  }
  @override
  Future<bool> cancelTaskWithId(String id) async {
    calls.add('cancel $id');
    database.status(id, TaskStatus.canceled);
    return true;
  }
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #configureNotification) return this;
    return super.noSuchMethod(i);
  }
}

TaskRecord _row(String id, TaskStatus status) => TaskRecord(
  DownloadTask(taskId: id, url: 'https://video.test/$id', filename: '$id.mp4', allowPause: true), status, .4, 1000);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late _Engine engine;
  late _Downloader downloader;
  late Downloads manager;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('flick-priority');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), (_) async => root.path);
    engine = _Engine();
    downloader = _Downloader();
    manager = Downloads(engine: engine, downloader: downloader, subtitles: _Subtitles());
  });
  tearDown(() async {
    manager.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), null);
    await root.delete(recursive: true);
  });

  test('Windows applies torrent playback priority and reads storage without Android kept records', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await manager.init();
      await manager.beginPlayback(Object());
      expect(engine.priorities.map((p) => p.$1), [false, true]);
      expect(engine.priorities.every((p) => p.$2.isEmpty), isTrue);
      expect(engine.nativeReads, 1);
      expect(manager.torrentError, isFalse);
      expect(manager.environmentError, isNull);
    } finally { debugDefaultTargetPlatformOverride = null; }
  });

  test('iOS direct downloads hold for playback without the native torrent engine', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      downloader.database.rows.add(_row('auto', TaskStatus.running));
      await manager.init();
      await manager.beginPlayback(Object());
      expect(engine.priorities, isEmpty);
      expect(engine.nativeReads, 0);
      expect(manager.torrentError, isFalse);
      expect(manager.environmentError, isNull);
      expect(downloader.calls, ['pause auto']);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('overlapping playback protects its torrents, holds new work and resumes only owned tasks', () async {
    downloader.database.rows.addAll([_row('auto', TaskStatus.running), _row('manual', TaskStatus.paused),
      _row('no-ranges', TaskStatus.running)]);
    downloader.nonresumable.add('no-ranges');
    await manager.init();
    final a = Object(), b = Object();
    await manager.beginPlayback(a, torrentId: 7);
    await manager.beginPlayback(b, torrentId: 9);
    expect(engine.priorities.last.$1, isTrue);
    expect(engine.priorities.last.$2, [7, 9]);
    expect(downloader.calls, ['pause auto']);
    expect(downloader.configs.last, (Config.holdingQueue, (0, 1, null)));
    downloader.database.rows.add(_row('new', TaskStatus.enqueued));
    final updates = engine.priorities.length;
    await manager.refresh();
    expect(engine.priorities.length, updates, reason: 'Progress updates must not flood the native control executor');
    expect(manager.waitingForPlayback('new'), isTrue);
    expect(manager.waitingForPlayback('auto'), isTrue);
    await manager.endPlayback(a);
    expect(downloader.calls, ['pause auto']);
    await manager.endPlayback(b);
    expect(downloader.calls, ['pause auto', 'resume auto']);
    expect(downloader.configs.last, (Config.holdingQueue, (2, 1, null)));
    expect(engine.priorities.last.$1, isFalse);
    expect(engine.priorities.last.$2, isEmpty);
    expect((await SharedPreferences.getInstance()).getStringList('playbackPausedDownloads'), isEmpty);
  });

  test('manual pause takes ownership from automatic pause', () async {
    downloader.database.rows.add(_row('video', TaskStatus.running));
    await manager.init();
    final owner = Object();
    await manager.beginPlayback(owner);
    // The worker has paused, but its status update has not reached the row yet.
    await manager.pause(manager.records.single);
    await manager.endPlayback(owner);
    expect(downloader.calls, ['pause video']);
    expect(manager.waitingForPlayback('video'), isFalse);
  });

  test('failed pauses clear ownership and failed resumes remain recoverable', () async {
    downloader.database.rows.add(_row('video', TaskStatus.running));
    await manager.init();
    final owner = Object();
    downloader.pauseOK = false;
    await expectLater(manager.beginPlayback(owner), throwsStateError);
    expect(manager.waitingForPlayback('video'), isFalse);
    downloader.pauseOK = true;
    await manager.beginPlayback(owner);
    await manager.refresh();
    downloader.resumeOK = false;
    await expectLater(manager.endPlayback(owner), throwsStateError);
    expect(manager.waitingForPlayback('video'), isTrue);
    expect(manager.priorityError, isNotNull);
    downloader.resumeOK = true;
    await manager.refresh();
    expect(manager.waitingForPlayback('video'), isFalse);
    expect(manager.priorityError, isNull);
  });

  test('restart resumes journalled pauses, retaining unrelated manual pauses and forgetting deleted records', () async {
    SharedPreferences.setMockInitialValues({'playbackPausedDownloads': ['auto', 'deleted']});
    downloader.database.rows.addAll([_row('auto', TaskStatus.paused), _row('manual', TaskStatus.paused)]);
    await manager.init();
    expect(downloader.calls, ['resume auto']);
    expect((await SharedPreferences.getInstance()).getStringList('playbackPausedDownloads'), isEmpty);
  });

  test('Back while a pause is pending resumes the task after pause confirmation', () async {
    downloader.database.rows.add(_row('video', TaskStatus.running));
    await manager.init();
    final owner = Object();
    downloader.pauseResult = Completer();
    final beginning = manager.beginPlayback(owner);
    while (downloader.calls.isEmpty) { await Future<void>.delayed(Duration.zero); }
    final ending = manager.endPlayback(owner);
    downloader.pauseResult!.complete(true);
    await beginning;
    await ending;
    await manager.refresh();
    expect(downloader.calls, ['pause video', 'resume video']);
  });

  test('deleting an automatically paused task prevents automatic resume', () async {
    downloader.database.rows.add(_row('video', TaskStatus.running));
    await manager.init();
    final owner = Object();
    await manager.beginPlayback(owner);
    await manager.refresh();
    await manager.delete(manager.records.single);
    await manager.endPlayback(owner);
    expect(downloader.calls, ['pause video', 'cancel video']);
    expect(manager.records, isEmpty);
    expect((await SharedPreferences.getInstance()).getStringList('playbackPausedDownloads'), isEmpty);
  });

  test('notification resume while watching is paused again without adopting manual pauses', () async {
    downloader.database.rows.add(_row('video', TaskStatus.running));
    await manager.init();
    final owner = Object();
    await manager.beginPlayback(owner);
    await manager.refresh();
    downloader.database.status('video', TaskStatus.running); // external Resume action
    await manager.refresh();
    expect(downloader.calls, ['pause video', 'pause video']);
    await manager.refresh();
    await manager.pause(manager.records.single);
    await manager.resume(manager.records.single); // explicit Resume now waits for playback
    await manager.endPlayback(owner);
    expect(downloader.calls, ['pause video', 'pause video', 'resume video']);
  });
}
