import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/domain/before_you_go.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/domain/travel_areas.dart';

void main() {
  test('Leh is high, so packing has what the mountains need', () {
    final areas = TravelAreas.fromJson(
      jsonDecode(File('assets/data/travel_areas.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    final plan = TripPlan(
      id: 't',
      title: 'Leh',
      destination: 'Leh',
      daysCount: 1,
      startDate: DateTime(2026, 12, 29),
      createdAt: DateTime(2026, 12, 20),
      days: const [
        TripDayPlan(
          dayNumber: 1,
          title: 'Leh',
          stops: [
            TripStop(
              id: 's',
              placeName: 'Leh Palace',
              description: '',
              timeSlot: 'Morning',
              durationMinutes: 60,
              latitude: 34.1660,
              longitude: 77.5860,
              category: 'heritage',
            ),
          ],
        ),
      ],
    );
    expect(maxAltitudeOf(plan), isNull);
    final height = maxAltitudeOf(plan, areas: areas);
    expect(height, greaterThanOrEqualTo(3000));
    expect(
      [for (final s in packingListFor(plan, maxAltitudeM: height)) ...s.items],
      containsAll([
        'Woollen cap and gloves',
        'Snow-proof boots with good grip',
      ]),
    );
  });
}
