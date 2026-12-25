import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/locations/domain/location.dart';
import 'package:real_world_exploration/features/planner/domain/day_feasibility.dart';
import 'package:real_world_exploration/features/planner/domain/must_visit.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';

ExploreLocation _place(String name, double lat, double lng) => ExploreLocation(
  id: name,
  name: name,
  description: '',
  latitude: lat,
  longitude: lng,
  category: LocationCategory.heritage,
);

TripStop _stop(String name, double lat, double lng, {int minutes = 60}) =>
    TripStop(
      id: name,
      placeName: name,
      description: '',
      timeSlot: 'Morning',
      durationMinutes: minutes,
      latitude: lat,
      longitude: lng,
      category: 'heritage',
    );

TripPlan _plan(List<List<TripStop>> days, {List<String> must = const []}) =>
    TripPlan(
      id: 't',
      title: 'Hampi',
      destination: 'Hampi',
      daysCount: days.length,
      createdAt: DateTime(2026, 12, 24),
      mustVisit: must,
      days: [
        for (final (i, stops) in days.indexed)
          TripDayPlan(dayNumber: i + 1, title: 'Day', stops: stops),
      ],
    );

void main() {
  test('names match loosely, but never on a short word', () {
    expect(samePlaceName('Kamru Fort', 'Kamru Fort, Sangla'), isTrue);
    expect(samePlaceName('vittala temple', 'The Vittala Temple'), isTrue);
    expect(samePlaceName('Fort', 'Kamru Fort'), isFalse);
    expect(samePlaceName('', 'Kamru Fort'), isFalse);
  });

  test('must-see places go first and the rest keep their order', () {
    final places = [
      _place('Lotus Mahal', 15.32, 76.47),
      _place('Vittala Temple', 15.34, 76.48),
      _place('Virupaksha Temple', 15.33, 76.46),
    ];
    expect(
      [
        for (final p in mustVisitFirst(places, ['virupaksha temple'])) p.name,
      ],
      ['Virupaksha Temple', 'Lotus Mahal', 'Vittala Temple'],
    );
    expect(mustVisitFirst(places, const []), same(places));
  });

  test('one the plan left out joins the nearest day', () {
    final plan = _plan([
      [_stop('Lotus Mahal', 15.32, 76.47)],
      [_stop('Badami Caves', 15.92, 75.68)],
    ]);
    var n = 0;
    final full = withMustVisit(
      plan,
      ['Vittala Temple'],
      [_place('Vittala Temple', 15.34, 76.48)],
      newId: () => 'new${n++}',
    );
    expect(full.days.first.stops.map((s) => s.placeName), [
      'Lotus Mahal',
      'Vittala Temple',
    ]);
    expect(full.days.last.stops, hasLength(1));
    // Already in: nothing to add.
    expect(
      withMustVisit(
        full,
        ['Vittala Temple'],
        [_place('Vittala Temple', 15.34, 76.48)],
        newId: () => 'x',
      ).days.first.stops,
      hasLength(2),
    );
  });

  test('one that is not on the map is named, not dropped silently', () {
    final plan = _plan(
      [
        [_stop('Lotus Mahal', 15.32, 76.47)],
      ],
      must: ['Lotus Mahal', 'Vitala Tempel'],
    );
    expect(missingMustVisit(plan), ['Vitala Tempel']);
    expect(
      missingMustVisitNotes(plan).single,
      startsWith('Vitala Tempel: not found near Hampi.'),
    );
  });

  test('a day that is too long loses the other places first', () {
    final day = TripDayPlan(
      dayNumber: 1,
      title: 'Long',
      stops: [
        _stop('Must See', 15.30, 76.40, minutes: 180),
        for (var i = 0; i < 6; i++)
          _stop('Other $i', 15.31 + i / 100, 76.41, minutes: 180),
      ],
    );
    final fix = autoFixDay(day, const DayContext(mustVisit: ['Must See']));
    expect(fix.movedOut, isNotEmpty);
    expect(fix.day.stops.map((s) => s.placeName), contains('Must See'));
  });

  test('the choices survive saving', () {
    final plan = _plan(
      [
        [_stop('Lotus Mahal', 15.32, 76.47)],
      ],
      must: ['Lotus Mahal'],
    ).copyWith(leaveAfter: 18 * 60, homeBy: 1920);
    final back = TripPlan.fromJson(plan.toJson());
    expect(back.mustVisit, ['Lotus Mahal']);
    expect(back.leaveAfter, 18 * 60);
    expect(back.homeBy, 1920);
  });
}
