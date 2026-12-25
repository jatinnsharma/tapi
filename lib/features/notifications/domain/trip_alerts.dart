import '../../planner/domain/trip_leg.dart';
import '../../planner/domain/trip_plan.dart';

/// A one-off notification for a trip: "Your bus leaves in 90 minutes".
class TripAlert {
  const TripAlert({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
  });

  /// Notification id, in [tripAlertIds].
  final int id;
  final DateTime at;
  final String title;
  final String body;
}

/// Notification ids kept for trip alerts (one trip's worth at a time), apart
/// from the repeating reminders' (1 to 3).
const tripAlertFirstId = 7000;
const tripAlertMaxCount = 60;
Iterable<int> get tripAlertIds =>
    Iterable.generate(tripAlertMaxCount, (i) => tripAlertFirstId + i);

/// How long before a bus the alert comes: long-distance buses earlier (to
/// get to the bus stand), local ones closer to the time.
Duration leadTimeFor(TripLeg leg) =>
    (leg.durationMinutes ?? 0) >= 4 * 60
    ? const Duration(minutes: 90)
    : const Duration(minutes: 30);

/// When each leg of [legs] leaves, the first on [firstDay] and each next
/// one at its time after the one before arrives (so the 7:00 AM shuttle
/// after an overnight bus is the next morning). Legs with no time are
/// skipped.
List<({TripLeg leg, DateTime departs})> scheduleLegs(
  List<TripLeg> legs,
  DateTime firstDay,
) {
  final out = <({TripLeg leg, DateTime departs})>[];
  DateTime? ready;
  for (final leg in legs) {
    final at = leg.departsMinutes;
    if (at == null) continue;
    final base = ready ?? DateTime(firstDay.year, firstDay.month, firstDay.day);
    var departs = DateTime(base.year, base.month, base.day, at ~/ 60, at % 60);
    if (ready != null) {
      while (departs.isBefore(ready)) {
        departs = DateTime(
          departs.year,
          departs.month,
          departs.day + 1,
          departs.hour,
          departs.minute,
        );
      }
    }
    out.add((leg: leg, departs: departs));
    ready = departs.add(Duration(minutes: leg.durationMinutes ?? 0));
  }
  return out;
}

/// The day the journey there leaves so that it arrives on the trip's first
/// day: the day before for an overnight bus.
DateTime departureDayFor(List<TripLeg> gettingThere, DateTime startDate) {
  final day = DateTime(startDate.year, startDate.month, startDate.day);
  final timed = scheduleLegs(gettingThere, day);
  if (timed.isEmpty) return day;
  final last = timed.last;
  final arrives = last.departs.add(
    Duration(minutes: last.leg.durationMinutes ?? 0),
  );
  final daysLate = DateTime(arrives.year, arrives.month, arrives.day)
      .difference(day)
      .inDays;
  return DateTime(day.year, day.month, day.day - daysLate);
}

/// Every timed ride of [plan] with when it leaves: the journey there (timed
/// so it arrives on day 1), the bus legs within days, and the journey back
/// on the last day. Empty without a start date.
List<({TripLeg leg, DateTime departs})> tripRides(TripPlan plan) {
  final start = plan.startDate;
  if (start == null) return const [];
  final day1 = DateTime(start.year, start.month, start.day);
  return [
    ...scheduleLegs(plan.gettingThere, departureDayFor(plan.gettingThere, day1)),
    for (final day in plan.days)
      for (var i = 0; i < day.stops.length; i++)
        if (day.legInto(i) case final leg? when leg.mode.isScheduled)
          ...scheduleLegs(
            [leg],
            DateTime(day1.year, day1.month, day1.day + day.dayNumber - 1),
          ),
    ...scheduleLegs(
      plan.returnJourney,
      DateTime(day1.year, day1.month, day1.day + plan.daysCount - 1),
    ),
  ];
}

/// Alerts before every timed bus of [plan] after [now] (see [tripRides]).
List<TripAlert> tripAlertsFor(TripPlan plan, DateTime now) {
  final alerts = <TripAlert>[];
  for (final t in tripRides(plan)) {
    final at = t.departs.subtract(leadTimeFor(t.leg));
    if (!at.isAfter(now)) continue;
    if (alerts.length >= tripAlertMaxCount) break;
    final leg = t.leg;
    final who = [?leg.operator, ?leg.serviceName].join(' ');
    final route = [?leg.from, ?leg.to].join(' → ');
    final minutes = leadTimeFor(leg).inMinutes;
    alerts.add(
      TripAlert(
        id: tripAlertFirstId + alerts.length,
        at: at,
        title: '${leg.mode.label} at ${formatClock(leg.departsMinutes!)}'
            '${route.isEmpty ? '' : ': $route'}',
        body: [
          'Leaves in $minutes minutes${who.isEmpty ? '' : ' ($who)'}.',
          if (leg.boardingPoint != null) 'Board at ${leg.boardingPoint}.',
          if (leg.approximate) 'Time is approximate: check at the stand.',
        ].join(' '),
      ),
    );
  }
  alerts.sort((a, b) => a.at.compareTo(b.at));
  return alerts;
}
