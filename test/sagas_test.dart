import 'package:flick/sagas.dart';
import 'package:flick/suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every entry is a canonical IMDb title in exactly one saga', () {
    final seen = <String>{};
    for (final saga in sagas) {
      expect(saga.release.length, greaterThan(1), reason: saga.name);
      for (final e in saga.release) {
        expect(e.id, matches(RegExp(r'^tt\d+$')), reason: e.name);
        expect(['movie', 'series'], contains(e.type), reason: e.name);
        expect(e.year, matches(RegExp(r'^\d{4}$')), reason: e.name);
        expect(seen.add(e.id), isTrue, reason: '${e.id} is in two sagas');
      }
    }
  });

  test('a story order is a permutation of its release order', () {
    for (final saga in sagas.where((s) => s.story != null)) {
      expect(saga.story!.toSet(), saga.release.map((e) => e.id).toSet(), reason: saga.name);
      expect(saga.story!.length, saga.release.length, reason: saga.name);
    }
  });

  test('sagaFor finds films and series, and nothing for unknown or episode IDs', () {
    expect(sagaFor('tt0458339')!.name, 'Marvel Cinematic Universe'); // Captain America: The First Avenger
    expect(sagaFor('tt9140560')!.name, 'Marvel Cinematic Universe'); // WandaVision
    expect(sagaFor('tt8111088')!.name, 'Star Wars'); // The Mandalorian
    expect(sagaFor('tt0000001'), isNull);
    expect(sagaFor('tt9140560:1:1'), isNull);
    expect(sagaFor('kitsu:1'), isNull);
  });

  test('story order starts the MCU with Captain America; release order with Iron Man', () {
    final mcu = sagaFor('tt0371746')!;
    expect(mcu.ordered(story: false).first.name, 'Iron Man');
    expect(mcu.ordered(story: true).first.name, 'Captain America: The First Avenger');
    final xmen = sagaFor('tt0120903')!;
    expect(xmen.ordered(story: true), same(xmen.release), reason: 'no published story order');
  });

  test('completion successors are unchanged by the display registry', () {
    expect(nextStoryId('tt2250912'), 'tt6320628');
    expect(nextStoryId('tt0458339'), isNull);
  });
}
