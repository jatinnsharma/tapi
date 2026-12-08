import '../../planner/domain/trip_plan.dart';
import 'verified_place.dart';

/// Matches each stop of [day] to the verified places: a match takes the
/// data's name, position, hours, fee and visit time (the AI's guesses are
/// dropped) and a trust label; a stop in an area the data covers with no
/// match is an "AI suggestion". Outside the covered areas stops are left
/// unlabelled, as there's nothing to check them against.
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
    return covered ? stop.copyWith(trust: StopTrust.ai) : stop;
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
