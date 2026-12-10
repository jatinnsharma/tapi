// Fixes from the planner audit (PLANNER_AUDIT.md): days that follow the
// journeys there and home, evenings in towns, sunset on India's clock and
// honest arrival wording.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/day_feasibility.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

const _shimla = LatLng(31.1048, 77.1734);
const _kalpa = LatLng(31.5390, 78.2548);

TransitIndex _index() => TransitIndex.fromJson(
  jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);

TripStop _stop(String id, LatLng at, {int minutes = 60}) => TripStop(
  id: id,
  placeName: id,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: minutes,
  latitude: at.latitude,
  longitude: at.longitude,
  category: 'heritage',
);

TripDayPlan _day(List<TripStop> stops, {int n = 1}) =>
    TripDayPlan(dayNumber: n, title: 'Day $n', stops: stops);

TripPlan _plan(
  List<TripDayPlan> days, {
  List<TripLeg> there = const [],
  List<TripLeg> back = const [],
}) => TripPlan(
  id: 'p',
  title: 'Shimla',
  destination: 'Shimla',
  daysCount: days.length,
  createdAt: DateTime(2026, 12, 8),
  days: days,
  gettingThere: there,
  returnJourney: back,
);

void main() {
  group('journeys there and home', () {
    test('an overnight bus and the shuttle up get in at 7:30 AM', () {
      const legs = [
        TripLeg(mode: TripLegMode.bus, departs: '17:50', durationMinutes: 765),
        TripLeg(
          mode: TripLegMode.sharedJeep,
          departs: '07:00',
          durationMinutes: 30,
        ),
      ];
      expect(journeyArrival(legs), 7 * 60 + 30);
      expect(journeyArrival(const []), isNull);
    });

    test('after a night on the road, Day 1 starts after breakfast', () {
      expect(dayStartAfterArrival(7 * 60 + 30), 9 * 60 + 30);
      expect(dayStartAfterArrival(10 * 60 + 17), 11 * 60 + 17);
      expect(dayEndBeforeDeparture(15 * 60 + 30), 14 * 60 + 30);
      // A bus at 12:10 AM leaves the night after the last day.
      expect(dayEndBeforeDeparture(10), 1440 + 10 - 60);
    });

    test('Day 1 starts after the bus gets in', () {
      final plan = _plan(
        [
          _day([_stop('mall', _shimla), _stop('jakhoo', _shimla)]),
          _day([_stop('kufri', _shimla)], n: 2),
        ],
        there: const [
          TripLeg(mode: TripLegMode.bus, departs: '06:12', durationMinutes: 245),
        ],
      );
      final ctx = contextForDay(plan, 0);
      expect(ctx.notBefore, 11 * 60 + 17);
      final check = checkDay(plan.days.first, ctx);
      expect(check.schedule.stops.first.arrive, greaterThanOrEqualTo(677));
      // Only Day 1.
      expect(contextForDay(plan, 1).notBefore, isNull);
    });

    test('the last day ends in time for the bus home', () {
      final plan = _plan(
        [
          _day([
            for (var i = 0; i < 3; i++) _stop('s$i', _shimla, minutes: 150),
          ]),
        ],
        back: const [
          TripLeg(mode: TripLegMode.bus, departs: '15:30', durationMinutes: 245),
        ],
      );
      final ctx = contextForDay(plan, 0);
      expect(ctx.endBy, 14 * 60 + 30);
      final check = checkDay(plan.days.single, ctx);
      expect(check.endOfDay, 14 * 60 + 30);
      final tooLong = check.issues.firstWhere(
        (i) => i.kind == FeasibilityKind.tooLong,
      );
      expect(tooLong.message, contains('journey home'));
      // The fix keeps what fits before the bus.
      final fix = autoFixDay(plan.days.single, ctx);
      expect(checkDay(fix.day, ctx).ok, isTrue);
      expect(fix.day.stops.length, lessThan(3));
    });

    test('arriving at dusk in the hills leaves no time on Day 1', () {
      final ctx = DayContext(
        hills: true,
        notBefore: dayStartAfterArrival(17 * 60 + 30),
      );
      final check = checkDay(_day([_stop('monastery', _kalpa)]), ctx);
      final issue = check.issues.single;
      expect(issue.kind, FeasibilityKind.tooLong);
      expect(issue.message, contains('after the journey'));
    });
  });

  group('when a day ends', () {
    // 9:00 + 240 + 15 + 240 + 15 + 120 minutes: about 7:30 PM.
    final evening = _day([
      _stop('fort', _shimla, minutes: 240),
      _stop('museum', _shimla, minutes: 240),
      _stop('aarti', _shimla, minutes: 120),
    ]);

    test('towns and cities have evenings, until 9 PM', () {
      final check = checkDay(evening, const DayContext());
      expect(check.endOfDay, cityEveningEnd);
      expect(check.ok, isTrue);
    });

    test('in the hills, back before dark', () {
      final check = checkDay(evening, const DayContext(hills: true));
      expect(
        check.issues.map((i) => i.kind),
        contains(FeasibilityKind.tooLong),
      );
    });

    test('sunset is on India\'s clock, whatever the phone\'s', () {
      final check = checkDay(
        _day([_stop('kalpa', _kalpa)]),
        DayContext(date: DateTime(2026, 12, 18), hills: true),
      );
      // Kalpa in December: sunset a little after 5 PM, plus half an hour.
      expect(check.endOfDay, inInclusiveRange(17 * 60, 18 * 60 + 30));
    });
  });

  group('arrival wording', () {
    final index = _index();

    test('an overnight bus that arrives in the morning', () {
      final j = index.recommended('chandigarh-isbt-43', 'kalpa');
      final tip = TripTransit(there: j).arrivalTip!;
      expect(tip, contains('overnight'));
    });

    test('a journey of a day or more is not called overnight', () {
      final j = index.forMonth(1).recommended('chandigarh-isbt-43', 'kaza');
      if (j == null || j.totalMinutes < 20 * 60) return;
      final tip = TripTransit(there: j).arrivalTip!;
      expect(tip, isNot(contains('overnight')));
      expect(tip, contains('Day 1 is for resting'));
    });
  });
}
