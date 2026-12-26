import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/explore/domain/city.dart';
import 'package:real_world_exploration/features/explore/domain/place_order.dart';
import 'package:real_world_exploration/features/explore/domain/season_picks.dart';
import 'package:real_world_exploration/features/explore/presentation/city_vibes.dart';
import 'package:real_world_exploration/features/locations/domain/location.dart';
import 'package:real_world_exploration/features/planner/data/trip_cover.dart';
import 'package:real_world_exploration/features/planner/domain/trip_groups.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/domain/travel_areas.dart';

final _cities = [
  for (final c in jsonDecode(
    File('assets/data/india_cities.json').readAsStringSync(),
  ) as List)
    City.fromJson(c as Map<String, dynamic>),
];

final _areas = TravelAreas.fromJson(
  jsonDecode(File('assets/data/travel_areas.json').readAsStringSync())
      as Map<String, dynamic>,
);

ExploreLocation _place(String id, String name, {String? photo}) =>
    ExploreLocation(
      id: id,
      name: name,
      category: LocationCategory.heritage,
      description: '',
      latitude: 0,
      longitude: 0,
      imageUrl: photo,
    );

TripPlan _trip({
  String destination = 'Goa',
  String? cityId,
  DateTime? start,
  int days = 3,
  LatLng? firstStop,
}) => TripPlan(
  id: 't',
  title: destination,
  destination: destination,
  cityId: cityId,
  daysCount: days,
  startDate: start,
  createdAt: DateTime(2026, 12),
  days: [
    for (var d = 0; d < days; d++)
      TripDayPlan(
        dayNumber: d + 1,
        title: 'Day',
        stops: [
          if (firstStop != null)
            TripStop(
              id: '$d',
              placeName: 'Stop',
              description: '',
              timeSlot: 'Morning',
              durationMinutes: 60,
              latitude: firstStop.latitude,
              longitude: firstStop.longitude,
              category: 'heritage',
            ),
        ],
      ),
  ],
);

void main() {
  group('photos of places', () {
    test('every city has one, over https, and says who took it', () {
      expect(_cities, hasLength(greaterThan(160)));
      for (final c in _cities) {
        expect(c.imageUrl, startsWith('https://'), reason: c.name);
        expect(c.photoBy, isNotNull, reason: c.name);
        expect(c.photoBy!.trim(), isNotEmpty, reason: c.name);
      }
    });

    test('no two cities share one', () {
      final urls = [for (final c in _cities) c.imageUrl];
      expect(urls.toSet(), hasLength(urls.length));
    });

    test('a trip shows its own city, found by id, name or nearness', () {
      City? cover(TripPlan p) => coverCityFor(_cities, tripCoverKey(p));
      expect(
        cover(_trip(cityId: 'varanasi', destination: 'Kashi'))?.id,
        'varanasi',
      );
      expect(cover(_trip(destination: 'Hampi, Karnataka'))?.id, 'hampi');
      // Sangla has no photo of its own: one from the same valley is right,
      // one from the other end of the state isn't.
      final sangla = cover(
        _trip(destination: 'Batseri', firstStop: const LatLng(31.42, 78.27)),
      );
      expect(sangla, isNotNull);
      expect(sangla!.state, 'Himachal Pradesh');
      // Nowhere near any of them: no photo, not a wrong one.
      expect(
        cover(_trip(destination: 'Nowhere', firstStop: const LatLng(5, 60))),
        isNull,
      );
      expect(cover(_trip(destination: 'Nowhere')), isNull);
    });

    test('the planner has a photo for every month', () {
      final ids = {for (final c in _cities) c.id};
      for (var month = 1; month <= 12; month++) {
        expect(ids, contains(seasonCityId(month)), reason: 'month $month');
      }
    });
  });

  group('good to go this month', () {
    test('there are places for every month, and none that are shut then', () {
      for (var month = 1; month <= 12; month++) {
        final day = DateTime(2027, month, 15);
        final picks = seasonPicks(_cities, day, areas: _areas);
        expect(picks.length, greaterThan(5), reason: 'month $month');
        for (final c in picks) {
          expect(_areas.seasonNote(c.location, day), isNull, reason: c.name);
        }
      }
    });

    test('from all over India', () {
      final day = DateTime(2027, 1, 15);
      final first = seasonPicks(_cities, day, areas: _areas).take(6);
      expect({for (final c in first) c.state}, hasLength(6));
    });

    test('Kedarnath in winter and Ladakh by road are marked', () {
      const kedarnath = LatLng(30.7352, 79.0669);
      expect(
        _areas.seasonNote(kedarnath, DateTime(2027, 1, 10)),
        'Closed in Jan',
      );
      const leh = LatLng(34.1526, 77.5771);
      expect(_areas.seasonNote(leh, DateTime(2027, 1, 10)), isNotNull);
      expect(_areas.seasonNote(leh, DateTime(2027, 7, 10)), isNull);
    });

    test('every kind of place can be browsed', () {
      final browsable = {for (final v in cityVibes) ...v.categories};
      for (final c in _cities) {
        expect(browsable, contains(c.category), reason: c.name);
      }
      for (final v in cityVibes) {
        expect(
          _cities.where((c) => v.categories.contains(c.category)),
          isNotEmpty,
          reason: v.label,
        );
      }
    });
  });

  group('places on a city page', () {
    test('a name that only says the kind of place is no name', () {
      expect(isUnnamed('Prayer wheel'), isTrue);
      expect(isUnnamed('Mani Wall'), isTrue);
      expect(isUnnamed('Temple'), isTrue);
      expect(isUnnamed(''), isTrue);
      expect(isUnnamed('Shanti Stupa'), isFalse);
      expect(isUnnamed('Bhimakali Temple'), isFalse);
      expect(isUnnamed('शांति स्तूप'), isFalse);
    });

    test('photos first, nameless ones last and each only once', () {
      final order = bestFirst([
        _place('a', 'Prayer wheel'),
        _place('b', 'Old market'),
        _place('c', 'Prayer Wheel'),
        _place('d', 'Leh Palace', photo: 'https://x/y.jpg'),
        _place('e', 'Stupa'),
      ]);
      expect([for (final p in order) p.id], ['d', 'b', 'a', 'e']);
    });
  });

  group('how long until a trip', () {
    final start = DateTime(2026, 12, 20);
    String? at(DateTime now, {int days = 3}) =>
        tripCountdown(_trip(start: start, days: days), now);

    test('counts days, not hours', () {
      expect(at(DateTime(2026, 12, 8, 23, 59)), 'In 12 days');
      expect(at(DateTime(2026, 12, 19, 23, 59)), 'Starts tomorrow');
      expect(at(DateTime(2026, 12, 19, 0, 1)), 'Starts tomorrow');
      expect(at(DateTime(2026, 12, 20)), 'Day 1 of 3');
      expect(at(DateTime(2026, 12, 22, 23)), 'Day 3 of 3');
      expect(at(DateTime(2026, 12, 23)), 'Done');
      expect(at(DateTime(2026, 12, 20, 9), days: 1), 'Today');
    });

    test('says nothing without dates', () {
      expect(tripCountdown(_trip(), DateTime(2026, 12, 20)), isNull);
    });
  });
}
