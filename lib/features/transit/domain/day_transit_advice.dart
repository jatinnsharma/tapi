import 'package:latlong2/latlong.dart';

import '../../planner/domain/trip_leg.dart';
import '../../planner/domain/trip_plan.dart';
import '../../planner/domain/trip_timing.dart' show toStationMinutes;
import 'boarding_points.dart';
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

/// [index] without the seasonal buses that don't run in the month [plan]
/// starts (all of it when the trip has no dates).
TransitIndex indexForPlan(TransitIndex index, TripPlan plan) {
  final start = plan.startDate;
  return start == null ? index : index.forMonth(start.month);
}

/// The towns a day passes through, in order and without repeats in a row:
/// [startFrom] (where the traveller woke up), then the town of each stop
/// (the closest stop within [maxKm]).
List<TransitStop> dayTowns(
  TripDayPlan day,
  TransitIndex index, {
  TransitStop? startFrom,
  double maxKm = 12,
}) {
  final towns = <TransitStop>[?startFrom];
  for (final stop in day.stops) {
    if (!stop.hasValidCoordinates) continue;
    final town = index.nearestStop(stop.coordinates, maxKm: maxKm);
    if (town != null && (towns.isEmpty || towns.last.id != town.id)) {
      towns.add(town);
    }
  }
  return towns;
}

/// Every town on [plan] in order (the journey there, each day's towns and
/// nights, the journey back), once each.
List<TransitStop> tripTowns(TripPlan plan, TransitIndex index) {
  final seen = <String>{};
  final out = <TransitStop>[];
  void add(TransitStop? s) {
    if (s != null && seen.add(s.id)) out.add(s);
  }

  for (final leg in plan.gettingThere) {
    add(index.matchStop(leg.from));
    add(index.matchStop(leg.to));
  }
  for (var i = 0; i < plan.days.length; i++) {
    final bases = dayBasesFor(plan, i, index);
    for (final s in dayTowns(plan.days[i], index, startFrom: bases.startFrom)) {
      add(s);
    }
    add(bases.sleepAt);
  }
  for (final leg in plan.returnJourney) {
    add(index.matchStop(leg.from));
    add(index.matchStop(leg.to));
  }
  return out;
}

/// Where the traveller wakes up and sleeps on day [dayIndex] of [plan]:
/// each day's [TripDayPlan.sleepAt] when set, else the trip's base
/// ([transitBaseFor]). Day 1 starts at the base (where the journey there
/// ends).
({TransitStop? startFrom, TransitStop? sleepAt}) dayBasesFor(
  TripPlan plan,
  int dayIndex,
  TransitIndex index,
) {
  final tripBase = transitBaseFor(plan, index);
  TransitStop? sleepAfter(int i) {
    if (i < 0 || i >= plan.days.length) return tripBase;
    return index.matchStop(plan.days[i].sleepAt) ?? tripBase;
  }

  return (
    startFrom: dayIndex == 0 ? tripBase : sleepAfter(dayIndex - 1),
    sleepAt: sleepAfter(dayIndex),
  );
}

/// Where the way home starts: the town the last day's places end in
/// (Chitkul), not the trip's base (Kalpa), so nobody pays to go back to the
/// base for a bus that passes where they already are. The night's town, else
/// the base, when the last day has no places the timetable knows.
TransitStop? returnStartFor(TripPlan plan, TransitIndex index) {
  if (plan.days.isEmpty) return transitBaseFor(plan, index);
  final last = plan.days.length - 1;
  final bases = dayBasesFor(plan, last, index);
  return dayTowns(
        plan.days[last],
        index,
        startFrom: bases.startFrom,
      ).lastOrNull ??
      bases.sleepAt;
}

/// The stop [plan]'s traveller goes home to after day [dayIndex]: where
/// they set out from, on the last day of a trip by bus; null on other days
/// and in their own car.
TransitStop? homeAfterDay(TripPlan plan, int dayIndex, TransitIndex index) =>
    dayIndex != plan.days.length - 1 || plan.ownCar != null
    ? null
    : index.matchStop(plan.travelingFrom);

/// The way home saved on [plan] when day [dayIndex] is its last one, for
/// [transitNotesForDay]; empty on other days and in their own car.
List<TripLeg> wayHomeOnDay(TripPlan plan, int dayIndex) =>
    dayIndex != plan.days.length - 1 || plan.ownCar != null
    ? const []
    : plan.returnJourney;

/// Towns the traveller could sleep in on [plan]: the timetable's stops
/// within [km] of the trip's base, nearest first.
List<TransitStop> sleepOptionsFor(
  TripPlan plan,
  TransitIndex index, {
  double km = 120,
}) {
  final base = transitBaseFor(plan, index);
  if (base == null) return const [];
  final near = [
    for (final s in index.stops.values)
      if (_distance(base.location, s.location) <= km * 1000) s,
  ];
  near.sort(
    (a, b) => _distance(base.location, a.location)
        .compareTo(_distance(base.location, b.location)),
  );
  return near;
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
///
/// The day starts in [startFrom] (where the traveller woke up; [base] when
/// not given) and ends in [base] (where they sleep tonight), unless [home]
/// is given (the last day) and a direct bus there can be caught from the
/// day's last town: then that bus is the advice, not the way back to [base].
/// With a [wayHome] saved on the trip, that is what's said, and how to get
/// back to where it starts.
List<DayTransitNote> transitNotesForDay(
  TripDayPlan day,
  TransitIndex index, {
  TransitStop? base,
  TransitStop? startFrom,
  TransitStop? home,
  List<TripLeg> wayHome = const [],
  double maxKm = 12,
  int minVisitMinutes = 60,
}) {
  if (index.isEmpty || day.stops.isEmpty) return const [];
  final ridesHome = _wayHomeText(wayHome);

  final towns = dayTowns(
    day,
    index,
    startFrom: startFrom ?? base,
    maxKm: maxKm,
  );
  if (towns.length < 2) {
    return [if (ridesHome != null) DayTransitNote(ridesHome)];
  }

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
          'No bus listed from ${from.town} to ${to.town} at a usable time: plan a cab${_taxi(index, from, to)}.',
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

  final last = towns.last;
  if (ridesHome != null) {
    final back = _backForRide(
      index,
      last,
      wayHome,
      notBefore: earliestHere + minVisitMinutes,
    );
    return [...notes, ?back, DayTransitNote(ridesHome)];
  }

  // The way back to where the traveller sleeps.
  final homeBus = home == null || home.id == last.id
      ? null
      : boardingOptions(index, last, home, maxTaxiKm: 0)
            .where(
              (o) =>
                  !o.trip.service.approximate &&
                  o.trip.departs >= earliestHere + minVisitMinutes,
            )
            .firstOrNull;
  if (homeBus != null) {
    final bus = homeBus.trip;
    final skip = skippableHub(index, last, home!);
    notes.add(
      DayTransitNote(
        'Going home: ${bus.service.title} leaves ${last.town} '
        '${bus.departsEstimated ? 'around ' : 'at '}${formatClock(bus.departs)} '
        'straight to ${home.town}.'
        '${skip == null ? '' : ' No need to go to ${skip.hub.town} for a bus.'}',
      ),
    );
  } else if (base != null && last.id != base.id) {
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
          'No bus listed from ${last.town} back to ${base.town}: plan a cab${_taxi(index, last, base)} or a night in ${last.town}.',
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
            'Stay the night in ${last.town} or hire a cab${_taxi(index, last, base)}.',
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

/// "Going home: HRTC Ordinary from Reckong Peo at 6:30 PM.", or with a
/// change "Going home: Shuttle from Kalpa at 5:10 PM, then HRTC Ordinary
/// from Reckong Peo at 6:30 PM."; null when no ride has a time.
String? _wayHomeText(List<TripLeg> legs) {
  if (!legs.any((l) => l.departsMinutes != null)) return null;
  final rides = [
    for (final leg in legs)
      if (leg.departsMinutes case final at?)
        '${[?leg.operator, ?leg.serviceName].join(' ').trim().ifEmpty(leg.mode.label)}'
            '${leg.from == null ? '' : ' from ${leg.from}'} '
            '${leg.approximate ? 'around' : 'at'} ${formatClock(at)}'
      else
        'a ${leg.mode.label.toLowerCase()}'
            '${leg.to == null ? '' : ' to ${leg.to}'}',
  ];
  return 'Going home: ${rides.join(', then ')}.';
}

/// How to get from [last], where the last day ends, back to where [wayHome]
/// starts, in time for it; null when it starts right there, or in a place
/// the timetable doesn't know.
DayTransitNote? _backForRide(
  TransitIndex index,
  TransitStop last,
  List<TripLeg> wayHome, {
  required int notBefore,
}) {
  final start = index.matchStop(wayHome.first.from);
  if (start == null || start.id == last.id) return null;
  final leaves = wayHome.first.departsMinutes;
  // A ride after midnight leaves the night after the last day.
  final by = leaves == null
      ? 24 * 60
      : (leaves < 5 * 60 ? leaves + 24 * 60 : leaves) - 15;
  final inTime = [
    for (final j in index.journeys(
      last.id,
      start.id,
      maxWait: 6 * 60,
      limit: 200,
      expandShuttles: true,
    ))
      if (j.departs >= notBefore && j.arrives <= by) j,
  ];
  if (inTime.isEmpty) {
    return DayTransitNote(
      'No bus gets you from ${last.town} back to ${start.town} in time for '
      'the ride home: plan a cab${_taxi(index, last, start)}.',
      warning: true,
    );
  }
  final latest = inTime.reduce((a, b) => a.departs >= b.departs ? a : b);
  return DayTransitNote(
    '${last.town} → ${start.town}: leave by ${formatClock(latest.departs)}'
    '${_via(latest)} for the ride home.',
  );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// " (roughly ₹1,900–2,900 one way, ~64 km)" for a taxi between two stops,
/// or nothing without a road distance.
String _taxi(TransitIndex index, TransitStop from, TransitStop to) {
  final t = index.taxiEstimate(from.id, to.id);
  if (t == null) return '';
  return ' (roughly ${_rupees(t.low)}–${_rupees(t.high)} one way, ~${t.km} km)';
}

/// Indian digit grouping without importing the planner's helpers.
String _rupees(int amount) {
  final s = amount.toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '₹${groups.join(',')},$last3';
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

/// The suggested journeys from [TripPlan.travelingFrom] to the trip's base,
/// and home from where the last day ends ([returnStartFor]), as legs to save
/// on the plan. Empty lists when the timetable doesn't cover either end.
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
    there:
        index
            .recommended(
              origin.id,
              base.id,
              budget: plan.budget,
              departsFrom: plan.rideAfter == null
                  ? null
                  : plan.rideAfter! + toStationMinutes,
            )
            ?.toTripLegs() ??
        const [],
    back:
        index
            .recommended(
              (returnStartFor(plan, index) ?? base).id,
              origin.id,
              budget: plan.budget,
              arrivesBy: plan.rideHomeBy == null
                  ? null
                  : plan.rideHomeBy! - toStationMinutes,
            )
            ?.toTripLegs() ??
        const [],
  );
}
