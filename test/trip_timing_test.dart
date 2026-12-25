import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/domain/leave_planner.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_timing.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

TripLeg _leg(TripLegMode mode, String departs, int minutes) => TripLeg(
  mode: mode,
  from: 'A',
  to: 'B',
  departs: departs,
  durationMinutes: minutes,
);

void main() {
  test('a ride can be caught 45 minutes after leaving home', () {
    expect(canCatch(18 * 60 + 45, 18 * 60), isTrue);
    expect(canCatch(18 * 60 + 44, 18 * 60), isFalse);
    expect(canCatch(5 * 60, null), isTrue);
    // Just after midnight is before a 6 PM start on the same day.
    expect(canCatch(1440 + 30, 18 * 60), isFalse);
  });

  test('home in time counts the way from the stop', () {
    expect(homeInTime(21 * 60 + 15, 22 * 60), isTrue);
    expect(homeInTime(21 * 60 + 16, 22 * 60), isFalse);
    expect(homeInTime(9999, null), isTrue);
  });

  test('an overnight train there and back: nights, home time, leaves', () {
    // Monday 4 January 2027, 3 days; office Monday to Friday.
    final line = timelineFor(
      there: [_leg(TripLegMode.train, '20:00', 12 * 60)],
      back: [_leg(TripLegMode.train, '20:00', 12 * 60)],
      start: DateTime(2027, 1, 4),
      days: 3,
    )!;
    expect(line.leaves, DateTime(2027, 1, 3, 20));
    expect(line.reaches, DateTime(2027, 1, 4, 8));
    expect(line.startsBack, DateTime(2027, 1, 6, 20));
    expect(line.home, DateTime(2027, 1, 7, 8, 45));
    expect(line.stayNights, 2);
    expect(line.roadNights, 2);
    expect(
      line.nightsText(3),
      '3 days there, 2 nights to stay and 2 on the road.',
    );
    // Sunday evening and the early Thursday return take no leave.
    expect(line.leaveDays, [
      DateTime(2027, 1, 4),
      DateTime(2027, 1, 5),
      DateTime(2027, 1, 6),
    ]);
    expect(line.leavesText, 'Office leaves: 3 (Mon 4, Tue 5, Wed 6).');
    expect(line.problems, isEmpty);
  });

  test('a day trip by flight on a Saturday: no night, no leave', () {
    final line = timelineFor(
      there: [_leg(TripLegMode.flight, '07:00', 90)],
      back: [_leg(TripLegMode.flight, '19:00', 90)],
      start: DateTime(2027, 1, 9),
      days: 1,
      week: const WorkWeek(offDays: {6, 7}),
    )!;
    expect(line.stayNights, 0);
    expect(line.roadNights, 0);
    expect(line.leavesText, 'No office leave needed.');
  });

  test('rides that miss their own times are named', () {
    final line = timelineFor(
      there: [_leg(TripLegMode.bus, '15:30', 16 * 60)],
      back: [_leg(TripLegMode.bus, '15:30', 16 * 60)],
      start: DateTime(2027, 1, 4),
      days: 2,
      leaveAfter: 18 * 60,
      homeBy: 22 * 60,
    )!;
    expect(line.problems, hasLength(2));
    expect(line.problems.first, contains('leaves at 3:30 PM'));
    expect(line.problems.last, contains('8:15 AM the next morning'));
    expect(line.problems.last, contains('10:00 PM on the last day'));
  });

  test('the ride suggested is one they can catch, and home in time', () {
    final index = TransitIndex.fromJson(
      jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
          as Map<String, dynamic>,
    );
    for (final (a, b) in [
      ('Chandigarh', 'Reckong Peo'),
      ('Delhi', 'Manali'),
      ('Chandigarh', 'Shimla'),
      ('Shimla', 'Chandigarh'),
    ]) {
      final from = index.matchStop(a)!.id;
      final to = index.matchStop(b)!.id;
      final all = index.journeys(from, to);
      expect(all, isNotEmpty, reason: '$from-$to');
      const after = 18 * 60 + 45;
      final late = index.recommended(from, to, departsFrom: after)!;
      if (all.any((j) => j.departs % 1440 >= after)) {
        expect(late.departs % 1440, greaterThanOrEqualTo(after));
      }
      const by = 1440 + 8 * 60 - toStationMinutes;
      final home = index.recommended(from, to, arrivesBy: by)!;
      if (all.any((j) => j.arrives <= by)) {
        expect(home.arrives, lessThanOrEqualTo(by));
      }
    }
  });

  test('without times nothing is guessed', () {
    expect(
      timelineFor(
        there: const [TripLeg(mode: TripLegMode.cab, from: 'A', to: 'B')],
        back: [_leg(TripLegMode.bus, '15:30', 60)],
        start: DateTime(2027, 1, 4),
        days: 2,
      ),
      isNull,
    );
    expect(
      timelineFor(
        there: const [],
        back: const [],
        start: DateTime(2027),
        days: 2,
      ),
      isNull,
    );
  });
}
