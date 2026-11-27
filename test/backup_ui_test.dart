import 'dart:convert';

import 'package:flick/addons.dart';
import 'package:flick/backup.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/notice.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/screens/backup.dart';
import 'package:flick/screens/backup_sheet.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('flick/backup');
const _secret = 'https://torrentio.example/realdebrid=SECRETKEY';

/// The system picker: [open] is what the person picks, null for a cancel; [error] makes it fail.
class _Picker {
  _Picker(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      if (error != null) throw PlatformException(code: error!);
      if (call.method == 'save') {
        written = (call.arguments as Map)['text'] as String;
        return cancel ? null : (call.arguments as Map)['name'];
      }
      return open == null ? null : Uint8List.fromList(utf8.encode(open!));
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
  }
  final calls = <String>[];
  String? open, written, error;
  bool cancel = false;
}

String _backup(Map<String, Object> data) =>
    jsonEncode({'app': 'flick', 'version': 1, 'created': '2026-11-06T09:30:00.000Z', 'data': data});

Map<String, Object?> _source() => {'url': '$_secret/manifest.json', 'scopeId': 'local-1',
  'manifest': {'id': 'mine', 'name': 'My Torrentio', 'resources': <Object>[]}};

Future<void> _pump(WidgetTester tester, Map<String, Object> stored) async {
  SharedPreferences.setMockInitialValues(stored);
  SharedPreferences.resetStatic();
  await tester.runAsync(() async {
    await settings.load();
    addons = Addons();
    await addons.load();
    await saved.load();
    await history.load();
    await movieQueue.load();
  });
  await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: device.tv), shortcuts: device.tv ? tvShortcuts : null,
    home: Scaffold(body: ListView(children: [BackupRows(now: () => DateTime(2026, 11, 7))]))));
}

/// A tap that starts platform work, which then finishes outside the fake clock.
Future<void> _press(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

Finder _button(String label) => find.widgetWithText(FlickButton, label);

void main() {
  testWidgets('with no added sources, Back up goes straight to the picker and names the file', (tester) async {
    final picker = _Picker(tester);
    await _pump(tester, {'autoplayNext': false});
    await _press(tester, _button('Back up'));
    expect(find.byType(BackupSourcesSheet), findsNothing);
    expect(picker.calls, ['save']);
    expect(find.text('Saved flick-backup-2026-11-07.json'), findsOneWidget);
    expect((jsonDecode(picker.written!) as Map)['data'], {'autoplayNext': false});
  });

  testWidgets('a cancelled picker changes and says nothing', (tester) async {
    final picker = _Picker(tester)..cancel = true;
    await _pump(tester, {});
    await _press(tester, _button('Back up'));
    expect(find.textContaining('Saved'), findsNothing);
    expect(find.byType(FlickNotice), findsNothing);
    expect(find.text('My List, sources, history and settings.'), findsOneWidget);
    expect(picker.calls, ['save']);
  });

  testWidgets('with added sources it asks first, and Leave out keeps their links out of the file', (tester) async {
    final picker = _Picker(tester);
    await _pump(tester, {'addons': jsonEncode([_source()])});
    await tester.tap(_button('Back up'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Include your added sources?', findRichText: true), findsOneWidget);
    expect(find.bySemanticsLabel('My Torrentio, link with its key hidden'), findsOneWidget);
    expect(find.text('torrentio.example/•••••'), findsOneWidget);
    expect(find.textContaining('SECRETKEY'), findsNothing);
    expect(picker.calls, isEmpty);
    await _press(tester, find.text('Leave out'));
    expect(picker.written, isNot(contains('SECRETKEY')));
    expect((jsonDecode(picker.written!) as Map)['sourcesLeftOut'], true);
    expect(find.text('Saved flick-backup-2026-11-07.json, without your added sources'), findsOneWidget);
  });

  testWidgets('dismissing the question backs up nothing, and Include puts the sources in', (tester) async {
    final picker = _Picker(tester);
    await _pump(tester, {'addons': jsonEncode([_source()])});
    await tester.tap(_button('Back up'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.textContaining('Include your added sources?', findRichText: true), findsNothing);
    expect(picker.calls, isEmpty);
    await tester.tap(_button('Back up'));
    await tester.pumpAndSettle();
    await _press(tester, find.text('Include'));
    expect(picker.written, contains('SECRETKEY'));
  });

  testWidgets('restore shows what the file holds, restores on Restore, and Undo puts it back', (tester) async {
    final picker = _Picker(tester)..open = _backup({
      'myList': jsonEncode([{'id': 'tt1', 'type': 'movie', 'name': 'Restored film'}]),
      'autoplayNext': false,
    });
    await _pump(tester, {'myList': jsonEncode([{'id': 'tt2', 'type': 'movie', 'name': 'Here before'}])});
    await _press(tester, _button('Restore'));
    expect(find.textContaining('Restore this backup?', findRichText: true), findsOneWidget);
    expect(find.bySemanticsLabel('My List, 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Made 6 Nov 2026'), findsOneWidget);
    expect(saved.myList.single.name, 'Here before');

    await _press(tester, find.widgetWithText(FlickButton, 'Restore').last);
    expect(saved.myList.single.name, 'Restored film');
    expect(settings.autoplayNext, isFalse);
    expect(find.text('Restored the 6 Nov backup'), findsOneWidget);

    await _press(tester, _button('Undo'));
    expect(saved.myList.single.name, 'Here before');
    expect(settings.autoplayNext, isTrue);
    expect(find.text('Put back what was here before'), findsOneWidget);
    expect(_button('Restore'), findsOneWidget);
    expect(picker.calls, ['open']);
  });

  testWidgets('Cancel in the sheet changes nothing', (tester) async {
    _Picker(tester).open = _backup({'myList': '[]'});
    await _pump(tester, {'myList': jsonEncode([{'id': 'tt2', 'type': 'movie', 'name': 'Here before'}])});
    await _press(tester, _button('Restore'));
    await tester.tap(find.widgetWithText(FlickButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(saved.myList.single.name, 'Here before');
    expect(find.textContaining('Restored'), findsNothing);
  });

  testWidgets('a wrong file explains itself, and Restore picks again without a second Retry', (tester) async {
    final picker = _Picker(tester)..open = '{"hello": 1}';
    await _pump(tester, {});
    await _press(tester, _button('Restore'));
    expect(find.text("That isn't a Flick backup."), findsOneWidget);
    expect(find.byType(BackupSheet), findsNothing);
    expect(_button('Retry'), findsNothing);
    picker.open = jsonEncode({'app': 'flick', 'version': 99, 'data': <String, Object>{}});
    await _press(tester, _button('Restore'));
    expect(find.text('This backup is from a newer version of Flick. Update Flick, then try again.'), findsOneWidget);
    expect(picker.calls, ['open', 'open']);
  });

  testWidgets('no picker says so, with nothing to retry', (tester) async {
    _Picker(tester).error = 'noHandler';
    await _pump(tester, {});
    await _press(tester, _button('Back up'));
    expect(find.text("This TV has no file picker, so it can't save or open backup files."), findsOneWidget);
    expect(_button('Retry'), findsNothing);
  });

  testWidgets('the restore sheet fits a 360x640 phone at 1.3x text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() { tester.view.reset(); tester.platformDispatcher.clearTextScaleFactorTestValue(); });
    await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: false), home: Scaffold(body: BackupSheet(onRestore: () {},
      summary: BackupSummary(created: DateTime(2026, 11, 6), myList: 120, favourites: 14, likes: 33, history: 100, queue: 6,
        sources: const ['A source with a long name', 'Another long-named source', 'Third'])))));
    expect(find.bySemanticsLabel('Continue Watching, 100'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Pinned: both actions are on screen without scrolling, however long the facts run.
    for (final action in [find.widgetWithText(FlickButton, 'Restore').last, find.widgetWithText(FlickButton, 'Cancel')]) {
      final box = tester.getRect(action);
      expect(box.bottom, lessThanOrEqualTo(640), reason: '$action');
      expect(box.height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('on TV the restore sheet starts on Restore and the sources question on Leave out', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    device.tv = true;
    addTearDown(() { tester.view.reset(); device.tv = false; });
    Future<String?> focused(Widget sheet) async {
      await tester.pumpWidget(MaterialApp(key: UniqueKey(), theme: flickTheme(tv: true), shortcuts: tvShortcuts, home: Scaffold(body: sheet)));
      await tester.pumpAndSettle();
      return FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<FlickButton>()?.label;
    }
    expect(await focused(BackupSheet(onRestore: () {}, summary: const BackupSummary())), 'Restore');
    expect(await focused(const BackupSourcesSheet(sources: [('Mine', 'https://mine.example')])), 'Leave out');
  });
}
