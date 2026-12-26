import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/ui/cached_photo.dart';

void main() {
  late HttpServer server;
  late Directory folder;
  late int asked;
  late int status;
  final picture = Uint8List.fromList(List.generate(2000, (i) => i % 251));

  String link(String name) => 'http://127.0.0.1:${server.port}/$name.jpg';
  PhotoStore store() => PhotoStore(folder: () async => folder);

  setUp(() async {
    asked = 0;
    status = HttpStatus.ok;
    folder = Directory.systemTemp.createTempSync('tabi_photos');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      asked++;
      request.response.statusCode = status;
      if (status == HttpStatus.ok) request.response.add(picture);
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a file for a moment.
    }
  });

  const soon = Duration(seconds: 5);

  test('a photo is fetched once and then read from the phone', () async {
    final first = store();
    expect(await first.read(link('a')).timeout(soon), picture);
    expect(await first.read(link('a')).timeout(soon), picture);
    // The next run of the app too.
    expect(await store().read(link('a')).timeout(soon), picture);
    expect(asked, 1);
  });

  test('shows with no internet once it was seen', () async {
    final url = link('a');
    await store().read(url).timeout(soon);
    await server.close(force: true);
    expect(await store().read(url).timeout(soon), picture);
  });

  test('two cards with the same photo ask for it once', () async {
    final photos = store();
    final both = await Future.wait([
      photos.read(link('a')),
      photos.read(link('a')),
    ]).timeout(soon);
    expect(both, [picture, picture]);
    expect(asked, 1);
  });

  test('a failed photo is an error, and is tried again next time', () async {
    final photos = store();
    status = HttpStatus.tooManyRequests;
    await expectLater(
      photos.read(link('a')).timeout(soon),
      throwsA(isA<HttpException>()),
    );
    status = HttpStatus.ok;
    expect(await photos.read(link('a')).timeout(soon), picture);
  });

  test('works without a cache folder: the photo still shows', () async {
    final photos = PhotoStore(
      folder: () async => throw const FileSystemException('none'),
    );
    expect(await photos.read(link('a')).timeout(soon), picture);
  });

  test('each link has its own short file name', () {
    final a = PhotoStore.fileNameFor(link('a'));
    expect(a, isNot(PhotoStore.fileNameFor(link('b'))));
    expect(a, matches(RegExp(r'^[0-9a-f]+-\d+\.img$')));
  });

  test('a Wikimedia picture is asked for at another width', () {
    const wide = 'https://x.org/thumb/e/ed/Tomb.jpg/960px-Tomb.jpg';
    expect(
      photoAtWidth(wide, 500),
      'https://x.org/thumb/e/ed/Tomb.jpg/500px-Tomb.jpg',
    );
    expect(photoAtWidth('https://x.org/a.jpg', 500), 'https://x.org/a.jpg');
  });
}
