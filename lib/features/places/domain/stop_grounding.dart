import 'package:latlong2/latlong.dart';

import '../../planner/domain/trip_plan.dart';
import 'verified_place.dart';

/// Matches each stop of [day] to the verified places: a match takes the
/// data's name, position, hours, fee and visit time (the AI's guesses are
/// dropped) and a trust label; a stop in an area the data covers with no
/// match is "on the map" when it has a map id, else an "AI suggestion".
/// Outside the covered areas stops are left unlabelled, as there's nothing
/// to check them against.
TripDayPlan groundDay(
  TripDayPlan day,
  PlaceCatalog catalog, {
  double coverageKm = 30,
}) {
  if (catalog.isEmpty) return day;
  return day.copyWith(
    stops: [for (final stop in day.stops) groundStop(stop, catalog, coverageKm: coverageKm)],
  );
}

/// The same place twice: one verified place (the AI's "Kashi Vishwanath
/// Corridor" and "Kashi Vishwanath Temple" both match it), or the same
/// name, or two stops within 30 m of each other.
String _placeKey(TripStop s) =>
    s.verifiedPlaceId ?? s.placeName.trim().toLowerCase();

bool _samePlace(TripStop a, TripStop b) {
  if (_placeKey(a) == _placeKey(b)) return true;
  if (!a.hasValidCoordinates || !b.hasValidCoordinates) return false;
  return const Distance().as(LengthUnit.Meter, a.coordinates, b.coordinates) <
      30;
}

/// [days] with each place kept once: a stop that repeats one earlier in
/// the trip (or in [elsewhere], the other days when one day is redone) is
/// dropped (it's the same place, so nothing is lost). Done stops stay.
List<TripDayPlan> dropRepeatedStops(
  List<TripDayPlan> days, {
  List<TripStop> elsewhere = const [],
}) {
  final seen = <TripStop>[...elsewhere];
  return [
    for (final day in days)
      () {
        final kept = <TripStop>[];
        for (final stop in day.stops) {
          if (!stop.isCompleted && seen.any((s) => _samePlace(s, stop))) {
            continue;
          }
          kept.add(stop);
          seen.add(stop);
        }
        return kept.length == day.stops.length
            ? day
            : day.copyWith(stops: kept);
      }(),
  ];
}

TripStop groundStop(
  TripStop stop,
  PlaceCatalog catalog, {
  double coverageKm = 30,
}) {
  final point = stop.hasValidCoordinates ? stop.coordinates : null;
  final place = catalog.match(stop.placeName, near: point);
  if (place == null) {
    final covered =
        point != null && catalog.near(point, km: coverageKm).isNotEmpty;
    if (!covered) return stop;
    final id = stop.placeId ?? '';
    return stop.copyWith(
      trust: id.startsWith('osm-') || id.startsWith('wiki-')
          ? StopTrust.map
          : StopTrust.ai,
    );
  }
  return stop.copyWith(
    placeName: place.name,
    latitude: place.latitude,
    longitude: place.longitude,
    openingHours: place.openingHours,
    durationMinutes: place.visitMinutes,
    verifiedPlaceId: place.id,
    trust: place.trust,
    entryFeeInr: place.entryFeeInr,
    tip: stop.tip ?? place.tip,
  );
}

/// The verified places for an AI prompt, near [destination], with the rule
/// that stops in this area come only from the list. Empty when the data
/// doesn't cover the destination.
String placesPromptSection(List<VerifiedPlace> nearby) {
  if (nearby.isEmpty) return '';
  return [
    '',
    'VERIFIED PLACES in this area (checked hours, fees and visit times):',
    for (final p in nearby.take(30)) PlaceCatalog.describeForPrompt(p),
    '8. For stops in this area use ONLY places from this list, with their exact names and coordinates. Do not invent places, hours or fees. If the traveller needs something the list lacks (a meal, a cafe), it is fine to add it, but keep it to one or two a day.',
  ].join('\n');
}
