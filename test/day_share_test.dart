import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/journal/data/share_intents.dart';
import 'package:real_world_exploration/features/journal/domain/calendar_month.dart';
import 'package:real_world_exploration/features/journal/domain/day_share.dart';
import 'package:real_world_exploration/features/journal/domain/jpeg_location.dart';
import 'package:real_world_exploration/features/memories/domain/memory_model.dart';
import 'package:real_world_exploration/features/tracking/domain/adventure_session.dart';

const _gb = 1024 * 1024 * 1024;

Memory _memory(String id, MemoryType type, String path, {int? seconds}) =>
    Memory(
      id: id,
      type: type,
      filePath: path,
      timestamp: DateTime(2026, 12, 11, 10, 42),
      durationSeconds: seconds,
    );

final _day = DateTime(2026, 12, 11);

final _activity = DayActivity(
  trips: [
    AdventureSession(
      id: 't1',
      title: 'Sukhna Lake walk',
      startedAt: DateTime(2026, 12, 11, 7, 5),
      endedAt: DateTime(2026, 12, 11, 9, 30),
      status: AdventureStatus.completed,
      trekMeters: 4200,
      journeyMeters: 12500,
      steps: 6100,
    ),
  ],
  memories: [
    _memory('p1', MemoryType.photo, '/m/a.jpg'),
    _memory('p2', MemoryType.photo, '/m/b.JPG'),
    _memory('v1', MemoryType.video, '/m/c.mp4', seconds: 95),
    _memory('n1', MemoryType.voiceNote, '/m/d.m4a', seconds: 12),
  ],
);

void main() {
  group('Share this day: what can be sent', () {
    final items = dayShareItems(
      _activity,
      sizeOf: (path) => path.endsWith('.mp4') ? 3 * _gb : 4 * 1024 * 1024,
    );

    test('trips first, then every photo, video and voice note', () {
      expect(items.map((i) => i.kind), [
        DayShareKind.trip,
        DayShareKind.photo,
        DayShareKind.photo,
        DayShareKind.video,
        DayShareKind.voiceNote,
      ]);
      expect(items.first.isFile, isFalse);
      expect(items[2].mimeType, 'image/jpeg');
      expect(items[3].mimeType, 'video/mp4');
      expect(items[4].mimeType, 'audio/mp4');
      expect(items[1].sendName, startsWith('Tabi 11 Dec 2026 10-42-00'));
      expect(items[1].sendName, endsWith('.jpg'));
    });

    test('counts, size and the message say what is going', () {
      expect(
        dayShareCounts(items),
        '1 trip · 2 photos · 1 video · 1 voice note',
      );
      expect(formatBytes(totalBytes(items)), '3.0 GB');
      expect(
        dayShareText(_day, items),
        'Fri 11 Dec 2026 · from Tabi\n'
        '• Sukhna Lake walk: 7:05 AM – 9:30 AM, walked 4.2 km, travelled '
        '12.5 km, 6100 steps\n'
        '2 photos · 1 video · 1 voice note',
      );
    });

    test('Telegram: a video over 2 GB is left out; parts of 100 files', () {
      final split = splitForSending(
        items,
        maxFileBytes: telegramMaxFileBytes,
      );
      expect(split.tooBig.map((i) => i.kind), [DayShareKind.video]);
      expect(split.parts.single.length, 3);

      final many = [
        for (var k = 0; k < 230; k++)
          DayShareItem(
            id: 'f$k',
            kind: DayShareKind.photo,
            label: '$k',
            path: '/m/$k.jpg',
            bytes: 10,
          ),
      ];
      expect(splitForSending(many).parts.map((p) => p.length), [100, 100, 30]);
    });

    test('Quick Share has no size limit', () {
      expect(splitForSending(items).tooBig, isEmpty);
    });

    test('one type for mixed files', () {
      expect(commonMimeType(['image/jpeg']), 'image/jpeg');
      expect(commonMimeType(['image/jpeg', 'image/png']), 'image/*');
      expect(commonMimeType(['image/jpeg', 'video/mp4']), '*/*');
    });

    test('sizes read like a person would say them', () {
      expect(formatBytes(800), '800 B');
      expect(formatBytes(820 * 1024), '820 KB');
      expect(formatBytes(1536 * 1024 * 1024), '1.5 GB');
      expect(formatBytes(40 * _gb), '40.0 GB');
    });
  });

  group('Photos without their location (no re-encoding)', () {
    test('empties the GPS block, drops XMP, keeps orientation and pixels', () {
      final jpeg = _jpegWithGps();
      final clean = withoutLocation(jpeg)!;
      expect(identical(clean, jpeg), isFalse);

      // XMP segment gone.
      expect(_indexOf(clean, 'http://ns.adobe.com/xap/1.0/'.codeUnits), -1);
      expect(_indexOf(jpeg, 'http://ns.adobe.com/xap/1.0/'.codeUnits), isNot(-1));
      // Latitude values (rational 32/1) zeroed.
      expect(_indexOf(clean, [32, 0, 0, 0, 1, 0, 0, 0]), -1);
      expect(_indexOf(jpeg, [32, 0, 0, 0, 1, 0, 0, 0]), isNot(-1));
      // "N" reference gone too.
      expect(_indexOf(clean, [0x4E, 0x00, 0x00, 0x00]), -1);
      // Orientation 6 still there (tag 0x0112, SHORT, 1, value 6).
      expect(
        _indexOf(clean, [0x12, 0x01, 3, 0, 1, 0, 0, 0, 6, 0]),
        isNot(-1),
      );
      // The image data after the scan header is untouched.
      expect(clean.sublist(clean.length - 6), jpeg.sublist(jpeg.length - 6));
    });

    test('a photo with no location comes back as it is', () {
      final plain = Uint8List.fromList([
        0xFF, 0xD8, 0xFF, 0xDA, 0, 2, 1, 2, 3, 0xFF, 0xD9, //
      ]);
      expect(identical(withoutLocation(plain), plain), isTrue);
    });

    test('not a JPEG: null (send the original)', () {
      expect(withoutLocation(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])), isNull);
    });
  });
}

int _indexOf(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var k = 0; k < needle.length; k++) {
      if (haystack[i + k] != needle[k]) continue outer;
    }
    return i;
  }
  return -1;
}

/// A tiny JPEG: EXIF (orientation 6, GPS 32°N) + an XMP block + scan data.
Uint8List _jpegWithGps() {
  final tiff = BytesBuilder();
  void u16(int v) => tiff.add([v & 0xFF, v >> 8]);
  void u32(int v) => tiff.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, v >> 24]);
  // Header: II, 42, IFD0 at 8.
  tiff.add([0x49, 0x49]);
  u16(42);
  u32(8);
  // IFD0 at 8: 2 entries.
  u16(2);
  u16(0x0112); u16(3); u32(1); u16(6); u16(0); // orientation
  u16(0x8825); u16(4); u32(1); u32(38); // GPS IFD at 38
  u32(0); // next IFD
  // GPS IFD at 38 (8 + 2 + 24 + 4 = 38): 2 entries.
  u16(2);
  u16(0x0001); u16(2); u32(2); tiff.add([0x4E, 0, 0, 0]); // "N"
  u16(0x0002); u16(5); u32(3); u32(68); // 3 rationals at 68
  u32(0);
  // 38 + 2 + 24 + 4 = 68: latitude 32/1, 0/1, 0/1.
  u32(32); u32(1); u32(0); u32(1); u32(0); u32(1);
  final exif = [0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff.takeBytes()];
  final xmp = [
    ...'http://ns.adobe.com/xap/1.0/'.codeUnits,
    0,
    ...'<x:xmpmeta exif:GPSLatitude="32,0N"/>'.codeUnits,
  ];
  List<int> segment(int marker, List<int> body) => [
    0xFF,
    marker,
    (body.length + 2) >> 8,
    (body.length + 2) & 0xFF,
    ...body,
  ];
  return Uint8List.fromList([
    0xFF, 0xD8, //
    ...segment(0xE1, exif),
    ...segment(0xE1, xmp),
    0xFF, 0xDA, 0, 2, 9, 8, 7, 6, 0xFF, 0xD9, //
  ]);
}
