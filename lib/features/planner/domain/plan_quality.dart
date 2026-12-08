import '../../places/domain/verified_place.dart';
import '../../transit/domain/transit_index.dart';
import 'day_feasibility.dart';
import 'trip_leg.dart';
import 'trip_plan.dart';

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
  });

  final String destination;

  /// Bus, shared-jeep, train and flight legs with a departure time.
  final int timedLegs;

  /// Of [timedLegs], the ones the timetable has at that time.
  final int verifiedLegs;
  final int days;

  /// Days with at least one feasibility issue.
  final int failingDays;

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
}) {
  final legs = <TripLeg>[
    ...plan.gettingThere,
    ...plan.returnJourney,
    for (final day in plan.days)
      for (var i = 0; i < day.stops.length; i++) ?day.legInto(i),
  ].where((l) => l.mode.isScheduled && l.departsMinutes != null).toList();

  var verified = 0;
  for (final leg in legs) {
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
  final issues = <String>[];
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
      failing++;
      issues.addAll([
        for (final issue in check.issues)
          'Day ${plan.days[i].dayNumber}: ${issue.message}',
      ]);
    }
  }

  var covered = 0;
  final invented = <String>[];
  if (catalog != null && !catalog.isEmpty) {
    for (final stop in plan.days.expand((d) => d.stops)) {
      if (!stop.hasValidCoordinates) continue;
      if (catalog.near(stop.coordinates, km: 30).isEmpty) continue;
      covered++;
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
  int get invented => trips.fold(0, (a, t) => a + t.invented.length);

  double get legsVerifiedPct =>
      timedLegs == 0 ? 100 : verifiedLegs * 100 / timedLegs;

  Map<String, dynamic> toJson() => {
    'trips': trips.length,
    'legsVerifiedPct': double.parse(legsVerifiedPct.toStringAsFixed(1)),
    'failingDays': failingDays,
    'days': days,
    'invented': invented,
  };

  /// A plain-text table: one row per trip, then the totals.
  String report() {
    final b = StringBuffer()
      ..writeln('Planner quality: ${trips.length} trips')
      ..writeln('trip | legs ok | failing days | invented');
    for (final t in trips) {
      b.writeln(
        '${t.destination} | ${t.verifiedLegs}/${t.timedLegs} | '
        '${t.failingDays}/${t.days} | ${t.invented.length}',
      );
    }
    b
      ..writeln('---')
      ..writeln('Legs verified: ${legsVerifiedPct.toStringAsFixed(1)}% '
          '($verifiedLegs/$timedLegs)')
      ..writeln('Failing days: $failingDays/$days')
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
    return out;
  }
}
