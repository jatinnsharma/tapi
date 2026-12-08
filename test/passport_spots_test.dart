import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/explore/domain/city.dart';
import 'package:real_world_exploration/features/passport/data/passport_catalog_repository.dart';
import 'package:real_world_exploration/features/passport/domain/passport_spot.dart';
import 'package:real_world_exploration/features/passport/domain/passport_stamp.dart';
import 'package:real_world_exploration/features/passport/domain/stamp_events.dart';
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
final _kinnaur = _city('kinnaur', 'Kinnaur', 31.5385, 78.2562);

PassportSpot _spot(
  String id,
  double lat,
  double lng, {
  String city = 'varanasi',
  double radius = 150,
  List<String> aliases = const [],
}) => PassportSpot(
  id: id,
  cityId: city,
  name: id,
  kind: 'ghat',
  latitude: lat,
  longitude: lng,
  radiusM: radius,
  aliases: aliases,
);

final _dashashwamedh = _spot('Dashashwamedh Ghat', 25.3068, 83.0104);
final _manikarnika = _spot('Manikarnika Ghat', 25.3108, 83.0138);
final _assi = _spot('Assi Ghat', 25.2887, 83.0066, aliases: ['Assi']);
final _nako = _spot('Nako Lake', 31.8800, 78.6280, city: 'kinnaur');

final _catalog = PassportCatalog(
  spots: [_dashashwamedh, _manikarnika, _assi, _nako],
  cityRarity: const {'kinnaur': StampRarity.rare},
);

PlaceVisit _visit(
  String name,
  double lat,
  double lng,
  DateTime at, {
  String trip = 'trip-1',
}) => PlaceVisit(
  placeId: name,
  name: name,
  latitude: lat,
  longitude: lng,
  reachedAt: at,
  adventureId: trip,
);

void main() {
  group('resolveSpot', () {
    test('a visit inside a geofence stamps that spot', () {
      final spot = resolveSpot(
        const LatLng(25.3069, 83.0103),
        'Somewhere',
        _catalog.spots,
      );
      expect(spot, _dashashwamedh);
    });

    test('overlapping geofences: the nearest spot wins', () {
      final wide = [
        _spot('A', 25.3000, 83.0000, radius: 200),
        _spot('B', 25.3010, 83.0000, radius: 200),
      ];
      // ~33 m from B, ~78 m from A: inside both.
      final spot = resolveSpot(const LatLng(25.3007, 83.0000), 'x', wide);
      expect(spot!.id, 'B');
    });

    test('a matching name counts within 2 km, not beyond', () {
      // ~1 km south of Assi Ghat, outside its 150 m geofence.
      const near = LatLng(25.2797, 83.0066);
      expect(resolveSpot(near, 'assi', _catalog.spots), _assi);
      expect(resolveSpot(near, 'Ramnagar', _catalog.spots), isNull);
      // ~5.5 km away: too far even with the name.
      const far = LatLng(25.2387, 83.0066);
      expect(resolveSpot(far, 'Assi Ghat', _catalog.spots), isNull);
    });

    test('names match ignoring case and punctuation', () {
      expect(_assi.matchesName('ASSI   ghat!'), isTrue);
      expect(_assi.matchesName(''), isFalse);
      expect(normalizePlaceName('Itimad-ud-Daulah'), 'itimad ud daulah');
    });
  });

  group('buildStamps with spots', () {
    test('spot seals, progress and the city they belong to', () {
      final stamps = buildStamps(
        [
          _visit('Dashashwamedh Ghat', 25.3068, 83.0104, DateTime(2026, 1, 1)),
          _visit('Dashashwamedh Ghat', 25.3068, 83.0104, DateTime(2026, 1, 5)),
          _visit('A cafe', 25.3176, 82.9739, DateTime(2026, 1, 2)),
        ],
        [_varanasi],
        catalog: _catalog,
      );
      final varanasi = stamps.single;
      expect(varanasi.spots, hasLength(3));
      expect(varanasi.spotStamps.map((s) => s.spot.id), [
        'Dashashwamedh Ghat',
      ]);
      // The first visit earns the seal; a repeat doesn't move its date.
      expect(varanasi.spotStamps.single.earnedAt, DateTime(2026, 1, 1));
      expect(varanasi.spotProgressLabel, '1 / 3 spots');
      expect(varanasi.stampFor('Assi Ghat'), isNull);
      expect(varanasi.visaType, VisaType.tourist);
    });

    test('a spot far from its city centre still grants the city', () {
      final stamps = buildStamps(
        [_visit('Nako', 31.8800, 78.6280, DateTime(2026, 6, 1))],
        [_kinnaur],
        catalog: _catalog,
      );
      expect(stamps.single.city, _kinnaur);
      expect(stamps.single.spotStamps.single.spot, _nako);
      expect(stamps.single.rarity, StampRarity.rare);
      // One of one spot: Explorer straight away.
      expect(stamps.single.visaType, VisaType.explorer);
    });

    test('Resident after two trips, Explorer at 70% of spots', () {
      List<PassportStamp> build(List<PlaceVisit> visits) =>
          buildStamps(visits, [_varanasi], catalog: _catalog);

      final resident = build([
        _visit('x', 25.3176, 82.9739, DateTime(2026, 1, 1), trip: 'a'),
        _visit('y', 25.3176, 82.9739, DateTime(2026, 2, 1), trip: 'b'),
      ]).single;
      expect(resident.tripCount, 2);
      expect(resident.visaType, VisaType.resident);

      // 3 spots × 0.7 = 2.1 → 3 needed.
      expect(resident.spotsNeededForExplorer, 3);
      final two = build([
        _visit('d', 25.3068, 83.0104, DateTime(2026, 1, 1)),
        _visit('m', 25.3108, 83.0138, DateTime(2026, 1, 1, 1)),
      ]).single;
      expect(two.isExplorer, isFalse);
      final three = build([
        _visit('d', 25.3068, 83.0104, DateTime(2026, 1, 1)),
        _visit('m', 25.3108, 83.0138, DateTime(2026, 1, 1, 1)),
        _visit('a', 25.2887, 83.0066, DateTime(2026, 1, 1, 2)),
      ]).single;
      expect(three.isExplorer, isTrue);
      expect(three.visaType, VisaType.explorer);
    });

    test('70% of 10 spots is 7, not 8', () {
      final stamp = PassportStamp(
        city: _varanasi,
        serial: 1,
        earnedAt: DateTime(2026),
        placeNames: const [],
        spots: [for (var i = 0; i < 10; i++) _spot('s$i', 25.3, 83.0)],
      );
      expect(stamp.spotsNeededForExplorer, 7);
    });

    test('without spots there is no Explorer visa', () {
      final stamp = PassportStamp(
        city: _varanasi,
        serial: 1,
        earnedAt: DateTime(2026),
        placeNames: const [],
      );
      expect(stamp.spotsNeededForExplorer, 0);
      expect(stamp.isExplorer, isFalse);
      expect(stamp.spotProgressLabel, isNull);
    });
  });

  group('milestones and new stamp events', () {
    test('milestones at 5, 10 and 25 places', () {
      expect(reachedMilestones(4), isEmpty);
      expect(reachedMilestones(10), [5, 10]);
      expect(nextMilestone(0), 5);
      expect(nextMilestone(5), 10);
      expect(nextMilestone(25), isNull);
    });

    test('only what is new, each once', () {
      final stamps = buildStamps(
        [
          _visit('d', 25.3068, 83.0104, DateTime(2026, 1, 1), trip: 'a'),
          _visit('m', 25.3108, 83.0138, DateTime(2026, 2, 1), trip: 'b'),
        ],
        [_varanasi],
        catalog: _catalog,
      );

      final first = newStampEvents(stamps, const {});
      // A new city's visa comes with the city itself.
      expect(first.map((e) => e.kind), [
        StampEventKind.city,
        StampEventKind.spot,
        StampEventKind.spot,
      ]);
      expect(newStampEvents(stamps, allStampKeys(stamps)), isEmpty);

      // Seen as a tourist with one spot; now a resident with two.
      final later = newStampEvents(stamps, {
        'city:varanasi',
        'spot:Dashashwamedh Ghat',
      });
      expect(later.map((e) => e.kind), [
        StampEventKind.spot,
        StampEventKind.visa,
      ]);
      expect(later.first.spot, _manikarnika);
      expect(later.last.stamp!.visaType, VisaType.resident);
    });

    test('a fifth city brings the milestone', () {
      final cities = [
        for (var i = 0; i < 5; i++) _city('c$i', 'City $i', 10.0 + i, 75.0),
      ];
      final stamps = buildStamps([
        for (var i = 0; i < 5; i++)
          _visit('p$i', 10.0 + i, 75.0, DateTime(2026, 1, i + 1)),
      ], cities);
      final events = newStampEvents(stamps, {
        for (var i = 0; i < 4; i++) 'city:c$i',
      });
      expect(events.map((e) => e.kind), [
        StampEventKind.city,
        StampEventKind.milestone,
      ]);
      expect(events.last.milestone, 5);
    });
  });

  test('the spots file is valid and every spot is near its city', () {
    final catalog = parsePassportCatalog(
      File('assets/data/passport_spots.json').readAsStringSync(),
    );
    final raw = File('assets/data/india_cities.json').readAsStringSync();
    final cities = {
      for (final city in json.decode(raw) as List<dynamic>)
        City.fromJson(city as Map<String, dynamic>).id: City.fromJson(city),
    };
    const distance = Distance();

    expect(catalog.spots, isNotEmpty);
    expect(catalog.explorerShare, 0.7);
    expect(
      catalog.spots.map((s) => s.id).toSet(),
      hasLength(catalog.spots.length),
      reason: 'spot ids are unique',
    );
    for (final spot in catalog.spots) {
      final city = cities[spot.cityId];
      expect(city, isNotNull, reason: '${spot.id}: unknown city');
      expect(spot.radiusM, inInclusiveRange(50, 200), reason: spot.id);
      final km = distance(spot.location, city!.location) / 1000;
      expect(km, lessThan(100), reason: '${spot.id} is $km km from its city');
    }
    for (final id in catalog.cityRarity.keys) {
      expect(cities, contains(id));
    }
    expect(catalog.events, isNotEmpty);
    for (final event in catalog.events) {
      expect(cities, contains(event.cityId), reason: event.id);
      expect(event.windows, isNotEmpty, reason: '${event.id}: no valid dates');
    }
    for (final spot in catalog.spots.where((s) => s.hasCheckIn)) {
      expect(
        spot.checkInKeySha256,
        matches(RegExp(r'^[0-9a-f]{64}$')),
        reason: spot.id,
      );
    }
  });
}
