import 'package:flick/kit/focus.dart';
import 'package:flick/screens/picture_fit.dart';
import 'package:flick/screens/player_tools.dart';
import 'package:flick/screens/upnext.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A real store behind the channel: a write can fail, and a reload then returns what was truly saved.
class _Store {
  _Store(WidgetTester tester, [Object? videoFit]) : values = {'flutter.videoFit': ?videoFit} {
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return values;
      if (fail) return false;
      final args = call.arguments as Map;
      if (call.method == 'remove') {
        values.remove(args['key']);
      } else {
        values[args['key'] as String] = args['value'] as Object;
      }
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  }
  final Map<String, Object> values;
  bool fail = false;
}

Future<void> _load() async {
  SharedPreferences.resetStatic();
  await settings.load();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('portrait toolbar wraps and retains every action at ${scale}x text', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: flickTheme(), home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Center(child: SizedBox(width: 296, height: 128, child: Row(children: [
          Expanded(child: PortraitPlayerToolbar(children: [
            const Text('00:59 / 01:30'),
            TextButton(onPressed: () {}, child: const Text('1.00×')),
            for (var i = 0; i < 8; i++)
              IconButton(tooltip: 'Action $i', constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () {}, icon: const Icon(Icons.play_arrow)),
            NextEpisodeButton(onPressed: () {}),
          ])),
        ])))),
      )));
      expect(tester.takeException(), isNull);
      final first = tester.getTopLeft(find.byTooltip('Action 0'));
      final last = tester.getTopLeft(find.byTooltip('Action 7'));
      expect(last.dy, greaterThan(first.dy));
      await tester.ensureVisible(find.byTooltip('Action 7'));
      await tester.tap(find.byTooltip('Action 7'));
      expect(tester.takeException(), isNull);
    });
  }
  for (final tv in [false, true]) {
    testWidgets('playback options persist autoplay and skipping (${tv ? 'TV' : 'phone'})', (tester) async {
      _Store(tester);
      await _load();
      device.tv = tv;
      addTearDown(() => device.tv = false);
      var changes = 0;
      await tester.pumpWidget(MaterialApp(theme: flickTheme(tv: tv), home: Scaffold(
        body: PlayerToolsPanel(rows: [PlaybackOptions(onChanged: () => changes++)]))));
      await tester.tap(find.text('Autoplay next episode'));
      await tester.pumpAndSettle();
      expect(settings.autoplayNext, isFalse);
      await tester.tap(find.text('Auto-skip intros and recaps'));
      await tester.pumpAndSettle();
      expect(settings.autoSkip, isTrue);
      await tester.tap(find.text('Skip intro button'));
      await tester.pumpAndSettle();
      expect(settings.skipSegments, isFalse);
      expect(find.text('Auto-skip intros and recaps'), findsNothing);
      expect(changes, 3);
      await settings.load();
      expect(settings.autoplayNext, isFalse);
      expect(settings.autoSkip, isTrue);
      expect(settings.skipSegments, isFalse);
    });
  }
  group('Settings.videoFit', () {
    testWidgets('is Fit until a choice is saved', (tester) async {
      _Store(tester);
      await _load();
      expect(settings.videoFit, BoxFit.contain);
    });

    for (final fit in [BoxFit.contain, BoxFit.cover, BoxFit.fill]) {
      testWidgets('${fit.name} persists and reloads', (tester) async {
        final store = _Store(tester);
        await _load();
        await settings.saveVideoFit(fit);
        expect(store.values['flutter.videoFit'], fit.name);
        await _load();
        expect(settings.videoFit, fit);
      });
    }

    for (final bad in <Object>['zoom', '', 'scaleDown', 5, true]) {
      testWidgets('a bad saved value ($bad) reads as Fit', (tester) async {
        _Store(tester, bad);
        await _load();
        expect(settings.videoFit, BoxFit.contain);
      });
    }

    testWidgets('a failed save throws and reads back the saved choice', (tester) async {
      final store = _Store(tester, 'cover');
      await _load();
      store.fail = true;
      await expectLater(settings.saveVideoFit(BoxFit.fill), throwsStateError);
      await settings.restoreSaved();
      expect(settings.videoFit, BoxFit.cover);
    });
  });

  group('Settings.maxQuality', () {
    testWidgets('is automatic until a choice is saved', (tester) async {
      _Store(tester);
      await _load();
      expect(settings.maxQuality, isNull);
    });

    testWidgets('a choice persists and reloads, and Automatic clears it', (tester) async {
      final store = _Store(tester);
      await _load();
      await settings.saveMaxQuality('720p');
      expect(store.values['flutter.maxQuality'], '720p');
      await _load();
      expect(settings.maxQuality, '720p');
      await settings.saveMaxQuality(null);
      expect(store.values.containsKey('flutter.maxQuality'), isFalse);
      await _load();
      expect(settings.maxQuality, isNull);
    });

    for (final bad in <Object>['4K', '1080', '', 720, true]) {
      testWidgets('a bad saved value ($bad) reads as automatic', (tester) async {
        _Store(tester).values['flutter.maxQuality'] = bad;
        await _load();
        expect(settings.maxQuality, isNull);
      });
    }

    testWidgets('a failed save throws and reads back the saved choice', (tester) async {
      final store = _Store(tester)..values['flutter.maxQuality'] = '480p';
      await _load();
      store.fail = true;
      await expectLater(settings.saveMaxQuality('1080p'), throwsStateError);
      await expectLater(settings.saveMaxQuality(null), throwsStateError);
      await settings.restoreSaved();
      expect(settings.maxQuality, '480p');
    });
  });

  group('choosing a picture fit', () {
    late ValueNotifier<BoxFit> picture;
    late List<bool> saves;

    Future<void> pumpRow(WidgetTester tester) async {
      await _load();
      picture = ValueNotifier(settings.videoFit);
      addTearDown(picture.dispose);
      saves = [];
      await tester.pumpWidget(MaterialApp(
        theme: flickTheme(tv: device.tv),
        shortcuts: device.tv ? tvShortcuts : null,
        home: Scaffold(body: PictureFitRow(picture: picture, onChanged: (fit) async => saves.add(await choosePictureFit(picture, fit)))),
      ));
    }

    testWidgets('a choice changes the picture, marks the row and saves', (tester) async {
      final handle = tester.ensureSemantics();
      final store = _Store(tester);
      await pumpRow(tester);
      expect(tester.getSemantics(find.text('Fit')), isSemantics(label: 'Fit', isButton: true, isSelected: true, isEnabled: true, hasTapAction: true));
      await tester.tap(find.text('Stretch'));
      await tester.pumpAndSettle();
      expect(picture.value, BoxFit.fill);
      expect(tester.getSemantics(find.text('Stretch')), isSemantics(label: 'Stretch', isButton: true, isSelected: true, isEnabled: true, hasTapAction: true));
      expect(saves, [true]);
      expect(store.values['flutter.videoFit'], 'fill');
      handle.dispose();
    });

    testWidgets('a failed save keeps the picture, reports it and leaves the saved choice alone', (tester) async {
      final store = _Store(tester, 'cover')..fail = true;
      await pumpRow(tester);
      expect(picture.value, BoxFit.cover);
      await tester.tap(find.text('Stretch'));
      await tester.pumpAndSettle();
      expect(picture.value, BoxFit.fill);
      expect(saves, [false]);
      expect(settings.videoFit, BoxFit.cover);
      expect(store.values['flutter.videoFit'], 'cover');
    });

    testWidgets('the current choice saves nothing', (tester) async {
      _Store(tester, 'cover');
      await pumpRow(tester);
      await tester.tap(find.text('Fill'));
      await tester.pumpAndSettle();
      expect(saves, isEmpty);
    });

    // Focus.of finds a node inside the frame, so the choice is read from where the primary focus sits.
    // With nothing focused the primary focus is the route's scope, whose rect holds every choice.
    bool focused(WidgetTester tester, String choice) {
      final node = FocusManager.instance.primaryFocus!;
      return node is! FocusScopeNode && node.rect.contains(tester.getCenter(find.text(choice)));
    }

    testWidgets('on TV the remote starts on the current choice', (tester) async {
      device.tv = true;
      addTearDown(() => device.tv = false);
      _Store(tester, 'cover');
      await pumpRow(tester);
      await tester.pump();
      expect(focused(tester, 'Fill'), isTrue);
    });

    testWidgets('the D-pad moves along the choices and Select chooses, keeping focus', (tester) async {
      device.tv = true;
      addTearDown(() => device.tv = false);
      _Store(tester);
      await pumpRow(tester);
      await tester.pump();
      expect(focused(tester, 'Fit'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focused(tester, 'Fill'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(picture.value, BoxFit.cover);
      expect(saves, [true]);
      expect(focused(tester, 'Fill'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focused(tester, 'Stretch'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(focused(tester, 'Fit'), isTrue);
    });
  });
}
