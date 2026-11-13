import 'dart:io';

import 'package:flick/kit/cached_image.dart';
import 'package:flick/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory dir;
  final originalClient = CachedImage.client, originalDirectory = CachedImage.directory, originalMax = CachedImage.maxBytes;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('flick-images');
    CachedImage.directory = () async => dir;
  });
  tearDown(() async {
    CachedImage.client = originalClient;
    CachedImage.directory = originalDirectory;
    CachedImage.maxBytes = originalMax;
    await dir.delete(recursive: true);
  });

  test('artwork is downloaded once, then read from disk, also with the network gone', () async {
    var calls = 0;
    CachedImage.client = MockClient((r) async {
      calls++;
      return http.Response.bytes([1, 2, 3], 200);
    });
    expect(await CachedImage.bytes('https://images.example/a.jpg'), [1, 2, 3]);
    expect(await CachedImage.bytes('https://images.example/a.jpg'), [1, 2, 3]);
    expect(calls, 1);

    CachedImage.client = MockClient((r) async => throw const SocketException('offline'));
    expect(await CachedImage.bytes('https://images.example/a.jpg'), [1, 2, 3]);
    await expectLater(CachedImage.bytes('https://images.example/b.jpg'), throwsA(isA<SocketException>()));
  });

  test('a failed download is reported and nothing is kept', () async {
    CachedImage.client = MockClient((r) async => http.Response('', 404));
    await expectLater(CachedImage.bytes('https://images.example/a.jpg'), throwsA(isA<http.ClientException>()));
    expect(Directory('${dir.path}/images').existsSync() ? Directory('${dir.path}/images').listSync() : [], isEmpty);
  });

  test('past the size limit the oldest downloads go first', () async {
    final images = Directory('${dir.path}/images')..createSync();
    for (final (i, name) in ['old', 'mid', 'new'].indexed) {
      File('${images.path}/$name')
        ..writeAsBytesSync(List.filled(100, 0))
        ..setLastModifiedSync(DateTime(2026, 11, 1 + i));
    }
    CachedImage.maxBytes = 250;
    await CachedImage.prune(images);
    expect(images.listSync().map((f) => f.uri.pathSegments.last).toSet(), {'mid', 'new'});
  });

  testWidgets('NetImage loads through the disk cache', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: NetImage('https://images.example/a.jpg')));
    expect(tester.widget<Image>(find.byType(Image)).image, const CachedImage('https://images.example/a.jpg'));
  });
}
