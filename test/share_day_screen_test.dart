import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/album/data/drive_auth.dart';
import 'package:real_world_exploration/features/album/data/drive_client.dart';
import 'package:real_world_exploration/features/journal/application/day_share_drive.dart';
import 'package:real_world_exploration/features/journal/data/share_intents.dart';
import 'package:real_world_exploration/features/journal/domain/calendar_month.dart';
import 'package:real_world_exploration/features/journal/presentation/share_day_screen.dart';
import 'package:real_world_exploration/features/memories/domain/memory_model.dart';
import 'package:real_world_exploration/features/tracking/domain/adventure_session.dart';

class _Intents implements ShareIntents {
  _Intents({this.telegram});
  final String? telegram;
  final sent = <({List<String> paths, String mime, String? package})>[];

  @override
  Future<String?> installed(List<String> packages) async => telegram;

  @override
  Future<void> send({
    required List<String> paths,
    required String mimeType,
    String? text,
    String? package,
    String title = 'Share',
  }) async => sent.add((paths: paths, mime: mimeType, package: package));
}

class _NoDrive implements DriveAuth {
  @override
  Future<String?> token({bool interactive = false}) async => null;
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

const _gb = 1024 * 1024 * 1024;

void main() {
  late Directory dir;
  late String photoA;
  late String photoB;
  late String bigVideo;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('share_day');
    photoA = '${dir.path}/a.jpg';
    photoB = '${dir.path}/b.jpg';
    bigVideo = '${dir.path}/c.mp4';
    for (final f in [photoA, photoB, bigVideo]) {
      File(f).writeAsStringSync('x');
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  DayActivity activity() => DayActivity(
    trips: [
      AdventureSession(
        id: 't1',
        title: 'Sukhna Lake walk',
        startedAt: DateTime(2026, 12, 11, 7),
        endedAt: DateTime(2026, 12, 11, 9),
        status: AdventureStatus.completed,
        trekMeters: 4200,
      ),
    ],
    memories: [
      for (final (id, type, path) in [
        ('a', MemoryType.photo, photoA),
        ('b', MemoryType.photo, photoB),
        ('c', MemoryType.video, bigVideo),
        ('gone', MemoryType.video, '${dir.path}/missing.mp4'),
      ])
        Memory(
          id: id,
          type: type,
          filePath: path,
          timestamp: DateTime(2026, 12, 11, 8),
        ),
    ],
  );

  Future<_Intents> pump(
    WidgetTester tester, {
    String? telegram,
    TargetPlatform? platform,
  }) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final intents = _Intents(telegram: telegram);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shareIntentsProvider.overrideWithValue(intents),
          driveDayUploaderProvider.overrideWithValue(
            DriveDayUploader(
              auth: _NoDrive(),
              driveFor: (t) => DriveClient(Dio(), t),
              store: _Store(),
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: platform),
          home: ShareDayScreen(
            day: DateTime(2026, 12, 11),
            activity: activity(),
            tempDir: () async => dir,
            // The video is 3 GB; the missing one is 0.
            sizeOf: (path) => path == bigVideo
                ? 3 * _gb
                : File(path).existsSync()
                ? 1024 * 1024
                : 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return intents;
  }

  String summary(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('share-day-summary'))).data!;

  testWidgets('everything on the phone is picked to start with', (
    tester,
  ) async {
    await pump(tester, telegram: 'org.telegram.messenger');
    expect(summary(tester), '1 trip · 2 photos · 1 video · 3.0 GB');
    expect(find.text('Not on phone'), findsOneWidget);
    expect(find.text('Google Drive link'), findsOneWidget);
    expect(find.text('Quick Share or AirDrop (nearby)'), findsOneWidget);
    expect(find.text('Telegram'), findsOneWidget);
  });

  testWidgets('tap to leave something out', (tester) async {
    await pump(tester);
    await tester.tap(
      find
          .byWidgetPredicate(
            (w) =>
                w is Semantics &&
                (w.properties.label ?? '').startsWith('Photo') &&
                (w.properties.label ?? '').endsWith('picked'),
          )
          .first,
    );
    await tester.pump();
    expect(summary(tester), '1 trip · 1 photo · 1 video · 3.0 GB');
    await tester.tap(find.text('Sukhna Lake walk'));
    await tester.pump();
    expect(summary(tester), '1 photo · 1 video · 3.0 GB');
    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(summary(tester), 'Nothing picked');
  });

  testWidgets('Telegram gets the files as they are, minus the 3 GB video', (
    tester,
  ) async {
    final intents = await pump(tester, telegram: 'org.telegram.messenger');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('share-day-telegram')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(intents.sent, hasLength(1));
    expect(intents.sent.single.package, 'org.telegram.messenger');
    expect(intents.sent.single.paths, [photoA, photoB]);
    expect(intents.sent.single.mime, 'image/jpeg');
    expect(find.textContaining('too big for Telegram'), findsOneWidget);
  });

  testWidgets('Quick Share: the share menu, with every file', (tester) async {
    final intents = await pump(tester);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('share-day-nearby')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(intents.sent.single.package, isNull);
    expect(intents.sent.single.paths, [photoA, photoB, bigVideo]);
    expect(intents.sent.single.mime, '*/*');
  });

  testWidgets('no Telegram on the phone: says so', (tester) async {
    await pump(tester);
    expect(
      find.text('Telegram isn\'t installed on this phone.'),
      findsOneWidget,
    );
  });

  testWidgets('iPhone: AirDrop, and Telegram through the share sheet', (
    tester,
  ) async {
    final intents = await pump(tester, platform: TargetPlatform.iOS);
    expect(find.text('AirDrop (nearby)'), findsOneWidget);
    expect(find.textContaining('Pick Telegram in the menu'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('share-day-telegram')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(intents.sent.single.package, isNull);
    expect(intents.sent.single.paths, [photoA, photoB]);
  });

  testWidgets('Drive not connected: asks to connect', (tester) async {
    await pump(tester);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('share-day-drive')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('Connect Google Drive to send a link.'), findsOneWidget);
    expect(find.text('Connect Drive'), findsOneWidget);
  });
}
