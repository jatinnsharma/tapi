import 'dart:math' as math;

import '../../transit/domain/flights.dart';
import '../../transit/domain/travel_areas.dart';
import '../../transit/domain/ways_there.dart';
import 'trip_party.dart';

export 'trip_party.dart';

// People starting from different cities: where to meet, how each gets there,
// and how each gets home.

/// Closer than this counts as the same place.
const _samePlaceKm = 25.0;

/// Whether two places are near enough to be one.
bool isSameTown(MeetPlace a, MeetPlace b) =>
    straightKm(a.at, b.at) < _samePlaceKm;

/// How one starter reaches the meeting place.
class StarterWay {
  const StarterWay(this.who, this.ways);

  final TripStarter who;
  final WaysThere ways;

  bool get alreadyThere => ways.km < _samePlaceKm;

  /// Rough hours to get there; null when nothing the app knows goes.
  double? get hours => alreadyThere ? 0 : ways.bestHours;

  /// "Already there", "Fly Mumbai → Delhi, about 5½ hours door to door", or
  /// "Bus, train or car, about 5 hours".
  String get text => wayText(ways, there: alreadyThere);
}

/// The way to suggest in a line.
String wayText(WaysThere ways, {bool there = false}) {
  if (there) return 'Already there';
  final hours = ways.bestHours;
  if (hours == null) return 'No way there on this date that the app knows';
  if (ways.flyFirst) {
    return 'Fly ${ways.flight!.route}, ${roughHoursText(hours)} door to door';
  }
  return '${ways.busesRun ? 'Train, bus or car' : 'Taxi or own car'}, '
      '${roughHoursText(hours)}';
}

/// One place to meet, with everyone's way there and the way on together.
class MeetChoice {
  const MeetChoice({
    required this.place,
    required this.starters,
    required this.onward,
    required this.atDestination,
    this.bigAirport = false,
  });

  final MeetPlace place;
  final List<StarterWay> starters;

  /// From the meeting place to the destination, together.
  final WaysThere onward;
  final bool atDestination;
  final bool bigAirport;

  /// Whether everyone can get there and on to the destination that day.
  bool get works =>
      starters.every((s) => s.hours != null) &&
      (atDestination || onward.bestHours != null);

  /// The longest anyone travels in all, in hours.
  double get longest =>
      starters.map((s) => s.hours ?? 99).fold(0.0, math.max) +
      (atDestination ? 0 : onward.bestHours ?? 99);

  double get _average =>
      starters.map((s) => s.hours ?? 99).fold(0.0, (a, b) => a + b) /
          math.max(1, starters.length) +
      (atDestination ? 0 : onward.bestHours ?? 99);

  /// Whether someone starts here.
  bool get isHome => starters.any((s) => s.alreadyThere);

  /// Lower is better: the longest journey first, then everyone's. A third
  /// city costs a little for the extra stop, and more when it isn't a big
  /// airport, with fewer flights to fall back on. So does a flight on whose
  /// days aren't known.
  double get _score =>
      longest +
      _average / 2 +
      (atDestination || isHome ? 0 : 2) +
      (atDestination || isHome || bigAirport ? 0 : 4) +
      (onward.flyFirst && onward.flight!.fliesOn(onward.day) == null ? 1 : 0);

  /// "Fly together Chandigarh → Leh. Direct: IndiGo."
  String get onwardText =>
      atDestination ? 'Everyone comes straight here' : wayText(onward);
}

/// Works out [place] as somewhere to meet. People get there the day before
/// setting off together on [day], so one late train or flight doesn't lose
/// the next; to the destination itself they come on the day. With [anyDay]
/// only the month counts, as no date is chosen yet.
MeetChoice meetAt(
  MeetPlace place,
  List<TripStarter> starters,
  MeetPlace destination,
  DateTime day, {
  required TravelAreas areas,
  required FlightNetwork flights,
  bool anyDay = false,
}) {
  final atDestination = isSameTown(place, destination);
  final reach = atDestination
      ? day
      : DateTime(day.year, day.month, day.day - 1);
  return MeetChoice(
    place: place,
    atDestination: atDestination,
    bigAirport: flights.airports.values.any(
      (a) =>
          straightKm(a.at, place.at) < _samePlaceKm * 2 && flights.isBig(a.id),
    ),
    starters: [
      for (final s in starters)
        if (s.at case final at?)
          StarterWay(
            s,
            waysThere(
              areas,
              flights,
              at,
              place.at,
              reach,
              toName: place.name,
              anyDay: anyDay,
            ),
          ),
    ],
    onward: waysThere(
      areas,
      flights,
      place.at,
      destination.at,
      day,
      toName: destination.name,
      anyDay: anyDay,
    ),
  );
}

/// Up to [take] places to meet, best first: one of the starting cities, an
/// airport city both can reach that flies on to the destination, or the
/// destination itself (always offered when it can be reached).
List<MeetChoice> suggestMeetPlaces(
  List<TripStarter> starters,
  MeetPlace destination,
  DateTime day, {
  required TravelAreas areas,
  required FlightNetwork flights,
  bool anyDay = false,
  int take = 3,
}) {
  final located = [
    for (final s in starters)
      if (s.at != null) s,
  ];
  if (located.length < 2) return const [];

  final places = <MeetPlace>[
    for (final s in located)
      MeetPlace(name: s.city, latitude: s.latitude!, longitude: s.longitude!),
  ];
  // Airport cities that don't take anyone far out of the way.
  final direct = located
      .map((s) => straightKm(s.at!, destination.at))
      .reduce(math.max);
  for (final a in flights.airports.values) {
    final onward = straightKm(a.at, destination.at);
    // The destination's own airport: they may as well meet there.
    if (onward < 100) continue;
    final far = located.any((s) {
      final reach = straightKm(s.at!, a.at);
      // Nor further than the whole way there: from Chandigarh nobody goes to
      // Jaipur to meet for Manali.
      return reach + onward > math.max(direct * 1.3, 600) ||
          reach > straightKm(s.at!, destination.at);
    });
    if (far) continue;
    // Only cities with a direct flight on, or a short way by road.
    final ends = flights.near(
      destination.at,
      take: 2,
      reachable: (p) => areas.roadBetween(destination.at, p, day).usable,
    );
    final flies = ends.any(
      (e) => flights.between(a.id, e.$1.id)?.runsIn(day.month) ?? false,
    );
    if (!flies && onward > 350) continue;
    places.add(
      MeetPlace(
        name: a.city.split(' (').first,
        latitude: a.at.latitude,
        longitude: a.at.longitude,
      ),
    );
  }

  MeetChoice work(MeetPlace p) => meetAt(
    p,
    located,
    destination,
    day,
    areas: areas,
    flights: flights,
    anyDay: anyDay,
  );
  final choices =
      [for (final p in places) work(p)].where((c) => c.works).toList()
        ..sort((a, b) => a._score.compareTo(b._score));

  final picked = <MeetChoice>[];
  void add(MeetChoice c) {
    if (picked.every(
      (o) => straightKm(o.place.at, c.place.at) > _samePlaceKm * 2,
    )) {
      picked.add(c);
    }
  }

  final there = work(destination);
  final room = there.works ? take - 1 : take;
  // Someone's own city is always worth a look: no one new to host.
  final home = choices.where((c) => c.isHome && !c.atDestination).firstOrNull;
  if (home != null) add(home);
  for (final c in choices) {
    if (picked.length >= room) break;
    if (c.atDestination) continue;
    add(c);
  }
  if (there.works) picked.add(there);
  return picked..sort((a, b) => a._score.compareTo(b._score));
}

/// The city the journey planned as one starts from: the meeting place, or
/// the first person's own city when they meet at the destination or haven't
/// picked a place.
String? startOfJourney(
  List<TripStarter> starters,
  MeetPlace? meet,
  MeetPlace? destination,
) {
  final own = starters.firstOrNull?.city;
  if (starters.length < 2 || meet == null) return own;
  if (destination != null && isSameTown(meet, destination)) return own;
  return meet.name;
}
