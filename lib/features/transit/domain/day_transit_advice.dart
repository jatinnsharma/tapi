import 'package:latlong2/latlong.dart';

import '../../planner/domain/trip_leg.dart';
import '../../planner/domain/trip_plan.dart';
import 'transit.dart';
import 'transit_index.dart';

const Distance _distance = Distance();

/// Where the traveller sleeps on [plan], for [transitNotesForDay]: the stop
/// the destination's name points to ("Kinnaur (Kalpa & Chitkul)" →
/// Kalpa), else where the suggested journey there ends, else the stop
/// nearest the first planned place.
///
/// A name match more than 60 km from the planned places is a different
/// town with the same name (Rampur in Uttar Pradesh is not Rampur Bushahr),
/// so it's ignored.
TransitStop? transitBaseFor(TripPlan plan, TransitIndex index) {
  final firstPlace = plan.days
      .expand((d) => d.stops)
      .where((s) => s.hasValidCoordinates)
      .map((s) => s.coordinates)
      .firstOrNull;
  bool nearPlan(TransitStop stop) =>
      firstPlace == null ||
      _distance(firstPlace, stop.location) <= 60000;

  final byName = index.matchStop(plan.destination);
  if (byName != null && nearPlan(byName)) return byName;
  if (plan.gettingThere.isNotEmpty) {
    final end = index.matchStop(plan.gettingThere.last.to);
    if (end != null && nearPlan(end)) return end;
  }
  return firstPlace == null ? null : index.nearestStop(firstPlace, maxKm: 25);
}

/// A line about getting around on one day of a trip.
class DayTransitNote {
  const DayTransitNote(this.text, {this.warning = false});

  final String text;

  /// The plan doesn't work as it stands by bus (no bus, or back too late).
  final bool warning;

  @override
  String toString() => warning ? '⚠ $text' : text;
}

/// Bus advice for a day: which bus to catch for each move between towns,
/// the last way back to [base] (where the traveller sleeps), and a warning
/// when the day can't work by bus (the bus in leaves less than
/// [minVisitMinutes] before the last one out).
///
/// Each stop counts as being in the town of the closest stop within
/// [maxKm]; stops further away are taken to be in the previous stop's town.
/// Moves happen only between towns, so a day spent in Kalpa has no notes.
List<DayTransitNote> transitNotesForDay(
  TripDayPlan day,
  TransitIndex index, {
  TransitStop? base,
  double maxKm = 12,
  int minVisitMinutes = 60,
}) {
  if (index.isEmpty || day.stops.isEmpty) return const [];

  // The towns the day passes through, in order, without repeats in a row.
  final towns = <TransitStop>[?base];
  for (final stop in day.stops) {
    if (!stop.hasValidCoordinates) continue;
    final town = index.nearestStop(stop.coordinates, maxKm: maxKm);
    if (town != null && (towns.isEmpty || towns.last.id != town.id)) {
      towns.add(town);
    }
  }
  if (towns.length < 2) return const [];

  final notes = <DayTransitNote>[];
  var earliestHere = 0; // When the traveller can be in the current town.
  for (var i = 0; i + 1 < towns.length; i++) {
    final from = towns[i];
    final to = towns[i + 1];
    final options = _firstRunPerService([
      for (final j in index.journeys(
        from.id,
        to.id,
        maxWait: 6 * 60,
        limit: 200,
        expandShuttles: true,
      ))
        if (j.departs >= earliestHere && j.departs < 20 * 60) j,
    ]);
    if (options.isEmpty) {
      notes.add(
        DayTransitNote(
          'No bus listed from ${from.town} to ${to.town} at a usable time: plan a cab.',
          warning: true,
        ),
      );
      continue;
    }
    notes.add(DayTransitNote('${from.town} → ${to.town}: ${_describe(options.take(2))}'));
    earliestHere = options
        .map((j) => j.arrives)
        .reduce((a, b) => a < b ? a : b);
  }

  // The way back to where the traveller sleeps.
  final last = towns.last;
  if (base != null && last.id != base.id) {
    final back = index.journeys(
      last.id,
      base.id,
      maxWait: 6 * 60,
      limit: 200,
      expandShuttles: true,
    );
    if (back.isEmpty) {
      notes.add(
        DayTransitNote(
          'No bus listed from ${last.town} back to ${base.town}: plan a cab or a night in ${last.town}.',
          warning: true,
        ),
      );
    } else {
      final latest = back.reduce((a, b) => a.departs >= b.departs ? a : b);
      final leaving = formatClock(latest.departs);
      if (earliestHere + minVisitMinutes > latest.departs) {
        notes.add(
          DayTransitNote(
            'By bus you reach ${last.town} at ${formatClock(earliestHere)}, too late to see it before the last way back to ${base.town} ($leaving). '
            'Stay the night in ${last.town} or hire a cab.',
            warning: true,
          ),
        );
      } else {
        notes.add(
          DayTransitNote(
            'Last way back ${last.town} → ${base.town}: $leaving${_via(latest)}. Miss it and you need a cab.',
          ),
        );
      }
    }
  }
  return notes;
}

/// Journeys in departure order with only the first catchable run of each
/// shuttle, so "every 20 min" shows once.
List<TransitJourney> _firstRunPerService(List<TransitJourney> sorted) {
  final seen = <String>{};
  return [
    for (final j in sorted)
      if (!j.first.isShuttle || seen.add(j.trips.map((t) => t.service.id).join('>')))
        j,
  ];
}

/// "HRTC 9:30 AM (4h 30m), Shared jeep every 20 min from 7:00 AM".
String _describe(Iterable<TransitJourney> journeys) {
  return journeys.map((j) {
    final t = j.first;
    final when = j.changes == 0 && t.isShuttle && t.frequencyLabel != null
        ? t.frequencyLabel!.replaceFirst('Every', 'every')
        : formatClock(j.departs);
    return '${t.service.operator} $when (${formatDuration(j.totalMinutes)}${_via(j)})';
  }).join(', ');
}

String _via(TransitJourney j) {
  if (j.changes == 0) return '';
  final hubs = [for (final t in j.trips.skip(1)) t.from.town];
  return ', change at ${hubs.join(' and ')}';
}

/// The suggested journeys between [TripPlan.travelingFrom] and the trip's
/// base, as legs to save on the plan. Empty lists when the timetable
/// doesn't cover either end.
({List<TripLeg> there, List<TripLeg> back}) suggestedTravelLegs(
  TransitIndex index,
  TripPlan plan,
) {
  final origin = index.matchStop(plan.travelingFrom);
  final base = transitBaseFor(plan, index);
  if (origin == null || base == null || origin.id == base.id) {
    return (there: const <TripLeg>[], back: const <TripLeg>[]);
  }
  return (
    there: index.recommended(origin.id, base.id)?.toTripLegs() ?? const [],
    back: index.recommended(base.id, origin.id)?.toTripLegs() ?? const [],
  );
}
