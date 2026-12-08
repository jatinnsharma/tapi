import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/explore/domain/city.dart';
import 'package:real_world_exploration/features/passport/data/photo_location.dart';
import 'package:real_world_exploration/features/passport/domain/passport_backup.dart';
import 'package:real_world_exploration/features/passport/domain/passport_check_in.dart';
import 'package:real_world_exploration/features/passport/domain/passport_region.dart';
import 'package:real_world_exploration/features/passport/domain/passport_spot.dart';
import 'package:real_world_exploration/features/passport/domain/passport_stamp.dart';
import 'package:real_world_exploration/features/passport/domain/stamp_events.dart';
import 'package:real_world_exploration/features/tracking/data/adventure_repository.dart';

City _city(String id, String state, double lat, double lng) => City(
  id: id,
  name: id,
  state: state,
  latitude: lat,
  longitude: lng,
  blurb: '',
  imageUrl: '',
  category: 'heritage',
);

final _jaipur = _city('jaipur', 'Rajasthan', 26.9124, 75.7873);
final _udaipur = _city('udaipur', 'Rajasthan', 24.5854, 73.7125);
final _agra = _city('agra', 'Uttar Pradesh', 27.1767, 78.0081);
final _varanasi = _city('varanasi', 'Uttar Pradesh', 25.3176, 82.9739);
final _lucknow = _city('lucknow', 'Uttar Pradesh', 26.8467, 80.9462);
final _cities = [_jaipur, _udaipur, _agra, _varanasi, _lucknow];

// City Palace and Jantar Mantar in Jaipur: ~140 m apart, geofences overlap.
const _cityPalace = PassportSpot(
  id: 'jaipur-city-palace',
  cityId: 'jaipur',
  name: 'City Palace',
  kind: 'palace',
  latitude: 26.9258,
  longitude: 75.8237,
);
const _jantarMantar = PassportSpot(
  id: 'jaipur-jantar-mantar',
  cityId: 'jaipur',
  name: 'Jantar Mantar',
  kind: 'observatory',
  latitude: 26.9248,
  longitude: 75.8246,
  radiusM: 100,
);
const _catalog = PassportCatalog(spots: [_cityPalace, _jantarMantar]);

PlaceVisit _visit(
  String name,
  double lat,
  double lng,
  DateTime at, {
  String trip = 'trip-1',
  String? placeId,
}) => PlaceVisit(
  placeId: placeId ?? name,
  name: name,
  latitude: lat,
  longitude: lng,
  reachedAt: at,
  adventureId: trip,
);

void main() {
  group('regions (country → state → city)', () {
    test('progress per state, complete first', () {
      final stamps = buildStamps([
        _visit('a', 26.9124, 75.7873, DateTime(2026, 1, 1)),
        _visit('b', 24.5854, 73.7125, DateTime(2026, 1, 2)),
        _visit('c', 27.1767, 78.0081, DateTime(2026, 1, 3)),
      ], _cities);
      final regions = regionProgress(stamps, _cities);
      expect(regions.map((r) => r.state), ['Rajasthan', 'Uttar Pradesh']);
      expect(regions.first.complete, isTrue);
      expect(regions.first.label, '2 / 2');
      expect(regions.last.complete, isFalse);
      expect(regions.last.label, '1 / 3');
      expect(countryProgress(stamps, _cities), (stamped: 3, total: 5));
      expect(passportCountry, 'India');
    });

    test('a completed state is a stamp moment, once', () {
      final stamps = buildStamps([
        _visit('a', 26.9124, 75.7873, DateTime(2026, 1, 1)),
        _visit('b', 24.5854, 73.7125, DateTime(2026, 1, 2)),
      ], _cities);
      final regions = regionProgress(stamps, _cities);
      final events = newStampEvents(stamps, {
        'city:jaipur',
        'city:udaipur',
      }, regions: regions);
      expect(events.single.kind, StampEventKind.region);
      expect(events.single.region!.state, 'Rajasthan');
      final keys = allStampKeys(stamps, regions: regions);
      expect(keys, contains('region:Rajasthan'));
      expect(newStampEvents(stamps, keys, regions: regions), isEmpty);
    });

    test('a state missing from the catalog never completes', () {
      final odd = _city('x', 'Atlantis', 10, 70);
      final stamps = buildStamps([
        _visit('x', 10, 70, DateTime(2026)),
      ], [odd]);
      expect(regionProgress(stamps, const []).single.complete, isFalse);
    });
  });

  group('overlapping spots: which one?', () {
    // Between the two: ~60 m from Jantar Mantar, ~90 m from City Palace.
    const between = LatLng(26.92525, 75.82420);

    test('candidates, nearest first; a matching name settles it', () {
      final both = spotCandidates(between, 'Old city', _catalog.spots);
      expect(both, [_jantarMantar, _cityPalace]);
      expect(spotCandidates(between, 'City Palace', _catalog.spots), [
        _cityPalace,
      ]);
      expect(resolveSpot(between, 'Old city', _catalog.spots), _jantarMantar);
    });

    test('nearest counts and the city asks, until answered', () {
      final visits = [
        _visit('Old city', 26.92525, 75.82420, DateTime(2026, 1, 1)),
      ];
      final asked = buildStamps(visits, [_jaipur], catalog: _catalog).single;
      expect(asked.spotStamps.single.spot, _jantarMantar);
      final question = asked.spotQuestions.single;
      expect(question.visitKey, 'trip-1|Old city');
      expect(question.candidates, [_jantarMantar, _cityPalace]);

      final answered = buildStamps(
        visits,
        [_jaipur],
        catalog: _catalog,
        spotChoices: {'trip-1|Old city': 'jaipur-city-palace'},
      ).single;
      expect(answered.spotStamps.single.spot, _cityPalace);
      expect(answered.spotQuestions, isEmpty);
    });

    test('an answer for a spot that is not a candidate is ignored', () {
      final stamp = buildStamps(
        [_visit('Old city', 26.92525, 75.82420, DateTime(2026, 1, 1))],
        [_jaipur],
        catalog: _catalog,
        spotChoices: {'trip-1|Old city': 'agra-taj-mahal'},
      ).single;
      expect(stamp.spotStamps.single.spot, _jantarMantar);
      expect(stamp.spotQuestions, hasLength(1));
    });
  });

  group('photo with location metadata', () {
    test('EXIF degrees and dates', () {
      expect(exifDegrees([26, 55, 30.0], 'N'), closeTo(26.925, 1e-9));
      expect(exifDegrees([75, 49, 25.2], 'W'), closeTo(-75.823666, 1e-6));
      expect(exifDegrees([1, 2], 'N'), isNull);
      expect(exifDegrees(null, 'N'), isNull);
      expect(
        parseExifDateTime('2026:11:24 18:42:05'),
        DateTime(2026, 11, 24, 18, 42, 5),
      );
      expect(parseExifDateTime('0000:00:00 00:00:00'), isNull);
      expect(parseExifDateTime('yesterday'), isNull);
      expect(parseExifDateTime(null), isNull);
    });

    test('not a JPEG: unreadable', () {
      expect(readPhotoFix(Uint8List.fromList(utf8.encode('hello'))), isNull);
    });

    final now = DateTime(2026, 12, 8);
    CheckInResult check({
      bool readable = true,
      LatLng? at = const LatLng(26.9257, 75.8236),
      DateTime? takenAt,
    }) => evaluatePhotoCheckIn(
      readable: readable,
      at: at,
      takenAt: takenAt ?? DateTime(2026, 1, 14, 10),
      spots: _catalog.spots,
      now: now,
    );

    test('taken at a spot: that spot, nearest first', () {
      final ok = check();
      expect(ok.ok, isTrue);
      expect(ok.spot, _cityPalace);
    });

    test('what a photo can be missing', () {
      expect(check(readable: false).problem, CheckInProblem.photoUnreadable);
      expect(check(at: null).problem, CheckInProblem.photoNoLocation);
      expect(
        check(takenAt: DateTime(2026, 12, 20)).problem,
        CheckInProblem.photoFromFuture,
      );
      expect(
        check(at: const LatLng(28.6139, 77.2090)).problem,
        CheckInProblem.photoNotAtSpot,
      );
      final noDate = evaluatePhotoCheckIn(
        readable: true,
        at: const LatLng(26.9257, 75.8236),
        takenAt: null,
        spots: _catalog.spots,
        now: now,
      );
      expect(noDate.problem, CheckInProblem.photoNoDate);
    });

    test('a photo stamps a past visit; GPS later outranks it', () {
      final photo = SpotCheckIn(
        spotId: 'jaipur-city-palace',
        at: DateTime(2025, 1, 14),
        method: CheckInMethod.photo,
      );
      final onlyPhoto = buildStamps(
        const [],
        [_jaipur],
        catalog: _catalog,
        checkIns: [photo],
      ).single;
      expect(onlyPhoto.earnedAt, DateTime(2025, 1, 14));
      expect(onlyPhoto.spotStamps.single.method.mark, '✓ PHOTO');

      final thenGps = buildStamps(
        [_visit('City Palace', 26.9258, 75.8237, DateTime(2026, 2, 1))],
        [_jaipur],
        catalog: _catalog,
        checkIns: [photo],
      ).single;
      final seal = thenGps.spotStamps.single;
      expect(seal.earnedAt, DateTime(2025, 1, 14));
      expect(seal.method, CheckInMethod.gps);
    });
  });

  group('backup', () {
    final qr = SpotCheckIn(
      spotId: 'a',
      at: DateTime(2026, 3, 1, 9),
      method: CheckInMethod.qr,
    );
    final photoSameDay = SpotCheckIn(
      spotId: 'a',
      at: DateTime(2026, 3, 1, 18),
      method: CheckInMethod.photo,
    );
    final other = SpotCheckIn(
      spotId: 'b',
      at: DateTime(2026, 4, 1),
      method: CheckInMethod.nfc,
    );

    test('round trip, and junk is dropped', () {
      final backup = PassportBackup(
        checkIns: [qr, other],
        spotChoices: const {'trip|place': 'a'},
        number: 'T1234567',
        issuedOn: DateTime(2026, 12, 8),
        seenKeys: const {'city:jaipur'},
      );
      final json = jsonDecode(jsonEncode(backup.toMap()));
      final back = PassportBackup.fromMap(json as Map<String, Object?>);
      expect(back.checkIns.map((c) => c.spotId), ['a', 'b']);
      expect(back.spotChoices, {'trip|place': 'a'});
      expect(back.number, 'T1234567');
      expect(back.issuedOn, DateTime(2026, 12, 8));
      expect(back.seenKeys, {'city:jaipur'});

      final junk = PassportBackup.fromMap({
        'checkIns': ['x', 3],
        'spotChoices': 'no',
        'number': 7,
        'seenKeys': null,
      });
      expect(junk.checkIns, isEmpty);
      expect(junk.spotChoices, isEmpty);
      expect(junk.number, isNull);
      expect(junk.seenKeys, isNull);
    });

    test('a new phone gets everything back; the original number stays', () {
      final remote = PassportBackup(
        checkIns: [photoSameDay, other],
        spotChoices: const {'k1': 'a', 'k2': 'b'},
        number: 'T1111111',
        issuedOn: DateTime(2026, 1, 1),
        seenKeys: const {'city:jaipur'},
      );
      final phone = PassportBackup(
        checkIns: [qr],
        spotChoices: const {'k2': 'c'},
        number: 'T2222222',
        issuedOn: DateTime(2026, 12, 8),
      );
      final merged = phone.mergedWith(remote);
      // One per spot per day, the stronger proof kept.
      expect(merged.checkIns.map((c) => (c.spotId, c.method)), [
        ('a', CheckInMethod.qr),
        ('b', CheckInMethod.nfc),
      ]);
      expect(merged.spotChoices, {'k1': 'a', 'k2': 'c'});
      expect(merged.number, 'T1111111');
      expect(merged.issuedOn, DateTime(2026, 1, 1));
      expect(merged.seenKeys, {'city:jaipur'});

      final fresh = phone.mergedWith(const PassportBackup());
      expect(fresh.number, 'T2222222');
      expect(fresh.seenKeys, isNull);
    });
  });
}
