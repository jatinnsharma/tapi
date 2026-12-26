import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/domain/leave_planner.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';

// Chandigarh ⇄ Manali by HRTC, 9 hours: a night bus and a day bus each way.
const _nightUp = TripRide(
  title: 'HRTC Volvo',
  mode: TransportMode.bus,
  departs: 21 * 60 + 30,
  minutes: 9 * 60,
  fareInr: 1200,
  boardAt: 'ISBT 43',
);
const _dayUp = TripRide(
  title: 'HRTC Ordinary',
  mode: TransportMode.bus,
  departs: 7 * 60,
  minutes: 9 * 60,
  fareInr: 600,
  boardAt: 'ISBT 43',
);
const _nightDown = TripRide(
  title: 'HRTC Volvo',
  mode: TransportMode.bus,
  departs: 20 * 60 + 30,
  minutes: 9 * 60,
  fareInr: 1200,
  boardAt: 'Manali bus stand',
);
const _dayDown = TripRide(
  title: 'HRTC Ordinary',
  mode: TransportMode.bus,
  departs: 8 * 60,
  minutes: 9 * 60,
  fareInr: 600,
  boardAt: 'Manali bus stand',
);

List<TripRide> _up(DateTime _) => const [_nightUp, _dayUp];
List<TripRide> _down(DateTime _) => const [_nightDown, _dayDown];

// 15 Jan 2027 is a Friday; Saturday and Sunday are off.
final _friday = DateTime(2027, 1, 15);
const _week = WorkWeek(); // 9:30–6:30, 45 min to the bus stand

List<LeaveScenario> _plan({int maxLeaves = 2, DateTime? reachBy}) =>
    leaveScenarios(
      week: _week,
      around: _friday,
      maxLeaves: maxLeaves,
      ridesThere: _up,
      ridesBack: _down,
      budget: TripBudget.budget,
      reachBy: reachBy,
    );

void main() {
  test('the next days off: this weekend until office ends, then the next', () {
    // Thu 14 Jan 2027, then the Friday before and after office.
    DateTime next(DateTime now) => nextTimeOff(_week, now);
    expect(next(DateTime(2027, 1, 14, 12)), DateTime(2027, 1, 16));
    expect(next(DateTime(2027, 1, 15, 17)), DateTime(2027, 1, 16));
    expect(next(DateTime(2027, 1, 15, 19)), DateTime(2027, 1, 23));
    // On the weekend itself it's too late for this one.
    expect(next(DateTime(2027, 1, 16, 9)), DateTime(2027, 1, 23));
    expect(next(DateTime(2027, 1, 17, 9)), DateTime(2027, 1, 23));
  });

  test('no trip starts before now', () {
    // Friday 10 PM: the 9:30 PM bus has gone, so Saturday's rides are left.
    final late = leaveScenarios(
      week: _week,
      around: _friday,
      maxLeaves: 2,
      ridesThere: _up,
      ridesBack: _down,
      budget: TripBudget.budget,
      now: DateTime(2027, 1, 15, 22),
    );
    final possible = late.where((s) => s.feasible);
    expect(possible, isNotEmpty);
    for (final s in possible) {
      expect(s.leaveHome!.isBefore(DateTime(2027, 1, 15, 22)), isFalse);
    }
  });

  test('knows when a taxi is all there is', () {
    const taxi = TripRide(
      title: 'Taxi',
      mode: TransportMode.taxi,
      minutes: 9 * 60,
    );
    List<LeaveScenario> by(List<TripRide> up, List<TripRide> down) =>
        leaveScenarios(
          week: _week,
          around: _friday,
          maxLeaves: 1,
          ridesThere: (_) => up,
          ridesBack: (_) => down,
          budget: TripBudget.budget,
        ).where((s) => s.feasible).toList();
    expect(by([taxi], [taxi]).every((s) => s.byTaxiOnly), isTrue);
    expect(_plan().any((s) => s.byTaxiOnly), isFalse);
  });

  test('the days off: Saturday and Sunday after the Friday', () {
    final block = offBlock(_week, _friday);
    expect(block.start, DateTime(2027, 1, 16));
    expect(block.end, DateTime(2027, 1, 17));
    // 26 January is a holiday, so that week's Tuesday is off too.
    expect(_week.isWorkday(DateTime(2027, 1, 26)), isFalse);
  });

  test('weekend only: the night bus after office, home before office', () {
    final weekend = _plan().firstWhere((s) => s.leaves == 0);
    expect(weekend.label, 'Weekend only');
    expect(weekend.there!.departs, DateTime(2027, 1, 15, 21, 30));
    expect(weekend.leaveHome, DateTime(2027, 1, 15, 20, 30));
    expect(weekend.there!.arrives, DateTime(2027, 1, 16, 6, 30));
    expect(weekend.back!.departs, DateTime(2027, 1, 17, 20, 30));
    expect(weekend.homeAt, DateTime(2027, 1, 18, 6, 15));
    expect(weekend.hotelNights, 1, reason: 'Saturday night; Friday is on the bus');
    expect(weekend.sightMinutes, 22 * 60);
    expect(weekend.checkInNote, contains('check-in is usually 12 PM'));
    expect(
      weekend.officeNote,
      'Home Mon 6:15 AM, office at Mon 9:30 AM: 3 h 15 min to freshen up, '
      'after a night on the road.',
    );
    // Fares 1200 + 1200, one night ₹400–900, two days ₹600–1200 each.
    expect(weekend.costPerPerson, (2400 + 400 + 1200, 2400 + 900 + 2400));
    expect(weekend.costComplete, isTrue);
    // Two 9-hour night buses (2 × 30), then office 3 h after getting home.
    expect(weekend.fatigue, 85);
  });

  test('Monday off: back on Monday night, one leave, more time there', () {
    final monday = _plan().firstWhere((s) => s.label == '+ Mon off');
    expect(monday.leaves, 1);
    expect(monday.back!.departs, DateTime(2027, 1, 18, 20, 30));
    expect(monday.sightMinutes, greaterThan(30 * 60));
    expect(
      forChoice(_plan(), LeaveChoice.dayAfter).map((s) => s.label),
      ['+ Mon off'],
    );
  });

  test('a Friday leave the night bus doesn\'t need is no leave', () {
    // Leaving Thursday night uses Friday; nothing is named "+ Fri off" with
    // 0 leaves, and every label matches its leaves.
    for (final s in _plan()) {
      if (s.label == 'Weekend only') expect(s.leaves, 0);
      if (s.label == '+ Fri off') expect(s.leavesBefore, 1);
      if (s.label == '+ Fri & Mon off') {
        expect((s.leavesBefore, s.leavesAfter), (1, 1));
      }
    }
  });

  test('scores rank the ways and three picks come out', () {
    final all = _plan();
    expect(all.first.score, greaterThanOrEqualTo(all.last.score));
    for (final s in all) {
      expect(s.score, inInclusiveRange(0, 100));
      expect(s.why, isNotEmpty);
    }
    final picks = pickThree(all);
    expect(picks.best, isNotNull);
    expect(picks.fewestLeaves!.leaves, 0);
    expect(picks.cheapest, isNotNull);
  });

  test('no leaves allowed: only the weekend', () {
    final all = _plan(maxLeaves: 0);
    expect(all.map((s) => s.leaves).toSet(), {0});
  });

  test('reach by Saturday 6 AM: needs Friday, takes the latest that makes it', () {
    final reach = DateTime(2027, 1, 16, 6);
    final weekend = _plan(reachBy: reach).firstWhere(
      (s) => s.label == 'Weekend only' || !s.feasible,
    );
    expect(weekend.feasible, isFalse);
    final ways = waysToArriveBy(
      reachBy: reach,
      week: _week,
      ridesThere: _up,
    );
    expect(ways.first.ride.departs, DateTime(2027, 1, 15, 7));
    expect(ways.first.duringOffice, isTrue);
    expect(ways[1].ride.departs, DateTime(2027, 1, 14, 21, 30));
    expect(ways[1].duringOffice, isFalse);
  });

  test('more time on the road than there scores under 50', () {
    const longUp = TripRide(
      title: 'Long bus',
      mode: TransportMode.bus,
      departs: 20 * 60,
      minutes: 22 * 60,
      fareInr: 900,
    );
    const shortDown = TripRide(
      title: 'Bus home',
      mode: TransportMode.bus,
      departs: 20 * 60,
      minutes: 10 * 60,
      fareInr: 900,
    );
    final all = leaveScenarios(
      week: _week,
      around: _friday,
      maxLeaves: 0,
      ridesThere: (_) => const [longUp],
      ridesBack: (_) => const [shortDown],
    );
    expect(all.single.score, lessThan(50));
    expect(all.single.why.first, 'More time on the road than at the place');
  });

  test('a taxi leaves when you do, never at night, and is shared by four', () {
    const taxi = TripRide(
      title: 'Taxi',
      mode: TransportMode.taxi,
      minutes: 8 * 60,
      fareInr: 8000,
      fareMaxInr: 10000,
      perCar: true,
    );
    expect(taxi.farePerPerson(4), (2000, 2500));
    expect(taxi.farePerPerson(5), (3200, 4000), reason: 'two cars');
    final s = leaveScenarios(
      week: _week,
      around: _friday,
      maxLeaves: 0,
      ridesThere: (_) => const [taxi],
      ridesBack: (_) => const [taxi],
    ).single;
    // Free at 6:30 PM Friday: leaves then (before 9 PM), home Sunday 9 PM.
    expect(s.there!.departs, DateTime(2027, 1, 15, 18, 30));
    expect(s.homeAt, DateTime(2027, 1, 17, 21));
  });

  test('your work week is kept as you set it', () {
    final week = const WorkWeek().copyWith(
      offDays: {DateTime.sunday},
      officeStart: 10 * 60,
      holidays: {DateTime(2027, 3, 22)},
    );
    final back = WorkWeek.fromJson(week.toJson());
    expect(back.offDays, {DateTime.sunday});
    expect(back.officeStart, 600);
    expect(back.isWorkday(DateTime(2027, 3, 22)), isFalse);
    expect(back.isWorkday(DateTime(2027, 3, 20)), isTrue, reason: 'Saturday');
  });
}
