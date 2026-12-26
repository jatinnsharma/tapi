import 'package:latlong2/latlong.dart';

import 'flights.dart';
import 'travel_areas.dart';

// How to get from one place to another on a date, anywhere in India: whether
// the road is open, whether buses run, and which airports have a flight. What
// can't be used that day isn't offered, and the reason is kept to show.

/// Whether [p] is in the hills, where 100 km takes most of a day. A rough
/// line along the foot of the Himalaya, Sikkim and Arunachal: only for
/// guessing hours.
bool inHills(LatLng p) {
  final lat = p.latitude;
  final lng = p.longitude;
  const foot = [
    (74.9, 32.75),
    (76.0, 31.95),
    (76.9, 31.0),
    (78.0, 30.4),
    (79.4, 29.35),
    (80.4, 28.95),
  ];
  if (lng >= 73.9 && lng < foot.first.$1) return lat > 32.9;
  for (var i = 1; i < foot.length; i++) {
    final (x1, y1) = foot[i - 1];
    final (x2, y2) = foot[i];
    if (lng >= x1 && lng <= x2) {
      return lat > y1 + (y2 - y1) * (lng - x1) / (x2 - x1);
    }
  }
  if (lng > 88 && lng < 89) return lat > 26.85;
  return lng >= 91.6 && lng <= 97.4 && lat > 27.3;
}

/// Hours by road or rail between two places, roughly: the straight line made
/// longer for bends, slower in the hills.
double roughGroundHours(LatLng a, LatLng b) {
  final km = straightKm(a, b);
  if (km < 3) return 0.2;
  // A long way across the plains to the hills is only partly hill road.
  final hilly = inHills(a) || inHills(b);
  final hillKm = !hilly
      ? 0.0
      : inHills(a) && inHills(b)
      ? km
      : (km * 0.7).clamp(0, 130).toDouble();
  return 0.3 + hillKm * 1.7 / 32 + (km - hillKm) * 1.3 / 60;
}

/// "about 5 hours", "about 1½ hours", "about 40 minutes".
String roughHoursText(double hours) {
  if (hours < 0.9) return 'about ${(hours * 6).ceil() * 10} minutes';
  final halves = (hours * 2).round();
  if (hours >= 10 || halves.isEven) {
    final h = hours.round();
    return 'about $h hour${h == 1 ? '' : 's'}';
  }
  return 'about ${halves ~/ 2}½ hours';
}

class WaysThere {
  const WaysThere({
    required this.day,
    required this.km,
    required this.road,
    this.flights = const [],
    this.closed = const [],
    this.area,
    this.permits = const [],
    this.groundHours = 0,
  });

  final DateTime day;

  /// As the crow flies.
  final double km;
  final RoadCheck road;
  final List<FlightWay> flights;

  /// Temples at the destination that are shut on the day, in words.
  final List<String> closed;

  /// The area the destination is in (Ladakh).
  final TravelArea? area;
  final List<String> permits;
  final double groundHours;

  /// Whether the app may offer a bus at all.
  bool get busesRun => road.buses.usable;

  /// The flight to look at first; null when none goes that day.
  FlightWay? get flight =>
      flights.where((f) => f.fliesOn(day) != false).firstOrNull;

  /// Whether to suggest flying: the road is no use, or it saves a good part
  /// of the day.
  bool get flyFirst {
    final fly = flight;
    return fly != null && (!road.usable || fly.hours < groundHours - 2.5);
  }

  /// The suggested way's hours, roughly; null when nothing gets there.
  double? get bestHours => flyFirst
      ? flight!.hours
      : road.usable
      ? groundHours
      : null;

  /// Whether anything needs saying beyond "take the bus".
  bool get hasNews =>
      road.state != WayState.open ||
      road.buses != WayState.open ||
      road.notes.isNotEmpty ||
      closed.isNotEmpty ||
      permits.isNotEmpty;

  /// Going up fast to somewhere high: days to rest first.
  int get restDays => area?.restDays ?? 0;

  /// "Winter weather can cancel Leh flights: keep a spare day…"
  String? get spareDay =>
      area != null && area!.spareDayMonths.contains(day.month)
      ? area!.spareDayNote
      : null;
}

/// The ways from [from] to [to] on [day]. [toName] and [toState] are for
/// permits and temples. With [anyDay] only the month of [day] counts: no
/// date is chosen yet, so a flight on some weekdays will do.
WaysThere waysThere(
  TravelAreas areas,
  FlightNetwork flights,
  LatLng from,
  LatLng to,
  DateTime day, {
  String toName = '',
  String? toState,
  bool anyDay = false,
  int take = 3,
}) {
  final date = DateTime(day.year, day.month, day.day);
  final km = straightKm(from, to);
  final road = areas.roadBetween(from, to, date);
  final fly = km < 200 && road.usable
      ? const <FlightWay>[]
      : flights.ways(
          from,
          to,
          date,
          take: take,
          anyDay: anyDay,
          groundHours: roughGroundHours,
          roadShut: !road.usable,
          reachable: (place, airport) =>
              areas.roadBetween(place, airport, date).usable,
        );
  final area = areas.at(to);
  return WaysThere(
    day: date,
    km: km,
    road: road,
    flights: fly,
    area: area,
    closed: closedOn(areas, date, at: to, name: toName),
    permits: areas.contains(from, to)
        ? const []
        : areas.permitsFor(at: to, state: toState),
    groundHours: roughGroundHours(from, to),
  );
}

/// Temples shut on [day] at [at], or named in [name].
List<String> closedOn(
  TravelAreas areas,
  DateTime day, {
  LatLng? at,
  String name = '',
}) => [
  for (final place in areas.closedPlaces)
    if ((at != null && place.isAt(at)) || place.isNamed(name))
      if (!place.gate.stateOn(day).usable) place.gate.describe(day),
];

extension on TravelAreas {
  /// Whether both ends are in the same area with a permit: no news then.
  bool contains(LatLng a, LatLng b) {
    final here = at(b);
    return here != null && here.contains(a);
  }
}
