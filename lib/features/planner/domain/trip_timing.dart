import '../../notifications/domain/trip_alerts.dart';
import 'leave_planner.dart' show WorkWeek, dateOnly, dayTime;
import 'trip_leg.dart';

// When a trip really starts and ends: from leaving home to being back, with
// the nights to stay, the nights on the road, and the office leaves it takes.

/// From home to the bus stand or station, and back at the end.
const toStationMinutes = 45;

/// Whether a ride leaving at [departs] (minutes after midnight) can be
/// caught by someone free to leave home at [leaveAfter].
bool canCatch(int departs, int? leaveAfter) =>
    leaveAfter == null || departs % 1440 >= leaveAfter + toStationMinutes;

/// Whether a journey arriving at [arrives] gets home by [homeBy]. Both are
/// minutes after midnight of the trip's last day (past 1440 for the next
/// morning).
bool homeInTime(int arrives, int? homeBy) =>
    homeBy == null || arrives + toStationMinutes <= homeBy;

/// "6:00 PM", for the time to leave after.
String leaveAfterText(int minutes) => formatClock(minutes);

/// "8:00 PM on the last day" or "8:00 AM the next morning".
String homeByText(int minutes) => minutes < 1440
    ? '${formatClock(minutes)} on the last day'
    : '${formatClock(minutes % 1440)} the next morning';

/// A trip from door to door.
class TripTimeline {
  const TripTimeline({
    required this.leaves,
    required this.reaches,
    required this.startsBack,
    required this.home,
    required this.stayNights,
    required this.roadNights,
    required this.leaveDays,
    this.problems = const [],
  });

  /// When the first ride leaves, and when the last one gets there.
  final DateTime leaves;
  final DateTime reaches;

  /// When to walk out of the door to catch the first ride.
  DateTime get leavesHome =>
      leaves.subtract(const Duration(minutes: toStationMinutes));

  /// When the first ride home leaves, and when the traveller is home.
  final DateTime startsBack;
  final DateTime home;

  /// Nights to book a room for, and nights spent travelling.
  final int stayNights;
  final int roadNights;

  /// Workdays the trip takes from the office.
  final List<DateTime> leaveDays;

  /// What doesn't fit the traveller's own times, in plain words.
  final List<String> problems;

  /// "3 days there, 2 nights to stay and 2 on the road."
  String nightsText(int days) {
    String n(int count, String one) => '$count $one${count == 1 ? '' : 's'}';
    return '${n(days, 'day')} there, ${n(stayNights, 'night')} to stay'
        '${roadNights == 0 ? '' : ' and $roadNights on the road'}.';
  }

  /// "Office leaves: 2 (Mon 28, Tue 29)." or "No office leave needed."
  String get leavesText {
    if (leaveDays.isEmpty) return 'No office leave needed.';
    final days = [
      for (final d in leaveDays) '${dayTime(d).split(' ').first} ${d.day}',
    ];
    return 'Office leaves: ${leaveDays.length} (${days.join(', ')}).';
  }
}

/// The timeline of a trip whose Day 1 is [start], from the rides [there] and
/// [back]. Null when either has no times, so nothing is guessed.
TripTimeline? timelineFor({
  required List<TripLeg> there,
  required List<TripLeg> back,
  required DateTime start,
  required int days,
  WorkWeek week = const WorkWeek(),
  int? leaveAfter,
  int? homeBy,
}) {
  final day1 = dateOnly(start);
  final lastDay = DateTime(day1.year, day1.month, day1.day + days - 1);
  final out = scheduleLegs(there, departureDayFor(there, day1));
  final home = scheduleLegs(back, lastDay);
  if (out.isEmpty || home.isEmpty) return null;
  if (out.last.leg.durationMinutes == null ||
      home.last.leg.durationMinutes == null) {
    return null;
  }
  final leaves = out.first.departs;
  final reaches = out.last.departs.add(
    Duration(minutes: out.last.leg.durationMinutes!),
  );
  final startsBack = home.first.departs;
  final homeAt = home.last.departs.add(
    Duration(minutes: home.last.leg.durationMinutes! + toStationMinutes),
  );
  int nights(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  final stay = days - 1;

  final off = <DateTime>[];
  for (var i = 0; i <= nights(leaves, homeAt); i++) {
    final day = DateTime(leaves.year, leaves.month, leaves.day + i);
    if (!week.isWorkday(day)) continue;
    final from = day.add(Duration(minutes: week.officeStart));
    final to = day.add(Duration(minutes: week.officeEndOn(day)));
    final leavesHome = leaves.subtract(
      const Duration(minutes: toStationMinutes),
    );
    // Away for any part of office hours takes the day.
    if (leavesHome.isBefore(to) && homeAt.isAfter(from)) off.add(day);
  }

  final homeMinute =
      nights(lastDay, homeAt) * 1440 + homeAt.hour * 60 + homeAt.minute;
  return TripTimeline(
    leaves: leaves,
    reaches: reaches,
    startsBack: startsBack,
    home: homeAt,
    stayNights: stay,
    roadNights: (nights(leaves, homeAt) - stay).clamp(0, 99),
    leaveDays: off,
    problems: timingProblems(
      departs: leaves.hour * 60 + leaves.minute,
      home: homeMinute,
      leaveAfter: leaveAfter,
      homeBy: homeBy,
    ),
  );
}

/// Where the rides miss the traveller's own times: [departs] is the first
/// ride's, [home] is when they're home, after midnight of the last day.
List<String> timingProblems({
  int? departs,
  int? home,
  int? leaveAfter,
  int? homeBy,
}) => [
  if (departs != null && !canCatch(departs, leaveAfter))
    'Your ride leaves at ${formatClock(departs)}, too early if you can leave '
        'home only after ${leaveAfterText(leaveAfter!)}. No later one is '
        'listed: leave earlier that day, or start a day later.',
  if (home != null && homeBy != null && home > homeBy)
    'You would be home around ${homeByText(home)}, later than you want '
        '(${homeByText(homeBy)}). Start back a day earlier, or keep that day '
        'free.',
];
