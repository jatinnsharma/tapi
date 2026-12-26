import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/explore/presentation/city_detail_screen.dart';
import 'package:real_world_exploration/features/locations/domain/location.dart';
import 'package:real_world_exploration/features/planner/domain/left_out_places.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/places/data/place_catalog_repository.dart';
import 'package:real_world_exploration/features/places/domain/verified_place.dart';

PlaceCatalog _catalog() => PlaceCatalog([
  for (final path in PlaceCatalogRepository.assetPaths)
    ...PlaceCatalog.fromJson(
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
    ).places,
]);

ExploreLocation _place(String id, String name, double lat, double lng) =>
    ExploreLocation(
      id: id,
      name: name,
      category: LocationCategory.values.first,
      description: '',
      latitude: lat,
      longitude: lng,
    );

TripStop _stop(String name, double lat, double lng) => TripStop(
  id: name,
  placeName: name,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: 90,
  latitude: lat,
  longitude: lng,
  category: 'heritage',
);

TripPlan _plan(List<TripStop> stops, {DateTime? start, int days = 1}) =>
    TripPlan(
      id: 't',
      title: 'Trip',
      destination: 'Agra',
      daysCount: days,
      startDate: start,
      createdAt: DateTime(2026, 12, 1),
      days: [
        TripDayPlan(dayNumber: 1, title: 'Day 1', stops: stops),
        for (var i = 2; i <= days; i++)
          TripDayPlan(dayNumber: i, title: 'Day $i', stops: const []),
      ],
    );

void main() {
  final catalog = _catalog();

  test('one place under two names is listed once', () {
    final out = leftOutPlaces(
      candidates: [
        // The temple's own name, and another the map has right beside it.
        _place('a', 'Bering Nag Temple', 31.4225, 78.2615),
        _place('b', 'Nag Devta Mandir', 31.4226, 78.2616),
      ],
      plan: _plan([_stop('Kalpa village', 31.539, 78.254)]),
      catalog: catalog,
    );
    expect(out.map((p) => p.name), ['Bering Nag Temple']);
  });

  test('the Taj on a Friday: closed; a far place: too far; the rest: time', () {
    final plan = _plan([
      _stop('Agra Fort', 27.1795, 78.0211),
    ], start: DateTime(2026, 12, 11)); // A Friday.
    final out = leftOutPlaces(
      candidates: [
        _place('taj', 'Taj Mahal', 27.1751, 78.0421),
        _place('fort', 'Agra Fort', 27.1795, 78.0211),
        _place('itimad', 'Itimad-ud-Daulah', 27.1929, 78.0311),
        // Fatehpur Sikri, about 37 km away.
        _place('sikri', 'Fatehpur Sikri', 27.0945, 77.6679),
      ],
      plan: plan,
      catalog: catalog,
    );
    final byName = {for (final p in out) p.name: p};
    expect(byName.keys, isNot(contains('Agra Fort')));
    expect(byName['Taj Mahal']!.reason, LeftOutReason.closed);
    expect(byName['Taj Mahal']!.detail, 'Closed on Fridays');
    expect(byName['Fatehpur Sikri']!.reason, LeftOutReason.far);
    expect(byName['Fatehpur Sikri']!.detail, contains('km from your route'));
    expect(byName['Itimad-ud-Daulah']!.reason, LeftOutReason.time);
    // Grouped in order: closed first, time last.
    expect(out.first.reason, LeftOutReason.closed);
    expect(out.last.reason, LeftOutReason.time);
  });

  test('winter and permits come from the place data', () {
    final plan = _plan([
      _stop('Kalpa', 31.5365, 78.2547),
    ], start: DateTime(2026, 12, 20));
    final out = leftOutPlaces(
      candidates: [
        _place('chitkul', 'Chitkul Village', 31.3517, 78.4374),
        _place('nako', 'Nako Monastery', 31.8818, 78.6268),
      ],
      plan: plan,
      catalog: catalog,
    );
    for (final p in out) {
      expect(p.reason, LeftOutReason.season, reason: p.name);
      expect(p.detail, isNotEmpty);
    }

    // In May the road is open: Nako's permit is the reason.
    final may = leftOutPlaces(
      candidates: [_place('nako', 'Nako Monastery', 31.8818, 78.6268)],
      plan: _plan([
        _stop('Kalpa', 31.5365, 78.2547),
      ], start: DateTime(2027, 5, 20)),
      catalog: catalog,
    );
    expect(may.single.reason, LeftOutReason.permit);
  });

  test('left-out places are saved with the trip', () {
    final plan = _plan([]).copyWith(
      notInPlan: const [
        LeftOutPlace(
          name: 'Taj Mahal',
          latitude: 27.1751,
          longitude: 78.0421,
          reason: LeftOutReason.closed,
          detail: 'Closed on Fridays',
        ),
      ],
    );
    final back = TripPlan.fromJson(plan.toJson());
    expect(back.notInPlan.single.reason, LeftOutReason.closed);
    expect(back.notInPlan.single.detail, 'Closed on Fridays');
  });

  test('21 places: 6–9 fit in 3 days, all of them need about 7', () {
    final places = [
      for (var i = 0; i < 21; i++)
        _place('p$i', 'Place $i', 25.3 + i / 1000, 83.0),
    ];
    final fit = placesThatFit(places, 3);
    expect(fit.low, 6);
    expect(fit.high, 9);
    expect(fit.allDays, 7);
    expect(
      fitLine(places),
      '21 places here · about 6–9 fit in 3 days · all of them need about 7 days',
    );
    expect(fitLine(places.take(3).toList()), isNull);
  });

  test('9 places in 3 days: never says "all fit" for a full range', () {
    final places = [
      for (var i = 0; i < 9; i++)
        _place('p$i', 'Place $i', 32.2 + i / 1000, 77.1),
    ];
    expect(fitLine(places), '9 places here · about 6–9 fit in 3 days');
  });
}
