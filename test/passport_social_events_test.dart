import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/explore/domain/city.dart';
import 'package:real_world_exploration/features/passport/domain/passport_check_in.dart';
import 'package:real_world_exploration/features/passport/domain/passport_event.dart';
import 'package:real_world_exploration/features/passport/domain/passport_spot.dart';
import 'package:real_world_exploration/features/passport/domain/passport_stamp.dart';
import 'package:real_world_exploration/features/passport/domain/shared_passport.dart';
import 'package:real_world_exploration/features/passport/domain/stamp_events.dart';
import 'package:real_world_exploration/features/passport/presentation/story_share_screen.dart';
import 'package:real_world_exploration/features/social/domain/footprint.dart';
import 'package:real_world_exploration/features/tracking/data/adventure_repository.dart';

City _city(String id, String name, double lat, double lng) => City(
  id: id,
  name: name,
  state: 'State of $name',
  latitude: lat,
  longitude: lng,
  blurb: '',
  imageUrl: '',
  category: 'spiritual',
);

final _varanasi = _city('varanasi', 'Varanasi', 25.3176, 82.9739);
final _agra = _city('agra', 'Agra', 27.1767, 78.0081);

const _key = 'secret-key-1';
final _assi = PassportSpot(
  id: 'varanasi-assi-ghat',
  cityId: 'varanasi',
  name: 'Assi Ghat',
  kind: 'ghat',
  latitude: 25.2887,
  longitude: 83.0066,
  checkInKeySha256: checkInKeyHash('varanasi-assi-ghat', _key),
);
const _dashashwamedh = PassportSpot(
  id: 'varanasi-dashashwamedh-ghat',
  cityId: 'varanasi',
  name: 'Dashashwamedh Ghat',
  kind: 'ghat',
  latitude: 25.3068,
  longitude: 83.0104,
);

final _devDeepawali = PassportEvent.fromJson({
  'id': 'varanasi-dev-deepawali',
  'cityId': 'varanasi',
  'name': 'Dev Deepawali',
  'kind': 'festival',
  'rarity': 'legendary',
  'windows': [
    {'from': '2026-11-24', 'to': '2026-11-24'},
  ],
});

final _catalog = PassportCatalog(
  spots: [_assi, _dashashwamedh],
  events: [_devDeepawali],
);

PlaceVisit _visit(String name, double lat, double lng, DateTime at) =>
    PlaceVisit(
      placeId: name,
      name: name,
      latitude: lat,
      longitude: lng,
      reachedAt: at,
      adventureId: 'trip-$name',
    );

void main() {
  group('event windows', () {
    test('fixed dates, by calendar day', () {
      final window = EventWindow.parse('2026-11-06', '2026-11-10')!;
      expect(window.recurring, isFalse);
      expect(window.contains(DateTime(2026, 11, 6, 0, 5)), isTrue);
      expect(window.contains(DateTime(2026, 11, 10, 23, 50)), isTrue);
      expect(window.contains(DateTime(2026, 11, 11)), isFalse);
      expect(window.contains(DateTime(2027, 11, 8)), isFalse);
      expect(window.label, '6–10 Nov 2026');
      final day = EventWindow.parse('2026-11-24', '2026-11-24')!;
      expect(day.label, '24 Nov 2026');
    });

    test('every year, also across New Year', () {
      final mahotsav = EventWindow.parse('02-18', '02-27')!;
      expect(mahotsav.contains(DateTime(2031, 2, 20)), isTrue);
      expect(mahotsav.contains(DateTime(2031, 3, 1)), isFalse);
      expect(mahotsav.label, '18–27 Feb every year');

      final snow = EventWindow.parse('12-15', '02-28')!;
      expect(snow.contains(DateTime(2026, 12, 20)), isTrue);
      expect(snow.contains(DateTime(2027, 1, 10)), isTrue);
      expect(snow.contains(DateTime(2027, 3, 10)), isFalse);
      expect(snow.label, '15 Dec – 28 Feb every year');
    });

    test('next start', () {
      final mahotsav = EventWindow.parse('02-18', '02-27')!;
      final december = DateTime(2026, 12, 8);
      expect(mahotsav.nextStart(december), DateTime(2027, 2, 18));
      final during = DateTime(2027, 2, 20);
      expect(mahotsav.nextStart(during), during);
      final past = EventWindow.parse('2026-11-24', '2026-11-24')!;
      expect(past.nextStart(DateTime(2026, 12, 8)), isNull);
      expect(_devDeepawali.nextWindow(DateTime(2026, 12, 8)), isNull);
    });

    test('bad windows are skipped', () {
      expect(EventWindow.parse('13-01', '13-05'), isNull);
      expect(EventWindow.parse('2026-01-01', '02-01'), isNull);
      expect(EventWindow.parse('soon', 'later'), isNull);
    });
  });

  group('event stamps', () {
    test('a visit while the event is on earns it once', () {
      final stamps = buildStamps(
        [
          _visit('Ghats', 25.3068, 83.0104, DateTime(2026, 11, 24, 18)),
          _visit('Again', 25.3068, 83.0104, DateTime(2026, 11, 24, 20)),
          _visit('Later', 25.3176, 82.9739, DateTime(2026, 11, 25)),
        ],
        [_varanasi],
        catalog: _catalog,
      );
      final varanasi = stamps.single;
      expect(varanasi.events, [_devDeepawali]);
      final earned = varanasi.eventStamps.single.earnedAt;
      expect(earned, DateTime(2026, 11, 24, 18));
      expect(varanasi.eventStampFor('varanasi-dev-deepawali'), isNotNull);

      final events = newStampEvents(stamps, {
        'city:varanasi',
        'spot:varanasi-dashashwamedh-ghat',
        'visa:varanasi:resident',
      });
      expect(events.single.kind, StampEventKind.event);
      expect(events.single.eventStamp!.event.name, 'Dev Deepawali');
    });

    test('not on the day, no stamp', () {
      final stamps = buildStamps(
        [_visit('Ghats', 25.3068, 83.0104, DateTime(2026, 11, 23))],
        [_varanasi],
        catalog: _catalog,
      );
      expect(stamps.single.eventStamps, isEmpty);
    });
  });

  group('check-in codes', () {
    test('parse', () {
      final code = parseCheckInCode(' tabi://checkin/varanasi-assi-ghat?k=abc');
      expect(code, (spotId: 'varanasi-assi-ghat', key: 'abc'));
      expect(parseCheckInCode('https://example.com/checkin/x?k=a'), isNull);
      expect(parseCheckInCode('tabi://checkin/x'), isNull);
      expect(parseCheckInCode('tabi://checkin/a/b?k=c'), isNull);
      expect(parseCheckInCode('not a url at all'), isNull);
    });

    test('NFC: the code inside URI and text records', () {
      const code = 'tabi://checkin/varanasi-assi-ghat?k=abc';
      // URI record: prefix byte 0 (no abbreviation), then the URI.
      final uri = Uint8List.fromList([0, ...utf8.encode(code)]);
      // Text record: status byte, "en", then the text.
      final text = Uint8List.fromList([2, ...utf8.encode('en$code')]);
      final hello = Uint8List.fromList(utf8.encode('hello'));
      expect(findCheckInCode([uri]), code);
      expect(findCheckInCode([hello, text]), code);
      expect(findCheckInCode([hello]), isNull);
    });

    test('verified: right spot, right key, close enough', () {
      const raw = 'tabi://checkin/varanasi-assi-ghat?k=$_key';
      const atAssi = LatLng(25.2889, 83.0064);
      final ok = evaluateCheckIn(raw, _catalog.spots, atAssi);
      expect(ok.ok, isTrue);
      expect(ok.spot, _assi);

      CheckInProblem? problem(String code, LatLng? here) =>
          evaluateCheckIn(code, _catalog.spots, here).problem;
      expect(problem('hello', atAssi), CheckInProblem.notTabiCode);
      expect(
        problem('tabi://checkin/nowhere?k=$_key', atAssi),
        CheckInProblem.unknownSpot,
      );
      expect(
        problem('tabi://checkin/varanasi-dashashwamedh-ghat?k=x', atAssi),
        CheckInProblem.notPartner,
      );
      expect(
        problem('tabi://checkin/varanasi-assi-ghat?k=guess', atAssi),
        CheckInProblem.wrongCode,
      );
      expect(problem(raw, null), CheckInProblem.noLocation);
      // ~1 km away.
      const kmAway = LatLng(25.2797, 83.0066);
      final far = evaluateCheckIn(raw, _catalog.spots, kmAway);
      expect(far.problem, CheckInProblem.tooFar);
      expect(far.meters, greaterThan(900));
    });

    test('a check-in stamps its spot and city, marked as verified', () {
      final stamps = buildStamps(
        [_visit('Assi', 25.2887, 83.0066, DateTime(2026, 1, 1))],
        [_varanasi],
        catalog: _catalog,
        checkIns: [
          SpotCheckIn(
            spotId: 'varanasi-assi-ghat',
            at: DateTime(2026, 1, 2),
            method: CheckInMethod.qr,
          ),
          SpotCheckIn(
            spotId: 'unknown-spot',
            at: DateTime(2026, 1, 2),
            method: CheckInMethod.nfc,
          ),
        ],
      );
      final seal = stamps.single.spotStamps.single;
      // Earned by GPS on the 1st, verified by QR on the 2nd.
      expect(seal.earnedAt, DateTime(2026, 1, 1));
      expect(seal.method, CheckInMethod.qr);
      expect(seal.method.mark, '✓ QR');
      expect(stamps.single.tripCount, 2);

      final only = buildStamps(
        const [],
        [_varanasi],
        catalog: _catalog,
        checkIns: [
          SpotCheckIn(
            spotId: 'varanasi-assi-ghat',
            at: DateTime(2026, 1, 2),
            method: CheckInMethod.nfc,
          ),
        ],
      );
      expect(only.single.city, _varanasi);
      expect(only.single.spotStamps.single.method, CheckInMethod.nfc);
    });

    test('check-ins survive a round trip; junk is skipped', () {
      final checkIn = SpotCheckIn(
        spotId: 'a',
        at: DateTime(2026, 5, 1, 9),
        method: CheckInMethod.nfc,
      );
      final json = jsonDecode(jsonEncode(checkIn.toJson()));
      final back = SpotCheckIn.fromJson(json)!;
      expect(back.spotId, 'a');
      expect(back.at, DateTime(2026, 5, 1, 9));
      expect(back.method, CheckInMethod.nfc);
      expect(SpotCheckIn.fromJson({'spotId': 3}), isNull);
      expect(SpotCheckIn.fromJson('x'), isNull);
    });
  });

  group('friends', () {
    final mine = buildStamps(
      [
        _visit('Ghats', 25.3068, 83.0104, DateTime(2026, 11, 24)),
        _visit('Taj', 27.1751, 78.0421, DateTime(2026, 12, 1)),
      ],
      [_varanasi, _agra],
      catalog: _catalog,
    );

    test('shared stamps round-trip through the footprint doc', () {
      final footprint = Footprint(
        uid: 'u1',
        displayName: 'Asha',
        visibility: FootprintVisibility.friends,
        updatedAt: DateTime(2026, 12, 8),
        stamps: [for (final stamp in mine) SharedStamp.of(stamp)],
      );
      final json = jsonEncode(footprint.toMap());
      final back = Footprint.fromMap(jsonDecode(json) as Map<String, Object?>);
      expect(back.stamps.map((s) => s.cityId), ['varanasi', 'agra']);

      final cities = [_varanasi, _agra];
      final rebuilt = stampsFromShared(back.stamps, cities, _catalog);
      expect(rebuilt.map((s) => s.city.name), ['Varanasi', 'Agra']);
      expect(rebuilt.first.spotStamps.single.spot, _dashashwamedh);
      expect(rebuilt.first.eventStamps.single.event, _devDeepawali);
      expect(rebuilt.last.serial, 2);
    });

    test('unknown cities and junk are left out', () {
      expect(SharedStamp.fromMap({'cityId': 'x'}), isNull);
      expect(SharedStamp.fromMap('junk'), isNull);
      final rebuilt = stampsFromShared(
        [
          SharedStamp(cityId: 'atlantis', earnedAt: DateTime(2026)),
          SharedStamp(cityId: 'agra', earnedAt: DateTime(2026, 2)),
          SharedStamp(cityId: 'agra', earnedAt: DateTime(2026, 3)),
        ],
        [_varanasi, _agra],
        _catalog,
      );
      expect(rebuilt.single.city, _agra);
      final junk = Footprint.fromMap({'uid': 'u', 'passport': 'nope'});
      expect(junk.stamps, isEmpty);
    });

    test('compare', () {
      final theirs = stampsFromShared(
        [SharedStamp(cityId: 'agra', earnedAt: DateTime(2026))],
        [_varanasi, _agra],
        _catalog,
      );
      final compare = comparePassports(mine, theirs);
      expect(compare.both, [_agra]);
      expect(compare.onlyMine, [_varanasi]);
      expect(compare.onlyTheirs, isEmpty);
      expect(compare.mySpots, 1);
      expect(compare.theirSpots, 0);
    });
  });

  testWidgets('story card is 9:16 and fits its content', (tester) async {
    final stamp = buildStamps(
      [_visit('Ghats', 25.3068, 83.0104, DateTime(2026, 11, 24))],
      [_varanasi],
      catalog: _catalog,
    ).single;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FittedBox(child: PassportStoryCard(stamp: stamp)),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(PassportStoryCard)), storyCardSize);
    expect(storyCardSize.width * storyPixelRatio, 1080);
    expect(storyCardSize.height * storyPixelRatio, 1920);
    expect(find.text('Varanasi'), findsOneWidget);
    expect(find.text('DEV DEEPAWALI'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
