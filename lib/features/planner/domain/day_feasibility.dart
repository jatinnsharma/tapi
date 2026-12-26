import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../places/domain/verified_place.dart';
import '../../transit/domain/boarding_points.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../../weather/domain/sun_times.dart';
import 'must_visit.dart' show isMustVisit;
import 'opening_hours.dart' show OpeningHours, TimeRange;
import 'trip_leg.dart' show TripLeg, formatClock, formatDuration;
import 'trip_plan.dart';
import 'trip_timing.dart' show homeInTime;

const Distance _distance = Distance();

/// Minutes between two stops: on foot up to [walkKm] (4.5 km/h on paths a
/// third longer than the straight line), otherwise by road with time to
/// find a cab. Mountain roads wind more and go slower.
int travelMinutes(LatLng a, LatLng b, {bool hills = false, double walkKm = 1.0}) {
  final km = _distance(a, b) / 1000;
  if (km < 0.05) return 0;
  if (km <= walkKm) return (km * 1.3 / 4.5 * 60).ceil();
  final roadKm = km * (hills ? 1.6 : 1.3);
  final kmh = hills ? 25 : 35;
  return (roadKm / kmh * 60).ceil() + 10;
}

/// Whether [a] to [b] is a walk (within [walkKm]) rather than a ride, the
/// same rule as [travelMinutes].
bool isWalk(LatLng a, LatLng b, {double walkKm = 1.0}) =>
    _distance(a, b) / 1000 <= walkKm;

/// How long getting to a place takes, from [travelMinutes]: "≈ 12 min
/// walk", "≈ 1 h 5 min by cab or auto". An estimate from the distance,
/// so it says so (≈).
String travelInLabel(int minutes, {required bool walk, String? from}) {
  final m = minutes < 1 ? 1 : minutes;
  final time = m < 60
      ? '$m min'
      : m % 60 == 0
      ? '${m ~/ 60} h'
      : '${m ~/ 60} h ${m % 60} min';
  final how = walk ? '$time walk' : '$time by cab or auto';
  return '≈ $how${from == null ? '' : ' from $from'}';
}

/// One stop on the day's timeline (minutes after midnight).
class ScheduledStop {
  const ScheduledStop({
    required this.stop,
    required this.arrive,
    required this.leave,
    required this.travelIn,
    this.waitMinutes = 0,
    this.afterLunch = false,
  });

  final TripStop stop;
  final int arrive;
  final int leave;

  /// Getting here from the stop before (or the day's start).
  final int travelIn;

  /// Waiting for a bus, for the place to open or for evening (an
  /// evening stop: free time first).
  final int waitMinutes;

  /// A lunch break comes just before this stop.
  final bool afterLunch;

  /// "~2 PM": to five minutes, as nobody knows it to the minute.
  String get arriveLabel => '~${formatClock((arrive / 5).round() * 5)}';
}

class DaySchedule {
  const DaySchedule(this.start, this.stops, {this.lunchAt});

  final int start;
  final List<ScheduledStop> stops;

  /// When the lunch break starts; null when the day is over before lunch
  /// or a food stop is lunch.
  final int? lunchAt;

  int get end => stops.isEmpty ? start : stops.last.leave;
}

/// Gap between stops for toilets, tea, photos and getting lost.
const stopBufferMinutes = 15;

/// A sit-down lunch, once the day passes [lunchFrom].
const lunchMinutes = 45;
const lunchFrom = 12 * 60 + 30;
const _lunchUntil = 15 * 60;

/// Whether [stop] is a meal: a food stop or an eatery.
bool isMealStop(TripStop stop) {
  final text = '${stop.category} ${stop.placeName}'.toLowerCase();
  return RegExp(
    r'\b(food|restaurant|dhaba|cafe|café|bhojanalaya|thali|canteen|eatery|langar)\b',
  ).hasMatch(text);
}

/// The earliest an "Evening" or "Night" stop is worth arriving.
int? slotStart(String timeSlot) => switch (timeSlot.toLowerCase().trim()) {
  'evening' => 16 * 60 + 30,
  'night' => 19 * 60,
  _ => null,
};

/// The order of the day's slots: Morning, Afternoon, Evening, Night.
int slotRank(String timeSlot) => switch (timeSlot.toLowerCase().trim()) {
  'morning' => 0,
  'afternoon' => 1,
  'evening' => 2,
  'night' => 3,
  _ => 1,
};

/// The day as a timeline from [startMinute]: a timed bus into a stop waits
/// for its departure; otherwise travel is [travelMinutes] from the stop
/// before ([startPoint] for the first). Once past 12:30 a lunch break
/// comes before the next stop (unless it's a meal), and an evening stop
/// isn't reached before late afternoon.
DaySchedule scheduleDay(
  TripDayPlan day, {
  int startMinute = 9 * 60,
  LatLng? startPoint,
  bool hills = false,
  double walkKm = 1.0,
  bool meals = true,
  int? Function(TripStop stop, int arrive)? opensAt,
}) {
  var t = startMinute;
  LatLng? prev = startPoint;
  int? lunchAt;
  var hadMeal = false;
  final out = <ScheduledStop>[];
  for (var i = 0; i < day.stops.length; i++) {
    final stop = day.stops[i];
    final here = stop.hasValidCoordinates ? stop.coordinates : null;
    final leg = day.legInto(i);
    final meal = isMealStop(stop);
    var lunchFirst = false;
    if (meals &&
        !hadMeal &&
        !meal &&
        t >= lunchFrom &&
        t < _lunchUntil) {
      lunchAt = t;
      t += lunchMinutes;
      hadMeal = true;
      lunchFirst = true;
    }
    var wait = 0;
    int travel;
    final departs = leg?.departsMinutes;
    if (leg != null && leg.mode.isScheduled && departs != null) {
      if (departs > t) wait = departs - t;
      travel = leg.durationMinutes ??
          (prev != null && here != null
              ? travelMinutes(prev, here, hills: hills, walkKm: walkKm)
              : 0);
    } else {
      travel = prev != null && here != null
          ? travelMinutes(prev, here, hills: hills, walkKm: walkKm)
          : 0;
    }
    var arrive = t + wait + travel;
    // An evening place (aarti, a bazaar, a sunset point) waits for evening.
    if (slotStart(stop.timeSlot) case final from? when arrive < from) {
      wait += from - arrive;
      arrive = from;
    }
    // A little early for a place that opens soon: wait at the gate.
    if (opensAt?.call(stop, arrive) case final open? when open > arrive) {
      wait += open - arrive;
      arrive = open;
    }
    if (meal && arrive >= lunchFrom - 60 && arrive < _lunchUntil) {
      hadMeal = true;
    }
    // Free time before an evening place or an opening covers lunch.
    if (meals && !hadMeal && wait >= lunchMinutes) {
      final freeFrom = math.max(t, lunchFrom);
      final freeUntil = math.min(arrive - travel, _lunchUntil);
      if (freeUntil - freeFrom >= lunchMinutes) {
        lunchAt = freeFrom;
        hadMeal = true;
        lunchFirst = true;
      }
    }
    final leave = arrive + stop.durationMinutes;
    out.add(
      ScheduledStop(
        stop: stop,
        arrive: arrive,
        leave: leave,
        travelIn: travel,
        waitMinutes: wait,
        afterLunch: lunchFirst,
      ),
    );
    t = leave + stopBufferMinutes;
    prev = here ?? prev;
  }
  return DaySchedule(startMinute, out, lunchAt: lunchAt);
}

enum FeasibilityKind { tooLong, closed, lastBus, altitude, season }

class FeasibilityIssue {
  const FeasibilityIssue(this.kind, this.message, {this.stopId});

  final FeasibilityKind kind;
  final String message;
  final String? stopId;

  /// Reordering or moving stops can fix it.
  bool get fixable =>
      kind == FeasibilityKind.tooLong || kind == FeasibilityKind.closed;

  @override
  String toString() => message;
}

/// What a day's check found, with its timeline.
class DayCheck {
  const DayCheck(this.schedule, this.issues, {required this.endOfDay});

  final DaySchedule schedule;
  final List<FeasibilityIssue> issues;

  /// When the day must end (sunset, or 7 PM without a date).
  final int endOfDay;

  bool get ok => issues.isEmpty;
  int get fixableCount => issues.where((i) => i.fixable).length;
}

/// Everything the check needs to know about a day beyond its stops.
class DayContext {
  const DayContext({
    this.date,
    this.startFrom,
    this.sleepAt,
    this.previousSleepAltitude,
    this.index,
    this.catalog,
    this.hills = false,
    this.walkKm = 1.0,
    this.notBefore,
    this.endBy,
    this.home,
    this.wayHome = const [],
    this.mustVisit = const [],
  });

  final DateTime? date;
  final TransitStop? startFrom;
  final TransitStop? sleepAt;

  /// Metres: where the traveller slept the night before (or set out from).
  final int? previousSleepAltitude;
  final TransitIndex? index;
  final PlaceCatalog? catalog;
  final bool hills;
  final double walkKm;

  /// Minutes after midnight: the day can't start earlier (Day 1, after the
  /// journey there and time to freshen up).
  final int? notBefore;

  /// Minutes after midnight: the day must be over by then (the last day,
  /// before the journey home). Past 1440 for a bus after midnight.
  final int? endBy;

  /// Where the traveller goes home to after this day (the last one).
  final TransitStop? home;

  /// The way home saved on the trip, on its last day.
  final List<TripLeg> wayHome;

  /// Places they must see: the last to go when a day is too long.
  final List<String> mustVisit;
}

/// In towns and cities the evening is part of the trip (aarti, bazaars,
/// dinner out): until 9 PM. In the hills, back before dark.
const cityEveningEnd = 21 * 60;

/// When a journey of [legs] gets in, minutes after midnight of the day it
/// arrives (each leg after the one before, a day later if need be). Null
/// when its times aren't known.
int? journeyArrival(List<TripLeg> legs) {
  int? at;
  for (final leg in legs) {
    final length = leg.durationMinutes;
    if (length == null) return null;
    final departs = leg.departsMinutes;
    if (departs == null) {
      // An untimed leg (a cab) follows straight on.
      if (at == null) return null;
      at += length;
      continue;
    }
    var d = departs;
    if (at != null) {
      while (d < at) {
        d += 1440;
      }
    }
    at = d + length;
  }
  return at == null ? null : at % 1440;
}

/// When Day 1 can start after arriving at [arrival]: after a night on the
/// road, time to freshen up and have breakfast (not before 9:30 AM);
/// otherwise an hour to drop the bags. A short morning ride (under 6 hours,
/// like a 2-hour Shatabdi) isn't a night on the road.
int dayStartAfterArrival(int arrival, {int? journeyMinutes}) {
  final overnight =
      arrival < 9 * 60 && (journeyMinutes == null || journeyMinutes >= 6 * 60);
  return overnight ? math.max(arrival + 120, 9 * 60 + 30) : arrival + 60;
}

/// When the last day must end for a journey home leaving at [departs]: an
/// hour to collect the bags and reach the bus stand or station. A bus
/// after midnight (before 5 AM) leaves the night after the last day.
int dayEndBeforeDeparture(int departs) =>
    (departs < 5 * 60 ? departs + 1440 : departs) - 60;

/// When [stop] next opens on the day of [ctx] if that's within two hours of
/// [arrive] (a fort that opens at 9:30, an aarti at 5:30 PM, a temple
/// after its midday break); null when it's open, the wait is longer, or
/// the hours don't say.
int? opensSoonAfter(TripStop stop, int arrive, DayContext ctx) {
  final hours = _hoursOf(stop, ctx.catalog);
  if (hours == null || hours.isAlwaysOpen) return null;
  final date = ctx.date;
  List<TimeRange>? ranges;
  if (date != null) {
    ranges = hours.on(date.weekday);
  } else {
    for (var d = 1; d <= 7 && (ranges == null || ranges.isEmpty); d++) {
      ranges = hours.on(d);
    }
  }
  if (ranges == null || ranges.isEmpty) return null;
  if (ranges.any((r) => arrive >= r.start && arrive < r.end)) return null;
  for (final r in ranges) {
    if (r.start > arrive && r.start - arrive <= 120) return r.start;
  }
  return null;
}

const _weekdayPlurals = [
  'Mondays',
  'Tuesdays',
  'Wednesdays',
  'Thursdays',
  'Fridays',
  'Saturdays',
  'Sundays',
];

/// "closed on Fridays" when [stop] is shut all day on [ctx]'s date, else
/// null.
String? closedAllDay(TripStop stop, DayContext ctx) {
  final date = ctx.date;
  if (date == null) return null;
  final hours = _hoursOf(stop, ctx.catalog);
  if (hours == null) return null;
  final ranges = hours.on(date.weekday);
  if (ranges == null || ranges.isNotEmpty) return null;
  return 'closed on ${_weekdayPlurals[date.weekday - 1]}';
}

/// Opening hours of [stop]: its own, else the verified place's.
OpeningHours? _hoursOf(TripStop stop, PlaceCatalog? catalog) =>
    OpeningHours.parse(stop.openingHours) ??
    OpeningHours.parse(catalog?.byId(stop.verifiedPlaceId)?.openingHours);

/// Whether a place with [hours] is open at [minute] on [date], or on any
/// day of the week when there's no date. Null when the hours don't say.
bool? _openAt(OpeningHours hours, int minute, DateTime? date) {
  DateTime at(DateTime day) =>
      DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);
  if (date != null) return hours.isOpenAt(at(date));
  // 5 January 2026 is a Monday: try each weekday.
  bool? any;
  for (var d = 0; d < 7; d++) {
    final open = hours.isOpenAt(at(DateTime(2026, 1, 5 + d)));
    if (open == true) return true;
    if (open == false) any = false;
  }
  return any;
}

/// Checks one day: does it fit in daylight, is everything open on arrival,
/// can the traveller get back to where they sleep, is the climb safe, and
/// does winter close anything on the way.
DayCheck checkDay(TripDayPlan day, DayContext ctx) {
  final firstPoint = day.stops
      .where((s) => s.hasValidCoordinates)
      .map((s) => s.coordinates)
      .firstOrNull;
  final sun = ctx.date == null || firstPoint == null
      ? null
      : sunTimesFor(
          ctx.date!,
          firstPoint.latitude,
          firstPoint.longitude,
          // The place's clock (IST), not the phone's: planning from abroad,
          // or a phone on UTC, must not move sunset.
        );
  final sunrise = sun == null ? null : sun.sunrise.hour * 60 + sun.sunrise.minute;
  final sunset = sun == null ? null : sun.sunset.hour * 60 + sun.sunset.minute;
  final start = math.max(
    math.max(9 * 60, (sunrise ?? 0) + 30),
    ctx.notBefore ?? 0,
  );
  // Light lasts a little after sunset; without a date, 7 PM. Only the
  // hills must finish by then: towns and cities have evenings.
  final daylightEnd = sunset == null ? 19 * 60 : sunset + 30;
  final naturalEnd = ctx.hills
      ? daylightEnd
      : math.max(daylightEnd, cityEveningEnd);
  final endBy = ctx.endBy;
  final homeBound = endBy != null && endBy < naturalEnd;
  final endOfDay = homeBound ? endBy : naturalEnd;

  final schedule = scheduleDay(
    day,
    startMinute: start,
    startPoint: ctx.startFrom?.location,
    hills: ctx.hills,
    walkKm: ctx.walkKm,
    opensAt: (stop, arrive) => opensSoonAfter(stop, arrive, ctx),
  );
  final issues = <FeasibilityIssue>[];

  // Time budget.
  if (schedule.stops.isNotEmpty && schedule.end > endOfDay) {
    final over = schedule.end - endOfDay;
    final limit = homeBound
        ? 'the time to leave for your journey home '
              '(${formatClock(endOfDay)})'
        : ctx.hills
        ? (sunset == null
              ? 'early evening'
              : 'sunset (${formatClock(sunset)})')
        : formatClock(endOfDay);
    final arriving = ctx.notBefore != null && start == ctx.notBefore
        ? 'You can start at about ${formatClock(start)} after the journey, '
              'so this is too much: '
        : 'Too much for one day: ';
    issues.add(
      FeasibilityIssue(
        FeasibilityKind.tooLong,
        '${arriving}with travel it runs until about '
        '${formatClock(schedule.end)}, ${formatDuration(over)} past $limit.',
      ),
    );
  }

  // Opening hours on arrival.
  for (final s in schedule.stops) {
    final hours = _hoursOf(s.stop, ctx.catalog);
    if (hours == null || hours.isAlwaysOpen) continue;
    if (_openAt(hours, s.arrive, ctx.date) == false) {
      issues.add(
        FeasibilityIssue(
          FeasibilityKind.closed,
          '${s.stop.placeName} is closed when you would get there '
          '(${s.arriveLabel}; ${hours.summary}).',
          stopId: s.stop.id,
        ),
      );
    }
  }

  // The last bus back to where the traveller sleeps.
  final index = ctx.index;
  if (index != null) {
    for (final note in transitNotesForDay(
      day,
      index,
      base: ctx.sleepAt,
      startFrom: ctx.startFrom,
      home: ctx.home,
      wayHome: ctx.wayHome,
    )) {
      if (note.warning) {
        issues.add(FeasibilityIssue(FeasibilityKind.lastBus, note.text));
      }
    }
  }

  // Altitude: above 3,000 m, sleep no more than about 500 m higher a night.
  final tonight = ctx.sleepAt?.altitudeM;
  final lastNight = ctx.previousSleepAltitude;
  if (tonight != null && lastNight != null && tonight > 3000 && tonight - lastNight > 500) {
    final stops = acclimatisationStops(ctx.sleepAt!, lastNight, ctx.index);
    final where = stops.isEmpty
        ? 'add a night somewhere in between to acclimatise.'
        : 'add a night in between to acclimatise, for example at '
              '${stops.map((s) => '${s.town} (${_metres(s.altitudeM!)})').join(' or ')}.';
    issues.add(
      FeasibilityIssue(
        FeasibilityKind.altitude,
        'You would sleep at ${ctx.sleepAt!.town} (${_metres(tonight)}), '
        '${_metres(tonight - lastNight)} higher than last night. Above 3,000 m, '
        'go up about 500 m a night at most: $where',
      ),
    );
  }

  // Winter on the roads and at the places.
  final month = ctx.date?.month;
  final catalog = ctx.catalog;
  if (month != null && catalog != null) {
    final seen = <String>{};
    for (final stop in day.stops) {
      final place = catalog.byId(stop.verifiedPlaceId);
      if (place == null || !place.riskyIn(month)) continue;
      if (!seen.add(place.winterRisk!)) continue;
      issues.add(
        FeasibilityIssue(
          FeasibilityKind.season,
          '${place.name}: ${place.winterRisk}',
          stopId: stop.id,
        ),
      );
    }
  }

  return DayCheck(schedule, issues, endOfDay: endOfDay);
}

String _metres(int m) {
  final s = m.toString();
  return s.length > 3
      ? '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)} m'
      : '$m m';
}

/// [DayContext] for day [dayIndex] of [plan]: its date, where it starts and
/// ends (timetable stops), last night's altitude, and whether it's in the
/// hills.
DayContext contextForDay(
  TripPlan plan,
  int dayIndex, {
  TransitIndex? index,
  PlaceCatalog? catalog,
  double walkKm = 1.0,
}) {
  final start = plan.startDate;
  final date = start == null
      ? null
      : DateTime(start.year, start.month, start.day + dayIndex);
  TransitStop? startFrom;
  TransitStop? sleepAt;
  int? previousAltitude;
  if (index != null) {
    final bases = dayBasesFor(plan, dayIndex, index);
    startFrom = bases.startFrom;
    sleepAt = bases.sleepAt;
    previousAltitude = dayIndex == 0
        ? index.matchStop(plan.travelingFrom)?.altitudeM
        : dayBasesFor(plan, dayIndex - 1, index).sleepAt?.altitudeM;
  }
  final day = plan.days[dayIndex];
  final hills = (startFrom?.altitudeM ?? 0) > 1000 ||
      (sleepAt?.altitudeM ?? 0) > 1000 ||
      day.stops.any(
        (s) => (catalog?.byId(s.verifiedPlaceId)?.altitudeM ?? 0) > 1000,
      );
  // Day 1 starts after the journey there; the last day ends before the
  // journey home.
  final arrival = dayIndex == 0 ? journeyArrival(plan.gettingThere) : null;
  final homeDeparts = dayIndex == plan.days.length - 1
      ? leavesAt(plan.returnJourney)
      : null;
  return DayContext(
    date: date,
    startFrom: startFrom,
    sleepAt: sleepAt,
    previousSleepAltitude: previousAltitude,
    index: index,
    catalog: catalog,
    hills: hills,
    walkKm: walkKm,
    notBefore: arrival == null
        ? null
        : dayStartAfterArrival(
            arrival,
            journeyMinutes: plan.gettingThere.fold<int>(
              0,
              (sum, l) => sum + (l.durationMinutes ?? 0),
            ),
          ),
    endBy: homeDeparts == null ? null : dayEndBeforeDeparture(homeDeparts),
    home: index == null ? null : homeAfterDay(plan, dayIndex, index),
    wayHome: wayHomeOnDay(plan, dayIndex),
    mustVisit: plan.mustVisit,
  );
}

/// When the traveller has to set off for [legs]: the first timed ride, less
/// the taxi to it. Null when nothing on the way is timed.
int? leavesAt(List<TripLeg> legs) {
  var before = 0;
  for (final leg in legs) {
    if (leg.departsMinutes case final at?) return at - before;
    before += leg.durationMinutes ?? 0;
  }
  return null;
}

/// [plan] going home from the town its last day ends in, instead of from
/// its base, when the last day still works that way. Kinnaur ending in
/// Chitkul leaves on the bus from Chitkul, not after a taxi back to Reckong
/// Peo; ending in Kalpa, on the shuttle to Reckong Peo and the bus from
/// there, not from Sangla 50 km back. A direct bus first, then the nearest
/// stand with one: the first that leaves nothing wrong with the day, else
/// the one that leaves the least. Unchanged when there's neither.
TripPlan returnFromLastTown(
  TripPlan plan, {
  TransitIndex? index,
  PlaceCatalog? catalog,
  double walkKm = 1.0,
}) {
  if (index == null || index.isEmpty || plan.days.isEmpty) return plan;
  if (plan.returnJourney.isEmpty) return plan;
  final last = plan.days.length - 1;
  final home = homeAfterDay(plan, last, index);
  final start = returnStartFor(plan, index);
  if (home == null || start == null || start.id == home.id) return plan;
  final from = index.matchStop(plan.returnJourney.first.from);
  if (from?.id == start.id) return plan;

  int issues(TripPlan p) => checkDay(
    p.days[last],
    contextForDay(p, last, index: index, catalog: catalog, walkKm: walkKm),
  ).issues.length;
  final now = issues(plan);
  final savedArrives = journeyArrival(plan.returnJourney);
  final savedInTime =
      savedArrives == null || homeInTime(savedArrives, plan.rideHomeBy);
  var fewest = now + 1;
  var best = plan;
  // Whether [legs] home leave nothing wrong with the last day.
  bool works(List<TripLeg> legs) {
    final trial = plan.copyWith(returnJourney: legs);
    final wrong = issues(trial);
    if (wrong < fewest) {
      fewest = wrong;
      best = trial;
    }
    return wrong == 0;
  }

  for (final bus in index.trips(start.id, home.id)) {
    if (bus.service.approximate) continue;
    // Never swap a way home that's in time for one that isn't.
    if (savedInTime && !homeInTime(bus.arrives, plan.rideHomeBy)) continue;
    if (works([bus.toTripLeg()])) return best;
  }
  // Only stands nearer than where the saved way home starts from.
  final back = from == null ? null : index.roadKm(start.id, from.id);
  for (final option in boardingOptions(index, start, home)) {
    if (!option.isAway || option.trip.service.approximate) continue;
    if (back != null && option.roadKm >= back) continue;
    if (savedInTime && !homeInTime(option.trip.arrives, plan.rideHomeBy)) {
      continue;
    }
    if (works(legsFor(option, start))) return best;
  }
  return best;
}

/// What [autoFixDay] did.
class DayFix {
  const DayFix(this.day, this.movedOut, this.notes);

  final TripDayPlan day;

  /// Stops taken out for lack of time, for another day.
  final List<TripStop> movedOut;
  final List<String> notes;
}

/// Tries to make [day] work: first a better order (fewest fixable issues,
/// then the earliest finish), then, while it still runs past daylight,
/// takes out the least important stop (highest priority number, then the
/// longest). Done stops stay. Unfixable issues (a missing bus, altitude,
/// winter) are left for the warning.
DayFix autoFixDay(TripDayPlan day, DayContext ctx) {
  final notes = <String>[];
  var current = day;
  var check = checkDay(current, ctx);
  if (check.fixableCount == 0) return DayFix(day, const [], const []);

  // A place shut all day (the Taj on a Friday) can't be fixed by order:
  // it goes to another day.
  final shut = [
    for (final s in current.stops)
      if (!s.isCompleted)
        if (closedAllDay(s, ctx) case final why?) (s, why),
  ];
  if (shut.isNotEmpty) {
    for (final (s, why) in shut) {
      notes.add('Moved ${s.placeName} out of this day: $why.');
    }
    current = current.copyWith(
      stops: [
        for (final s in current.stops)
          if (!shut.any((x) => x.$1.id == s.id)) s,
      ],
    );
    check = checkDay(current, ctx);
    day = current;
  }

  // Reorder: every order for up to 6 stops, otherwise nearest-neighbour.
  final candidates = day.stops.length <= 6
      ? _permutations(day.stops)
      : [_nearestNeighbour(day.stops, ctx.startFrom?.location)];
  var best = current;
  var bestCheck = check;
  for (final order in candidates) {
    final candidate = day.copyWith(stops: order);
    final c = checkDay(candidate, ctx);
    if (_better(c, bestCheck)) {
      best = candidate;
      bestCheck = c;
    }
  }
  if (!identical(best, current)) {
    current = best;
    check = bestCheck;
    notes.add('Reordered the stops to fit opening hours and daylight.');
  }

  // Still too long: take out stops.
  final moved = <TripStop>[];
  while (check.issues.any((i) => i.kind == FeasibilityKind.tooLong) &&
      current.stops.where((s) => !s.isCompleted).length > 1) {
    final removable = current.stops.where((s) => !s.isCompleted).toList()
      ..sort((a, b) {
        final ma = isMustVisit(a.placeName, ctx.mustVisit);
        final mb = isMustVisit(b.placeName, ctx.mustVisit);
        if (ma != mb) return ma ? 1 : -1;
        final pa = ctx.catalog?.byId(a.verifiedPlaceId)?.priority ?? 3;
        final pb = ctx.catalog?.byId(b.verifiedPlaceId)?.priority ?? 3;
        if (pa != pb) return pb.compareTo(pa);
        return b.durationMinutes.compareTo(a.durationMinutes);
      });
    final out = removable.first;
    moved.add(out);
    current = current.copyWith(
      stops: [for (final s in current.stops) if (s.id != out.id) s],
    );
    check = checkDay(current, ctx);
  }
  if (moved.isNotEmpty) {
    notes.add(
      'Moved ${moved.map((s) => s.placeName).join(', ')} out of this day: '
      'not enough daylight.',
    );
  }
  return DayFix(current, [for (final (s, _) in shut) s, ...moved], notes);
}

bool _better(DayCheck a, DayCheck b) {
  if (a.fixableCount != b.fixableCount) return a.fixableCount < b.fixableCount;
  return a.schedule.end < b.schedule.end;
}

List<List<TripStop>> _permutations(List<TripStop> stops) {
  if (stops.length <= 1) return [List.of(stops)];
  final out = <List<TripStop>>[];
  for (var i = 0; i < stops.length; i++) {
    final rest = [...stops.take(i), ...stops.skip(i + 1)];
    for (final p in _permutations(rest)) {
      out.add([stops[i], ...p]);
    }
  }
  return out;
}

List<TripStop> _nearestNeighbour(List<TripStop> stops, LatLng? from) {
  final left = List.of(stops);
  final out = <TripStop>[];
  var here = from ??
      left.firstWhere((s) => s.hasValidCoordinates, orElse: () => left.first).coordinates;
  while (left.isNotEmpty) {
    left.sort(
      (a, b) => _distance(here, a.coordinates).compareTo(_distance(here, b.coordinates)),
    );
    final next = left.removeAt(0);
    out.add(next);
    if (next.hasValidCoordinates) here = next.coordinates;
  }
  return out;
}

/// Fixes every day of [plan] (see [autoFixDay]) and finds a home for the
/// stops taken out: a later day first, then an earlier one, where the stop
/// fits without breaking that day. A stop that fits nowhere is left out,
/// and the day says so in its tip.
TripPlan autoFixPlan(
  TripPlan plan, {
  TransitIndex? index,
  PlaceCatalog? catalog,
  double walkKm = 1.0,
}) {
  if (plan.days.isEmpty) return plan;
  DayContext ctx(TripPlan p, int i) =>
      contextForDay(p, i, index: index, catalog: catalog, walkKm: walkKm);

  var days = List<TripDayPlan>.of(plan.days);
  final notesByDay = <int, List<String>>{};
  final homeless = <(int, TripStop)>[];
  for (var i = 0; i < days.length; i++) {
    final fix = autoFixDay(days[i], ctx(plan.copyWith(days: days), i));
    days[i] = fix.day;
    notesByDay.putIfAbsent(i, () => []).addAll(fix.notes);
    homeless.addAll([for (final s in fix.movedOut) (i, s)]);
  }

  // After a long journey there, Day 1 stays light (see [lightFirstDay]).
  final longJourney =
      plan.gettingThere.fold(0, (sum, l) => sum + (l.durationMinutes ?? 0)) >=
      6 * 60;
  for (final (from, stop) in homeless) {
    final order = [
      for (var j = from + 1; j < days.length; j++) j,
      for (var j = from - 1; j >= 0; j--)
        if (!(j == 0 && longJourney && days[0].stops.length >= 2)) j,
    ];
    var placed = false;
    for (final j in order) {
      final trial = days[j].copyWith(stops: [...days[j].stops, stop]);
      final trialPlan = plan.copyWith(days: [...days]..[j] = trial);
      final c = checkDay(trial, ctx(trialPlan, j));
      if (c.fixableCount == 0) {
        days[j] = trial;
        notesByDay.putIfAbsent(j, () => []).add(
          'Added ${stop.placeName} here from Day ${days[from].dayNumber}.',
        );
        placed = true;
        break;
      }
    }
    if (!placed) {
      final why = closedAllDay(stop, ctx(plan.copyWith(days: days), from));
      notesByDay.putIfAbsent(from, () => []).add(
        why == null
            ? 'Left out ${stop.placeName}: it did not fit in any day.'
            : 'Left out ${stop.placeName}: it is $why, and no other day '
                  'had room.',
      );
    }
  }

  days = [
    for (var i = 0; i < days.length; i++)
      (notesByDay[i] ?? const []).isEmpty
          ? days[i]
          : days[i].copyWith(
              dayTip: [
                if (days[i].dayTip != null && days[i].dayTip!.isNotEmpty)
                  days[i].dayTip!,
                ...notesByDay[i]!,
              ].join(' '),
            ),
  ];
  return plan.copyWith(days: days);
}

/// Where a day's places are in another town with no bus back the same day
/// (Sangla from Kalpa: the bus gets in at noon, the last one back leaves
/// at noon), plans the night there instead, as the warning advises. Kept
/// only when it leaves fewer days with an issue and no more failing days,
/// so it never makes a plan worse. Never on the last day (the journey home
/// leaves from the base).
TripPlan stayWhereTheBusEnds(
  TripPlan plan, {
  TransitIndex? index,
  PlaceCatalog? catalog,
  double walkKm = 1.0,
}) {
  if (index == null || index.isEmpty || plan.days.length < 2) return plan;
  DayContext ctx(TripPlan p, int i) =>
      contextForDay(p, i, index: index, catalog: catalog, walkKm: walkKm);
  ({int withIssues, int failing}) score(TripPlan p) {
    var withIssues = 0;
    var failing = 0;
    for (var i = 0; i < p.days.length; i++) {
      final issues = checkDay(p.days[i], ctx(p, i)).issues;
      if (issues.isEmpty) continue;
      withIssues++;
      if (issues.any(
        (x) =>
            x.kind == FeasibilityKind.tooLong ||
            x.kind == FeasibilityKind.closed,
      )) {
        failing++;
      }
    }
    return (withIssues: withIssues, failing: failing);
  }

  // [p] with day [i] sleeping in the town its places end in, or null when
  // that day has no bus problem to solve that way.
  TripPlan? stayAt(TripPlan p, int i) {
    if (i >= p.days.length - 1) return null;
    final day = p.days[i];
    if ((day.sleepAt ?? '').isNotEmpty) return null;
    final c = ctx(p, i);
    if (!checkDay(day, c).issues.any((x) => x.kind == FeasibilityKind.lastBus)) {
      return null;
    }
    final towns = dayTowns(day, index, startFrom: c.startFrom ?? c.sleepAt);
    if (towns.length < 2) return null;
    final town = towns.last;
    if (town.id == c.sleepAt?.id) return null;
    final days = List<TripDayPlan>.of(p.days);
    days[i] = day.copyWith(
      sleepAt: town.town,
      dayTip: [
        if ((day.dayTip ?? '').isNotEmpty) day.dayTip!,
        'Stay the night in ${town.town}: no bus goes back to '
            '${c.sleepAt?.town ?? 'your base'} in time the same day.',
      ].join(' '),
    );
    return p.copyWith(days: days);
  }

  var current = plan;
  var best = score(current);
  bool keep(TripPlan? trial) {
    if (trial == null) return false;
    final s = score(trial);
    if (s.withIssues < best.withIssues && s.failing <= best.failing) {
      current = trial;
      best = s;
      return true;
    }
    return false;
  }

  final last = current.days.length - 1;
  for (var i = 0; i < last; i++) {
    keep(stayAt(current, i));
  }
  // The last day can't end elsewhere (the journey home leaves from the
  // base): swap its places with an earlier day's and sleep out there.
  final lastCheck = checkDay(current.days[last], ctx(current, last));
  if (lastCheck.issues.any((x) => x.kind == FeasibilityKind.lastBus)) {
    for (var j = last - 1; j >= 0; j--) {
      final days = List<TripDayPlan>.of(current.days);
      final a = days[j];
      final b = days[last];
      if (a.stops.any((s) => s.isCompleted) ||
          b.stops.any((s) => s.isCompleted) ||
          (a.sleepAt ?? '').isNotEmpty) {
        continue;
      }
      days[j] = b.copyWith(dayNumber: a.dayNumber);
      days[last] = a.copyWith(dayNumber: b.dayNumber);
      if (keep(stayAt(current.copyWith(days: days), j))) break;
    }
  }
  return current;
}

/// Live mode: after running [delayMinutes] late (from [nowMinute] when the
/// day is today, else from the planned start), which stops still ahead
/// fit before dark ([keep]) and which don't ([drop], least important
/// first out). Done stops are ignored.
({List<TripStop> keep, List<TripStop> drop}) replanForDelay(
  TripDayPlan day,
  DayContext ctx, {
  required int delayMinutes,
  int? nowMinute,
}) {
  final base = checkDay(day, ctx);
  final ahead = [for (final s in day.stops) if (!s.isCompleted) s];
  final start = (nowMinute ?? base.schedule.start) + delayMinutes;
  final drop = <TripStop>[];
  var keep = List.of(ahead);
  int endOf(List<TripStop> stops) => scheduleDay(
    day.copyWith(stops: stops),
    startMinute: start,
    startPoint: ctx.startFrom?.location,
    hills: ctx.hills,
    walkKm: ctx.walkKm,
  ).end;
  while (keep.isNotEmpty && endOf(keep) > base.endOfDay) {
    final out = (List.of(keep)
          ..sort((a, b) {
            final pa = ctx.catalog?.byId(a.verifiedPlaceId)?.priority ?? 3;
            final pb = ctx.catalog?.byId(b.verifiedPlaceId)?.priority ?? 3;
            if (pa != pb) return pb.compareTo(pa);
            return b.durationMinutes.compareTo(a.durationMinutes);
          }))
        .first;
    drop.add(out);
    keep = [for (final s in keep) if (s.id != out.id) s];
  }
  return (keep: keep, drop: drop);
}

/// Towns on the timetable to sleep in before [high], coming from
/// [lastNight] metres: higher than last night, at least 150 m lower than
/// [high], and within 150 km of it. The two nearest, lowest first.
List<TransitStop> acclimatisationStops(
  TransitStop high,
  int lastNight,
  TransitIndex? index,
) {
  final top = high.altitudeM;
  if (index == null || top == null) return const [];
  final near = [
    for (final s in index.stops.values)
      if (s.altitudeM case final a?
          when a > lastNight &&
              a >= 2000 &&
              a <= top - 150 &&
              s.town != high.town &&
              _distance(s.location, high.location) <= 150000)
        s,
  ]..sort(
      (a, b) => _distance(a.location, high.location)
          .compareTo(_distance(b.location, high.location)),
    );
  final towns = <String>{};
  final picked = [
    for (final s in near)
      if (towns.add(s.town)) s,
  ].take(2).toList()
    ..sort((a, b) => a.altitudeM!.compareTo(b.altitudeM!));
  return picked;
}

/// [day] with its stops in Morning → Afternoon → Evening → Night order
/// (keeping the order within a slot), so the "Evening" market isn't first.
/// A day with timed legs between stops is left as it is: its order is the
/// buses'.
TripDayPlan inSlotOrder(TripDayPlan day) {
  if (day.stops.any((s) => s.legFromPrevious != null)) return day;
  // A place that only opens in the evening (an aarti) is an evening stop,
  // whatever slot it was given.
  final stops = [
    for (final s in day.stops)
      opensOnlyInEvening(s) && slotRank(s.timeSlot) < 2
          ? s.copyWith(timeSlot: 'Evening')
          : s,
  ];
  if (stops.any((s) => !day.stops.contains(s))) {
    day = day.copyWith(stops: stops);
  }
  final indexed = [for (var i = 0; i < day.stops.length; i++) (i, day.stops[i])];
  indexed.sort((a, b) {
    final bySlot = slotRank(a.$2.timeSlot).compareTo(slotRank(b.$2.timeSlot));
    return bySlot != 0 ? bySlot : a.$1.compareTo(b.$1);
  });
  final sorted = [for (final e in indexed) e.$2];
  var same = true;
  for (var i = 0; i < sorted.length; i++) {
    if (!identical(sorted[i], day.stops[i])) same = false;
  }
  return same ? day : day.copyWith(stops: sorted);
}

/// Whether [stop]'s own hours start at 4 PM or later on every day it's
/// open (an evening aarti, a night market).
bool opensOnlyInEvening(TripStop stop) {
  final hours = OpeningHours.parse(stop.openingHours);
  if (hours == null || hours.isAlwaysOpen) return false;
  var any = false;
  for (var d = 1; d <= 7; d++) {
    final ranges = hours.on(d);
    if (ranges == null) return false;
    for (final r in ranges) {
      if (r.start < 16 * 60) return false;
      any = true;
    }
  }
  return any;
}

/// True when a journey leaving at [departs] (minutes after midnight) goes
/// between 5 AM and noon: too early to see anything on that day.
bool leavesBeforeNoon(int departs) {
  final m = departs % 1440;
  return m >= 5 * 60 && m < 12 * 60;
}

/// True when [plan]'s last day is only for the journey home: it leaves
/// in the morning and the day has no places.
bool endsWithTravelDay(TripPlan plan) {
  final departs = leavesAt(plan.returnJourney);
  return plan.days.length > 1 &&
      departs != null &&
      leavesBeforeNoon(departs) &&
      plan.days.last.stops.isEmpty;
}

/// After a long journey there (6 hours or more), Day 1 keeps at most two
/// stops; the rest go to the later day with the fewest, or are left out
/// with a note when there's no other day.
TripPlan lightFirstDay(TripPlan plan) {
  if (plan.days.isEmpty) return plan;
  final journey = plan.gettingThere.fold(
    0,
    (sum, l) => sum + (l.durationMinutes ?? 0),
  );
  final first = plan.days.first;
  final open = [for (final s in first.stops) if (!s.isCompleted) s];
  if (journey < 6 * 60 || open.length <= 2) return plan;
  final keep = open.take(2).toSet();
  final extra = [for (final s in open) if (!keep.contains(s)) s];
  final days = List<TripDayPlan>.of(plan.days);
  // Never onto a last day that is only for travelling home.
  final lastOpen = endsWithTravelDay(plan) ? days.length - 2 : days.length - 1;
  final note = lastOpen >= 1
      ? 'Kept Day 1 light after the long journey; '
            '${extra.map((s) => s.placeName).join(', ')} moved to a later day.'
      : 'Kept the day light after the long journey; left out '
            '${extra.map((s) => s.placeName).join(', ')}.';
  days[0] = first.copyWith(
    stops: [for (final s in first.stops) if (!extra.contains(s)) s],
    dayTip: [?first.dayTip, note].join(' '),
  );
  for (final s in extra) {
    if (lastOpen < 1) break;
    var target = 1;
    for (var i = 2; i <= lastOpen; i++) {
      if (days[i].stops.length < days[target].stops.length) target = i;
    }
    days[target] = days[target].copyWith(stops: [...days[target].stops, s]);
  }
  return plan.copyWith(days: days);
}
