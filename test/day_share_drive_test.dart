import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/album/data/drive_auth.dart';
import 'package:real_world_exploration/features/album/data/drive_client.dart';
import 'package:real_world_exploration/features/journal/application/day_share_drive.dart';

class _Auth implements DriveAuth {
  _Auth({this.connected = true});
  bool connected;
  @override
  Future<String?> token({bool interactive = false}) async =>
      connected ? 'token' : null;
  @override
  Future<void> invalidate(String token) async {}
  @override
  Future<void> disconnect() async {}
}

class _Store implements DriveShareStore {
  DriveShareJob? job;
  @override
  Future<DriveShareJob?> load() async => job;
  @override
  Future<void> save(DriveShareJob j) async => job = j;
  @override
  Future<void> clear() async => job = null;
}

/// Drive in memory: keeps what each upload session received.
class _Drive extends DriveClient {
  _Drive() : super(Dio(), () async => 'token');

  final folders = <String>[];
  final shared = <String>[];
  final sessions = <String, ({String name, int total, BytesBuilder got})>{};
  final files = <String, Uint8List>{};
  int partsSent = 0;

  /// Fail (as if offline) when this many parts have been sent.
  int? failAfterParts;

  @override
  Future<String> createFolder(String name) async {
    folders.add(name);
    return 'folder1';
  }

  @override
  Future<void> shareByLink(String fileId) async => shared.add(fileId);

  @override
  Future<String> startResumable({
    required String folderId,
    required String name,
    required String mimeType,
    required int size,
  }) async {
    final url = 'session${sessions.length}';
    sessions[url] = (name: name, total: size, got: BytesBuilder());
    return url;
  }

  @override
  Future<String?> sendPart({
    required String sessionUrl,
    required Stream<List<int>> data,
    required int from,
    required int length,
    required int total,
    void Function(int received)? onDone,
    void Function(int sent)? onProgress,
    CancelToken? cancel,
  }) async {
    final s = sessions[sessionUrl]!;
    if (length > 0) {
      if (failAfterParts != null && partsSent >= failAfterParts!) {
        throw const DriveOfflineException();
      }
      partsSent++;
      expect(from, s.got.length, reason: 'parts arrive in order');
      await for (final chunk in data) {
        s.got.add(chunk);
      }
    }
    if (s.got.length >= total) {
      final id = 'file:${s.name}';
      files[id] = s.got.toBytes();
      return id;
    }
    onDone?.call(s.got.length);
    return null;
  }
}

void main() {
  final video = Uint8List.fromList(List.generate(10, (i) => i));
  final voice = Uint8List.fromList(List.generate(5, (i) => 100 + i));
  final disk = {'/m/video.mp4': video, '/m/voice.m4a': voice};

  DriveShareJob job() => const DriveShareJob(
    dayTitle: 'Fri 11 Dec 2026',
    message: 'Hi',
    files: [
      DriveShareFile(
        path: '/m/video.mp4',
        name: 'video.mp4',
        mimeType: 'video/mp4',
        bytes: 10,
      ),
      DriveShareFile(
        path: '/m/voice.m4a',
        name: 'voice.m4a',
        mimeType: 'audio/mp4',
        bytes: 5,
      ),
    ],
  );

  DriveDayUploader uploader(_Drive drive, _Store store, {_Auth? auth}) =>
      DriveDayUploader(
        auth: auth ?? _Auth(),
        driveFor: (_) => drive,
        store: store,
        chunkBytes: 4,
        readAll: (path) async => disk[path]!,
        readRange: (path, from, to) =>
            Stream.value(disk[path]!.sublist(from, to)),
      );

  test('one shared folder with the details and every file, in pieces', () async {
    final drive = _Drive();
    final store = _Store();
    final done = await uploader(drive, store).run(job: job());

    expect(drive.folders, ['Tabi · Fri 11 Dec 2026']);
    expect(drive.shared, ['folder1'], reason: 'anyone with the link');
    expect(drive.files['file:video.mp4'], video);
    expect(drive.files['file:voice.m4a'], voice);
    expect(drive.files['file:Trip details.txt'], isNotNull);
    expect(done!.finished, isTrue);
    expect(done.link, 'https://drive.google.com/drive/folders/folder1');
    expect(store.job!.finished, isTrue);
  });

  test('a dropped connection resumes without sending finished files', () async {
    final drive = _Drive()..failAfterParts = 2; // details + 4 bytes of video
    final store = _Store();
    final up = uploader(drive, store);
    final first = await up.run(job: job());
    expect(first!.finished, isFalse);
    expect(up.last!.error, contains('Resume'));
    expect(store.job!.files.first.session, isNotNull);

    drive.failAfterParts = null;
    final sentBefore = drive.partsSent;
    final second = await up.run(); // Resume: carries on from the saved job
    expect(second!.finished, isTrue);
    expect(drive.files['file:video.mp4'], video);
    expect(drive.folders, hasLength(1), reason: 'same folder');
    // 6 bytes of video left (2 parts of 4) + voice (2 parts).
    expect(drive.partsSent - sentBefore, 4);
  });

  test('Drive not connected: asks to connect, nothing sent', () async {
    final drive = _Drive();
    final up = uploader(drive, _Store(), auth: _Auth(connected: false));
    await up.run(job: job());
    expect(up.last!.needsDrive, isTrue);
    expect(drive.folders, isEmpty);
  });

  test('saved jobs survive the app closing (JSON round trip)', () {
    final j = job().copyWith(folderId: 'f', detailsDone: true);
    final back = DriveShareJob.fromJson(j.toJson());
    expect(back.folderId, 'f');
    expect(back.files.map((f) => f.name), ['video.mp4', 'voice.m4a']);
    expect(back.totalBytes, 15);
  });

  test('Drive tells how much it has: "bytes=0-1048575"', () {
    expect(DriveClient.receivedBytes('bytes=0-1048575'), 1048576);
    expect(DriveClient.receivedBytes(null), 0);
  });
}
