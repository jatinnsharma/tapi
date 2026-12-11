import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/places/domain/stop_grounding.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';

TripStop _stop(
  String id,
  String name, {
  String? verified,
  double lat = 25.3109,
  double lng = 83.0107,
  bool done = false,
}) => TripStop(
  id: id,
  placeName: name,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: 90,
  latitude: lat,
  longitude: lng,
  category: 'temple',
  verifiedPlaceId: verified,
  isCompleted: done,
);

TripDayPlan _day(int n, List<TripStop> stops) =>
    TripDayPlan(dayNumber: n, title: 'Day $n', stops: stops);

void main() {
  test('two names for one verified place: kept once in a day', () {
    final days = dropRepeatedStops([
      _day(5, [
        _stop('a', 'Kashi Vishwanath Temple', verified: 'varanasi-kashi-vishwanath'),
        _stop('b', 'Kashi Vishwanath Temple', verified: 'varanasi-kashi-vishwanath'),
      ]),
    ]);
    expect(days.single.stops.map((s) => s.id), ['a']);
  });

  test('a place from an earlier day is not planned again', () {
    final days = dropRepeatedStops([
      _day(1, [_stop('a', 'Kashi Vishwanath Temple', verified: 'kv')]),
      _day(2, [
        _stop('b', 'Kashi Vishwanath Temple', verified: 'kv'),
        _stop('c', 'Assi Ghat', lat: 25.2867, lng: 83.0068),
      ]),
    ]);
    expect(days[1].stops.map((s) => s.id), ['c']);
  });

  test('same spot under another name (within 30 m) counts as the same', () {
    final days = dropRepeatedStops([
      _day(1, [
        _stop('a', 'Kashi Vishwanath Corridor'),
        _stop('b', 'Vishwanath Gali', lat: 25.31095, lng: 83.01072),
        _stop('c', 'Dashashwamedh Ghat', lat: 25.3069, lng: 83.0104),
      ]),
    ]);
    expect(days.single.stops.map((s) => s.id), ['a', 'c']);
  });

  test('a redone day skips places on the other days; done stops stay', () {
    final days = dropRepeatedStops(
      [
        _day(3, [
          _stop('x', 'Kashi Vishwanath Temple', verified: 'kv', done: true),
          _stop('y', 'Sarnath', lat: 25.3811, lng: 83.0228),
        ]),
      ],
      elsewhere: [
        _stop('a', 'Kashi Vishwanath Temple', verified: 'kv'),
        _stop('b', 'Sarnath', lat: 25.3811, lng: 83.0228),
      ],
    );
    expect(days.single.stops.map((s) => s.id), ['x']);
  });
}
