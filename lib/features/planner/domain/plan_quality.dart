import '../../places/domain/verified_place.dart';
import '../../explore/domain/curated_places.dart' show isCuratedId;
import '../../transit/domain/route_modes.dart';
import '../../transit/domain/timetable_bus_lookup.dart';
import '../../transit/domain/transit_index.dart';
import 'day_feasibility.dart';
import 'planner_input.dart';
import 'trip_leg.dart';
import 'trip_plan.dart';
import 'trip_summary.dart';

/// How good a generated plan is, by the three numbers the planner is
/// judged on: timed legs that match the timetable, days that fail the
/// feasibility check, and stops the AI made up in an area the verified
/// place data covers.
class PlanQuality {
  const PlanQuality({
    required this.destination,
    required this.timedLegs,
    required this.verifiedLegs,
    required this.days,
    required this.failingDays,
    required this.coveredStops,
    required this.invented,
    this.issues = const [],
    this.warningDays = 0,
    this.daysWithIssues = 0,
    this.closedStops = 0,
    this.noLunchDays = 0,
    this.packedArrivalDays = 0,
    this.missedOvernight = 0,
    this.thinDays = 0,
  });

  final String destination;

  /// Bus, shared-jeep, train and flight legs with a departure time.
  final int timedLegs;

  /// Of [timedLegs], the ones the timetable has at that time.
  final int verifiedLegs;
  final int days;

  /// Days that don't work: too long (past dark, past the journey home,
  /// before the journey gets in) or a place closed on arrival.
  final int failingDays;

  /// Days that work but carry a warning: last bus, altitude, season.
  final int warningDays;

  /// Days with any issue at all (the first baseline's "failing days").
  final int daysWithIssues;

  /// Stops planned when the place is closed.
  final int closedStops;

  /// Days that run through lunchtime with no lunch break or meal stop.
  final int noLunchDays;

  /// Day 1 after a long journey (6 h or more) with more than two stops.
  final int packedArrivalDays;

  /// 1 when the journey there goes by day (a hotel night on arrival)
  /// though an overnight bus or train ran that would have saved it; not
  /// counted on luxury trips, where a daytime flight is the pick.
  final int missedOvernight;

  /// Days with one place or none while places were left out of the plan
  /// (not counting a last day kept for the journey home).
  final int thinDays;

  /// Stops in an area the verified place data covers.
  final int coveredStops;

  /// Names of covered stops that match no verified place.
  final List<String> invented;

  /// "Day 2: Too much for one day…", for the report.
  final List<String> issues;

  /// Share of timed legs found in the timetable, 0–100 (100 with none).
  double get legsVerifiedPct =>
      timedLegs == 0 ? 100 : verifiedLegs * 100 / timedLegs;

  Map<String, dynamic> toJson() => {
    'destination': destination,
    'timedLegs': timedLegs,
    'verifiedLegs': verifiedLegs,
    'legsVerifiedPct': double.parse(legsVerifiedPct.toStringAsFixed(1)),
    'days': days,
    'failingDays': failingDays,
    'warningDays': warningDays,
    'daysWithIssues': daysWithIssues,
    'closedStops': closedStops,
    'noLunchDays': noLunchDays,
    'packedArrivalDays': packedArrivalDays,
    'missedOvernight': missedOvernight,
    'thinDays': thinDays,
    'coveredStops': coveredStops,
    'invented': invented,
    'issues': issues,
  };
}

/// Measures [plan]. Without a timetable no leg counts as verified; without
/// place data nothing counts as invented.
PlanQuality measurePlan(
  TripPlan plan, {
  TransitIndex? index,
  PlaceCatalog? catalog,
  RouteModesCatalog? routes,
}) {
  final legs = <TripLeg>[
    ...plan.gettingThere,
    ...plan.returnJourney,
    for (final day in plan.days)
      for (var i = 0; i < day.stops.length; i++) ?day.legInto(i),
  ].where((l) => l.mode.isScheduled && l.departsMinutes != null).toList();

  var verified = 0;
  for (final leg in legs) {
    // Trains and flights are checked against the route table.
    if (leg.mode == TripLegMode.train || leg.mode == TripLegMode.flight) {
      if (routes != null &&
          routes.routes.any(
            (r) => r.departs == leg.departs && r.name == leg.serviceName,
          )) {
        verified++;
      }
      continue;
    }
    final from = index?.matchStop(leg.from);
    final to = index?.matchStop(leg.to);
    if (index == null || from == null || to == null) continue;
    final at = leg.departsMinutes;
    if (index
        .trips(from.id, to.id, expandShuttles: true)
        .any((t) => t.departs == at)) {
      verified++;
    }
  }

  var failing = 0;
  var warning = 0;
  var withIssues = 0;
  var closed = 0;
  var noLunch = 0;
  var packedArrival = 0;
  final issues = <String>[];
  final journeyMinutes = plan.gettingThere.fold(
    0,
    (sum, l) => sum + (l.durationMinutes ?? 0),
  );
  for (var i = 0; i < plan.days.length; i++) {
    final check = checkDay(
      plan.days[i],
      contextForDay(
        plan,
        i,
        index: index,
        catalog: catalog,
        walkKm: plan.walking.walkKm,
      ),
    );
    if (!check.ok) {
      withIssues++;
      final hard = check.issues.any(
        (x) =>
            x.kind == FeasibilityKind.tooLong ||
            x.kind == FeasibilityKind.closed,
      );
      if (hard) {
        failing++;
      } else {
        warning++;
      }
      closed += check.issues
          .where((x) => x.kind == FeasibilityKind.closed)
          .length;
      issues.addAll([
        for (final issue in check.issues)
          'Day ${plan.days[i].dayNumber}: ${issue.message}',
      ]);
    }
    final schedule = check.schedule;
    final meal = schedule.stops.any(
      (s) => isMealStop(s.stop) && s.leave >= lunchFrom - 60,
    );
    if (schedule.stops.isNotEmpty &&
        schedule.start < 12 * 60 &&
        schedule.end > 15 * 60 + 30 &&
        schedule.lunchAt == null &&
        !meal) {
      noLunch++;
    }
    if (i == 0 && journeyMinutes >= 6 * 60 && plan.days[i].stops.length > 2) {
      packedArrival++;
    }
  }

  var thin = 0;
  if (plan.notInPlan.isNotEmpty) {
    final travelHome = endsWithTravelDay(plan);
    for (var i = 0; i < plan.days.length; i++) {
      if (travelHome && i == plan.days.length - 1) continue;
      if (plan.days[i].stops.length <= 1) thin++;
    }
  }

  var missedOvernight = 0;
  final from = plan.travelingFrom;
  final there = journeySpan(plan.gettingThere);
  if (routes != null &&
      from != null &&
      there != null &&
      plan.budget != TripBudget.luxury &&
      !(there.departs >= 16 * 60 && there.arrives >= 1440 + 4 * 60)) {
    final modes = availableModes(
      routes,
      from,
      plan.destination,
      buses: index == null || index.isEmpty
          ? const NoBuses()
          : TimetableBusLookup(index, routes, budget: plan.budget),
      day: plan.startDate,
      budget: plan.budget,
    );
    if (modes != null && modes.options.any((o) => o.overnight)) {
      missedOvernight = 1;
    }
  }

  var covered = 0;
  final invented = <String>[];
  if (catalog != null && !catalog.isEmpty) {
    for (final stop in plan.days.expand((d) => d.stops)) {
      if (!stop.hasValidCoordinates) continue;
      if (catalog.near(stop.coordinates, km: 30).isEmpty) continue;
      covered++;
      // The app's own checked places (passport spots) aren't made up.
      if (stop.placeId case final id? when isCuratedId(id)) continue;
      if (catalog.match(stop.placeName, near: stop.coordinates) == null) {
        invented.add(stop.placeName);
      }
    }
  }

  return PlanQuality(
    destination: plan.destination,
    timedLegs: legs.length,
    verifiedLegs: verified,
    days: plan.days.length,
    failingDays: failing,
    coveredStops: covered,
    invented: invented,
    issues: issues,
    warningDays: warning,
    daysWithIssues: withIssues,
    closedStops: closed,
    noLunchDays: noLunch,
    packedArrivalDays: packedArrival,
    missedOvernight: missedOvernight,
    thinDays: thin,
  );
}

/// Totals over a test set, for the report and the baseline.
class QualitySummary {
  const QualitySummary(this.trips);

  final List<PlanQuality> trips;

  int get timedLegs => trips.fold(0, (a, t) => a + t.timedLegs);
  int get verifiedLegs => trips.fold(0, (a, t) => a + t.verifiedLegs);
  int get days => trips.fold(0, (a, t) => a + t.days);
  int get failingDays => trips.fold(0, (a, t) => a + t.failingDays);
  int get warningDays => trips.fold(0, (a, t) => a + t.warningDays);
  int get daysWithIssues => trips.fold(0, (a, t) => a + t.daysWithIssues);
  int get closedStops => trips.fold(0, (a, t) => a + t.closedStops);
  int get noLunchDays => trips.fold(0, (a, t) => a + t.noLunchDays);
  int get packedArrivalDays =>
      trips.fold(0, (a, t) => a + t.packedArrivalDays);
  int get missedOvernight => trips.fold(0, (a, t) => a + t.missedOvernight);
  int get thinDays => trips.fold(0, (a, t) => a + t.thinDays);
  int get invented => trips.fold(0, (a, t) => a + t.invented.length);

  double get legsVerifiedPct =>
      timedLegs == 0 ? 100 : verifiedLegs * 100 / timedLegs;

  Map<String, dynamic> toJson() => {
    'trips': trips.length,
    'legsVerifiedPct': double.parse(legsVerifiedPct.toStringAsFixed(1)),
    'failingDays': failingDays,
    'warningDays': warningDays,
    'daysWithIssues': daysWithIssues,
    'days': days,
    'invented': invented,
    'closedStops': closedStops,
    'noLunchDays': noLunchDays,
    'packedArrivalDays': packedArrivalDays,
    'missedOvernight': missedOvernight,
    'thinDays': thinDays,
  };

  /// A plain-text table: one row per trip, then the totals.
  String report() {
    final b = StringBuffer()
      ..writeln('Planner quality: ${trips.length} trips')
      ..writeln('trip | legs ok | failing days | warning days | invented');
    for (final t in trips) {
      b.writeln(
        '${t.destination} | ${t.verifiedLegs}/${t.timedLegs} | '
        '${t.failingDays}/${t.days} | ${t.warningDays} | ${t.invented.length}',
      );
    }
    b
      ..writeln('---')
      ..writeln('Legs verified: ${legsVerifiedPct.toStringAsFixed(1)}% '
          '($verifiedLegs/$timedLegs)')
      ..writeln('Failing days: $failingDays/$days')
      ..writeln('Warning-only days: $warningDays')
      ..writeln('Days with any issue: $daysWithIssues/$days')
      ..writeln('Closed stops: $closedStops')
      ..writeln('Days without lunch: $noLunchDays')
      ..writeln('Packed arrival days: $packedArrivalDays')
      ..writeln('Hotel night where an overnight journey ran: $missedOvernight')
      ..writeln('Thin days while places were left out: $thinDays')
      ..writeln('Invented places: $invented');
    return b.toString();
  }

  /// Where this run is worse than [baseline] (a saved [toJson]): fewer
  /// verified legs, more failing days or more invented places. Empty when
  /// it's as good or better.
  List<String> regressionsAgainst(Map<String, dynamic> baseline) {
    final out = <String>[];
    final pct = (baseline['legsVerifiedPct'] as num?)?.toDouble();
    final failing = (baseline['failingDays'] as num?)?.toInt();
    final made = (baseline['invented'] as num?)?.toInt();
    if (pct != null && legsVerifiedPct + 0.05 < pct) {
      out.add('Legs verified fell from $pct% to ${legsVerifiedPct.toStringAsFixed(1)}%.');
    }
    if (failing != null && failingDays > failing) {
      out.add('Failing days rose from $failing to $failingDays.');
    }
    if (made != null && invented > made) {
      out.add('Invented places rose from $made to $invented.');
    }
    // Newer numbers, compared once a baseline has them.
    for (final (key, now) in [
      ('daysWithIssues', daysWithIssues),
      ('closedStops', closedStops),
      ('noLunchDays', noLunchDays),
      ('packedArrivalDays', packedArrivalDays),
      ('missedOvernight', missedOvernight),
      ('thinDays', thinDays),
    ]) {
      final before = (baseline[key] as num?)?.toInt();
      if (before != null && now > before) {
        out.add('$key rose from $before to $now.');
      }
    }
    return out;
  }
}
