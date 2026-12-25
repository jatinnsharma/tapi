import 'package:latlong2/latlong.dart';

import '../../notifications/domain/trip_alerts.dart';
import '../../planner/domain/trip_leg.dart';
import '../../planner/domain/trip_plan.dart';
import 'route_modes.dart';
import 'transit.dart';
import 'transit_index.dart';

// What Home shows about getting around: the trip's next ride, and what
// leaves the traveller's town next, by any kind of transport. Only times
// from the saved trip or the bundled timetables.

/// The trip's next bus, train, flight or shared jeep.
class NextRide {
  const NextRide(this.leg, this.departs);

  final TripLeg leg;
  final DateTime departs;
}

/// The first timed ride of [plan] still to leave after [now]: the journey
/// there, the rides within its days, then the way home. Null without trip
/// dates, or when every ride has gone.
NextRide? nextRideFor(TripPlan plan, DateTime now) {
  NextRide? next;
  for (final (:leg, :departs) in tripRides(plan)) {
    if (!leg.mode.isScheduled || !departs.isAfter(now)) continue;
    if (next == null || departs.isBefore(next.departs)) {
      next = NextRide(leg, departs);
    }
  }
  return next;
}

/// A town with transport in the app's timetables: a bus stop, a place with
/// trains or flights near it, or both.
class TransportTown {
  const TransportTown(this.name, {this.stop, this.place});

  final String name;
  final TransitStop? stop;
  final TravelPlace? place;

  LatLng get location => stop?.location ?? place!.location;
}

/// Every town in the timetables, by name. A bus stop and a place with the
/// same name are one town.
List<TransportTown> transportTowns(
  TransitIndex index,
  RouteModesCatalog catalog,
) {
  final towns = <String, TransportTown>{};
  for (final stop in index.stops.values) {
    if (stop.roadside) continue;
    towns.putIfAbsent(
      stop.town.toLowerCase(),
      () => TransportTown(
        stop.town,
        stop: stop,
        place: catalog.places
            .where((p) => p.name.toLowerCase() == stop.town.toLowerCase())
            .firstOrNull,
      ),
    );
  }
  for (final place in catalog.places) {
    towns.putIfAbsent(
      place.name.toLowerCase(),
      () => TransportTown(place.name, place: place),
    );
  }
  return towns.values.toList()..sort((a, b) => a.name.compareTo(b.name));
}

/// The town whose departures Home shows: the one [picked], else the nearest
/// to [here] within [maxKm], else where the trip starts ([from]). Null when
/// none of these is in the timetables, so nobody sees another city's times
/// as theirs.
TransportTown? homeTownFor(
  List<TransportTown> towns, {
  String? picked,
  LatLng? here,
  String? from,
  double maxKm = 40,
}) {
  TransportTown? named(String? name) {
    final wanted = name?.trim().toLowerCase();
    if (wanted == null || wanted.isEmpty) return null;
    return towns.where((t) => t.name.toLowerCase() == wanted).firstOrNull ??
        towns
            .where((t) => t.stop?.aliases.contains(wanted) ?? false)
            .firstOrNull;
  }

  final chosen = named(picked);
  if (chosen != null) return chosen;
  if (here != null) {
    const distance = Distance();
    TransportTown? nearest;
    var best = maxKm * 1000;
    for (final t in towns) {
      final metres = distance(here, t.location).toDouble();
      if (metres <= best) {
        nearest = t;
        best = metres;
      }
    }
    // Somewhere the timetables don't cover: say so, don't show the trip's
    // starting city as if it were here.
    return nearest;
  }
  return named(from);
}

/// Something leaving soon: a bus, shared jeep, train or flight.
class Departure {
  const Departure({
    required this.id,
    required this.mode,
    required this.to,
    required this.name,
    required this.departs,
    required this.boardAt,
    this.fareInr,
    this.unsure = false,
    this.stationKm = 0,
    this.fromStopId,
    this.toStopId,
  });

  final String id;
  final TransportMode mode;

  /// The end of its route.
  final String to;

  /// "HRTC Himmani", "Shatabdi".
  final String name;
  final DateTime departs;
  final String boardAt;
  final int? fareInr;

  /// The time isn't confirmed.
  final bool unsure;

  /// Road kilometres from the town to where it leaves (Ambala Cantt, 46 km
  /// from Chandigarh).
  final int stationKm;

  /// Timetable stops, to open the full list; null for trains and flights.
  final String? fromStopId;
  final String? toStopId;
}

/// What leaves [town] next after [now], one row a service, soonest first:
/// today's run if it's still to come, else the next day it runs. Trains and
/// flights leave from stations within [maxStationKm] by road.
List<Departure> nextDepartures(
  TransitIndex index,
  RouteModesCatalog catalog,
  TransportTown town,
  DateTime now, {
  int limit = 5,
  double maxStationKm = 60,
}) {
  DateTime at(int day, int minute) => DateTime(
    now.year,
    now.month,
    now.day + day,
    (minute % 1440) ~/ 60,
    minute % 60,
  );

  final out = <Departure>[];
  if (town.stop case final from?) {
    for (final service in index.services) {
      if (!service.runsIn(now.month)) continue;
      final last = service.calls.lastOrNull?.stopId;
      if (last == null || last == from.id) continue;
      TransitTrip? next;
      DateTime? departs;
      for (final trip in index.trips(from.id, last, expandShuttles: true)) {
        if (trip.service.id != service.id) continue;
        final today = at(0, trip.departs);
        final when = today.isAfter(now) ? today : at(1, trip.departs);
        if (departs == null || when.isBefore(departs)) {
          next = trip;
          departs = when;
        }
      }
      if (next == null || departs == null) continue;
      out.add(
        Departure(
          id: service.id,
          mode: service.mode == TripLegMode.sharedJeep
              ? TransportMode.jeep
              : TransportMode.bus,
          to: next.to.town,
          name: service.title,
          departs: departs,
          boardAt: next.boardingPoint,
          fareInr: next.fareInr,
          unsure: service.approximate || next.departsEstimated,
          fromStopId: from.id,
          toStopId: last,
        ),
      );
    }
  }

  if (town.place case final place?) {
    for (final access in place.hubs) {
      if (access.roadKm > maxStationKm || !access.openIn(now.month)) continue;
      final hub = catalog.hub(access.hubId);
      if (hub == null) continue;
      for (final route in catalog.routes) {
        if (route.fromHub != hub.id) continue;
        final minute = clockMinutes(route.departs);
        final to = catalog.hub(route.toHub);
        // A flight without a fixed time isn't "next at" anything.
        if (minute == null || to == null) continue;
        for (var day = 0; day < 7; day++) {
          final when = at(day, minute);
          if (!when.isAfter(now) || !route.runsOn(when)) continue;
          out.add(
            Departure(
              id: route.id,
              mode: route.mode,
              to: to.name,
              name: route.name,
              departs: when,
              boardAt: hub.name,
              unsure: route.approximate,
              stationKm: access.roadKm.round(),
            ),
          );
          break;
        }
      }
    }
  }

  out.sort((a, b) => a.departs.compareTo(b.departs));
  final seen = <String>{};
  return [
    for (final d in out)
      if (seen.add(d.id)) d,
  ].take(limit).toList();
}

/// "in 40 min", "in 3 h 20 min", "tomorrow", "in 5 days".
String leavesInText(DateTime departs, DateTime now) {
  final wait = departs.difference(now);
  if (wait.inMinutes < 1) return 'now';
  if (wait.inMinutes < 60) return 'in ${wait.inMinutes} min';
  if (wait.inHours < 12) {
    final m = wait.inMinutes % 60;
    return m == 0 ? 'in ${wait.inHours} h' : 'in ${wait.inHours} h $m min';
  }
  final days = DateTime.utc(
    departs.year,
    departs.month,
    departs.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (days) {
    0 => 'later today',
    1 => 'tomorrow',
    _ => 'in $days days',
  };
}
