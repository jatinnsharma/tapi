import 'package:latlong2/latlong.dart';

import '../../locations/domain/location.dart';
import '../../places/domain/verified_place.dart';
import 'trip_plan.dart';

// The places a traveller says they must see: put in the plan first, kept
// when a day has to lose a stop, and named when they still don't fit.

const Distance _distance = Distance();

/// Whether [a] and [b] name the same place: equal, or one inside the other
/// ("Kamru Fort" and "Kamru Fort, Sangla"), ignoring case and "the".
bool samePlaceName(String a, String b) {
  final x = PlaceCatalog.normalize(a);
  final y = PlaceCatalog.normalize(b);
  if (x.isEmpty || y.isEmpty) return false;
  if (x == y) return true;
  final (short, long) = x.length <= y.length ? (x, y) : (y, x);
  return short.length >= 5 && ' $long '.contains(' $short ');
}

/// Whether [name] is one of the [wanted] places.
bool isMustVisit(String name, List<String> wanted) =>
    wanted.any((w) => samePlaceName(w, name));

/// The place [name] means among [places]: the same name first, else the
/// first that contains it.
ExploreLocation? findPlace(String name, List<ExploreLocation> places) {
  final q = PlaceCatalog.normalize(name);
  if (q.isEmpty) return null;
  for (final p in places) {
    if (PlaceCatalog.normalize(p.name) == q) return p;
  }
  for (final p in places) {
    if (samePlaceName(p.name, name)) return p;
  }
  return null;
}

/// [places] with the [wanted] ones first, so the planner uses them before it
/// runs out of time. The rest keep their order.
List<ExploreLocation> mustVisitFirst(
  List<ExploreLocation> places,
  List<String> wanted,
) {
  if (wanted.isEmpty) return places;
  final first = <ExploreLocation>[];
  for (final w in wanted) {
    final p = findPlace(w, places);
    if (p != null && !first.contains(p)) first.add(p);
  }
  return [
    ...first,
    for (final p in places)
      if (!first.contains(p)) p,
  ];
}

/// [plan] with every [wanted] place it left out added to the day that is
/// already nearest to it, when it's among [places]. The day is checked
/// afterwards like any other, so it may still move or not fit.
TripPlan withMustVisit(
  TripPlan plan,
  List<String> wanted,
  List<ExploreLocation> places, {
  required String Function() newId,
}) {
  if (wanted.isEmpty || plan.days.isEmpty) return plan;
  final days = [...plan.days];
  for (final name in wanted) {
    final there = days.any(
      (d) => d.stops.any((s) => samePlaceName(s.placeName, name)),
    );
    if (there) continue;
    final place = findPlace(name, places);
    if (place == null) continue;
    final at = LatLng(place.latitude, place.longitude);
    double away(TripDayPlan day) {
      final near = [
        for (final s in day.stops)
          if (s.hasValidCoordinates) _distance(at, s.coordinates),
      ];
      // An empty day is free: as good as a stop 5 km away.
      return near.isEmpty ? 5000 : near.reduce((a, b) => a < b ? a : b);
    }

    var best = 0;
    for (var i = 1; i < days.length; i++) {
      if (away(days[i]) < away(days[best])) best = i;
    }
    days[best] = days[best].copyWith(
      stops: [
        ...days[best].stops,
        TripStop(
          id: newId(),
          placeName: place.name,
          description: place.description.isNotEmpty
              ? place.description
              : 'One of your must-see places.',
          timeSlot: 'Afternoon',
          durationMinutes: 75,
          latitude: place.latitude,
          longitude: place.longitude,
          category: place.category.name,
          placeId: place.id,
          xpReward: place.xpReward,
        ),
      ],
    );
  }
  return plan.copyWith(days: days);
}

/// The places the traveller asked for that no day of [plan] visits.
List<String> missingMustVisit(TripPlan plan) => [
  for (final name in plan.mustVisit)
    if (!plan.days.any(
      (d) => d.stops.any(
        (s) =>
            samePlaceName(s.placeName, name) ||
            (s.verifiedPlaceId != null &&
                samePlaceName(s.verifiedPlaceId!.replaceAll('-', ' '), name)),
      ),
    ))
      name,
];

/// Why each missing place isn't in [plan], one line each: the reason the
/// planner worked out, or that it isn't on the map.
List<String> missingMustVisitNotes(TripPlan plan) => [
  for (final name in missingMustVisit(plan))
    switch (plan.notInPlan
        .where((p) => samePlaceName(p.name, name))
        .firstOrNull) {
      final p? => '$name: ${p.detail.isEmpty ? p.reason.label : p.detail}',
      null =>
        '$name: not found near ${plan.destination}. Check the spelling, or '
            'whether it is close enough for this trip.',
    },
];
