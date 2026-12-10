import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/data/stays_service.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';

Stay _stay(String kind, {int? stars}) => Stay(
  id: kind,
  name: kind,
  kind: kind,
  latitude: 0,
  longitude: 0,
  stars: stars,
);

TripPlan _plan(TripBudget budget) => TripPlan(
  id: 't',
  title: 'Trip',
  destination: 'Varanasi',
  daysCount: 3,
  budget: budget,
  createdAt: DateTime(2026, 12, 1),
  days: const [
    TripDayPlan(dayNumber: 1, title: 'Day 1', stops: []),
    TripDayPlan(dayNumber: 2, title: 'Day 2', stops: []),
    TripDayPlan(dayNumber: 3, title: 'Day 3', stops: []),
  ],
);

void main() {
  test('changing the level changes the estimate without replanning', () {
    final cheap = estimateBudget(_plan(TripBudget.budget));
    final plush = estimateBudget(_plan(TripBudget.luxury));
    expect(plush.low, greaterThan(cheap.low));
    expect(plush.high, greaterThan(cheap.high));
  });

  test('the ₹ per person can be set, changed and removed, and is saved', () {
    final set = _plan(TripBudget.budget).copyWith(budgetPerPersonInr: 9000);
    expect(TripPlan.fromJson(set.toJson()).budgetPerPersonInr, 9000);
    expect(estimateBudget(set).targetNote, isNotNull);
    final cleared = set.copyWith(clearBudgetPerPerson: true);
    expect(cleared.budgetPerPersonInr, isNull);
    expect(estimateBudget(cleared).targetNote, isNull);
    expect(
      TripPlan.fromJson(
        set.copyWith(budget: TripBudget.luxury).toJson(),
      ).budget,
      TripBudget.luxury,
    );
  });

  test('the train class follows the level', () {
    const classes = ['SL', '3A', '2A', '1A'];
    expect(trainClassFor(classes, TripBudget.budget), 'SL');
    expect(trainClassFor(classes, TripBudget.moderate), '3A');
    expect(trainClassFor(classes, TripBudget.luxury), '1A');
  });

  test('stays are ordered for the level', () {
    final stays = [
      _stay('Hotel', stars: 3),
      _stay('Hostel'),
      _stay('Hotel', stars: 5),
      _stay('Homestay'),
    ];
    expect(
      staysForBudget(stays, TripBudget.budget).map((s) => s.kind).take(2),
      ['Hostel', 'Homestay'],
    );
    expect(staysForBudget(stays, TripBudget.luxury).first.stars, 5);
  });
}
