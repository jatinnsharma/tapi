import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/places/domain/verified_place.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';

TripPlan _trip({int people = 4, int? perRoom, TourPackage? tour}) => TripPlan(
  id: 't',
  title: 'Kinnaur',
  destination: 'Sangla',
  daysCount: 4,
  budget: TripBudget.budget,
  travellers: people,
  roomSharing: perRoom,
  tourPackage: tour,
  createdAt: DateTime(2026, 12, 16),
  days: const [],
);

BudgetLine? _line(BudgetEstimate e, String start) =>
    e.lines.where((l) => l.label.startsWith(start)).firstOrNull;

void main() {
  test('four to a room: one room, cheaper per person than two to a room', () {
    final two = estimateBudget(_trip());
    final four = estimateBudget(_trip(perRoom: 4));
    expect(_line(two, 'Stay')!.label, 'Stay (2 rooms, 3 nights)');
    expect(_line(four, 'Stay')!.label, 'Stay (1 room, 4 to a room, 3 nights)');
    expect(_line(four, 'Stay')!.high, lessThan(_line(two, 'Stay')!.high));
  });

  test('a tour: its price with GST, and only what it leaves out', () {
    const tour = TourPackage(
      pricePerPersonInr: 10500,
      gstPercent: 5,
      covers: {TourCovers.travel, TourCovers.stay, TourCovers.localTransport},
      mealsIncluded: 6,
      name: 'Arrow Trips',
    );
    expect(tour.totalPerPersonInr, 11025);
    final e = estimateBudget(_trip(tour: tour));
    expect(_line(e, 'Arrow Trips')!.low, 11025 * 4);
    expect(_line(e, 'Stay'), isNull);
    expect(_line(e, 'Local transport'), isNull);
    // 6 of 12 meals in the tour: half the food line is left.
    final food = _line(e, 'Food not in the tour')!;
    final fullFood = _line(estimateBudget(_trip()), 'Food')!;
    expect(food.low, closeTo(fullFood.low / 2, 100));
    expect(_line(e, 'Entry'), isNotNull, reason: 'fees are not covered');
    expect(e.travelIncluded, isTrue);
  });

  test('tour vs on your own, per person, with a plain verdict', () {
    const tour = TourPackage(pricePerPersonInr: 10500, mealsIncluded: 6);
    final cmp = tourVsDiy(_trip(tour: tour))!;
    expect(cmp.tour.$1, greaterThan(11000));
    expect(cmp.diyHasTravel, isFalse, reason: 'no journey saved in this trip');
    expect(tourVerdict(cmp), contains('per person'));
    expect(tourVsDiy(_trip()), isNull);
    expect(
      tourVerdict((tour: (10000, 10000), diy: (10500, 10500), diyHasTravel: true)),
      startsWith('About the same'),
    );
  });

  test('a saved tour survives the round trip', () {
    const tour = TourPackage(
      pricePerPersonInr: 12500,
      gstPercent: 18,
      covers: {TourCovers.stay},
      mealsIncluded: 3,
      name: 'Kinnaur tour',
    );
    final back = TripPlan.fromJson(_trip(perRoom: 3, tour: tour).toJson());
    expect(back.peoplePerRoom, 3);
    expect(back.tourPackage!.covers, {TourCovers.stay});
    expect(back.tourPackage!.totalPerPersonInr, 14750);
    expect(back.tourPackage!.name, 'Kinnaur tour');
    expect(TripPlan.fromJson(_trip().toJson()).tourPackage, isNull);
  });

  test('a hill trip gets hill weather', () {
    final january = DateTime(2027, 1, 22);
    expect(seasonNote(january, hills: true), contains('snow'));
    expect(seasonNote(january, hills: true), isNot(contains('plains')));
    expect(seasonNote(january), contains('plains'));
  });

  test('Christmas–New Year: book early', () {
    expect(seasonNote(DateTime(2026, 12, 25)), contains('Christmas–New Year'));
    expect(seasonNote(DateTime(2027, 1, 2)), contains('book early'));
    expect(seasonNote(DateTime(2026, 12, 10)), isNot(contains('Christmas')));
    expect(
      seasonNote(DateTime(2026, 12, 25), rush: false),
      isNot(contains('Christmas')),
    );
  });

  test('packing for the high valleys: rain gear, grip, ID, doctor-only medicine', () {
    final plan = _trip().copyWith(startDate: DateTime(2027, 5, 10));
    final items = [
      for (final s in packingListFor(plan, maxAltitudeM: 3450)) ...s.items,
    ];
    expect(items, contains('Raincoat or poncho (mountain weather turns fast)'));
    expect(items, contains('Shoes with good grip'));
    expect(items, contains('Altitude medicine only if your doctor advises it'));
    expect(
      items,
      contains('ID handy on the road (bus boarding and hill checkposts)'),
    );
    final low = [
      for (final s in packingListFor(plan, maxAltitudeM: 300)) ...s.items,
    ];
    expect(low, isNot(contains('Shoes with good grip')));
  });

  test('Shimla, Rampur and Peo places are in the verified data', () {
    final json =
        jsonDecode(File('assets/data/places_himachal.json').readAsStringSync())
            as Map<String, dynamic>;
    final places = [
      for (final p in json['places'] as List)
        VerifiedPlace.fromJson(p as Map<String, dynamic>),
    ];
    final ids = places.map((p) => p.id).toSet();
    expect(ids, containsAll(['shimla-ridge', 'shimla-jakhu-temple',
        'rampur-padam-palace', 'peo-market']));
    final peo = places.firstWhere((p) => p.id == 'peo-market');
    expect(peo.altitudeM, 2290, reason: 'not the brochure\'s 2,670 m');
    expect(places.every((p) => (p.source ?? '').isNotEmpty), isTrue);
  });
}
