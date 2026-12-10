import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/planner/data/emergency_service.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/day_feasibility.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';

TripStop _stop(String name) => TripStop(
  id: name,
  placeName: name,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: 60,
  latitude: 32.24,
  longitude: 77.19,
  category: 'heritage',
);

TripPlan _plan({
  required List<List<String>> days,
  String? homeAt,
  int journeyThereMinutes = 0,
}) => TripPlan(
  id: 't',
  title: 'Manali',
  destination: 'Manali',
  daysCount: days.length,
  createdAt: DateTime(2026, 12, 1),
  days: [
    for (var i = 0; i < days.length; i++)
      TripDayPlan(
        dayNumber: i + 1,
        title: 'Day ${i + 1}',
        stops: [for (final n in days[i]) _stop(n)],
      ),
  ],
  gettingThere: journeyThereMinutes == 0
      ? const []
      : [
          TripLeg(
            mode: TripLegMode.bus,
            departs: '21:00',
            durationMinutes: journeyThereMinutes,
          ),
        ],
  returnJourney: homeAt == null
      ? const []
      : [TripLeg(mode: TripLegMode.bus, departs: homeAt, durationMinutes: 600)],
);

void main() {
  test('rules planner slots: by how many stops, never Evening by position', () {
    expect(slotByCount(0, 1), 'Morning');
    expect([for (var i = 0; i < 2; i++) slotByCount(i, 2)], [
      'Morning',
      'Afternoon',
    ]);
    expect([for (var i = 0; i < 3; i++) slotByCount(i, 3)], [
      'Morning',
      'Morning',
      'Afternoon',
    ]);
    expect([for (var i = 0; i < 4; i++) slotByCount(i, 4)], [
      'Morning',
      'Morning',
      'Afternoon',
      'Afternoon',
    ]);
  });

  test('a journey home between 5 AM and noon takes the whole day', () {
    expect(leavesBeforeNoon(8 * 60), isTrue);
    expect(leavesBeforeNoon(11 * 60 + 59), isTrue);
    expect(leavesBeforeNoon(12 * 60), isFalse);
    expect(leavesBeforeNoon(21 * 60), isFalse);
    expect(leavesBeforeNoon(30), isFalse); // just after midnight: the night before
  });

  test('the last day is a travel day only when it is empty and the bus is early', () {
    expect(
      endsWithTravelDay(_plan(days: [['A'], ['B'], []], homeAt: '08:00')),
      isTrue,
    );
    expect(
      endsWithTravelDay(_plan(days: [['A'], ['B'], []], homeAt: '18:00')),
      isFalse,
    );
    expect(
      endsWithTravelDay(_plan(days: [['A'], ['B'], ['C']], homeAt: '08:00')),
      isFalse,
    );
    expect(endsWithTravelDay(_plan(days: [['A'], ['B'], []])), isFalse);
  });

  test('a light Day 1 never moves places onto the travel day home', () {
    final plan = lightFirstDay(
      _plan(
        days: [
          ['A', 'B', 'C', 'D'],
          ['E', 'F'],
          [],
        ],
        homeAt: '08:00',
        journeyThereMinutes: 10 * 60,
      ),
    );
    expect(plan.days[0].stops.map((s) => s.placeName), ['A', 'B']);
    expect(plan.days[1].stops.map((s) => s.placeName), [
      'E',
      'F',
      'C',
      'D',
    ]);
    expect(plan.days[2].stops, isEmpty);
  });

  test('offline, emergency search fails instead of saying "none nearby"', () async {
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException.connectionError(
              requestOptions: options,
              reason: 'offline in tests',
            ),
          ),
        ),
      );
    expect(
      EmergencyService(dio).near(const LatLng(32.24, 77.19)),
      throwsA(isA<EmergencyLookupFailed>()),
    );
  });
}
