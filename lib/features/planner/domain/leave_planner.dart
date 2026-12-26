import 'dart:math' as math;

import '../../transit/domain/route_modes.dart' show TransportMode;
import 'planner_input.dart' show TripBudget;
import 'trip_leg.dart' show formatClock;

// Planning a trip around office days and leaves: which days to take off,
// which bus or train to catch after office, when you're home again, what it
// costs and how tiring it is, with a score out of 100 for each choice.
// Timings and fares come only from the timetables passed in (a ride with no
// listed fare has no price); nothing here makes one up.

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime atMinute(DateTime day, int minute) =>
    dateOnly(day).add(Duration(minutes: minute));

/// The three holidays that fall on the same date every year across India.
/// Others (Holi, Diwali, Eid...) move, and differ by state and office, so
/// they're added by the user ([WorkWeek.holidays]).
bool isNationalHoliday(DateTime d) =>
    (d.month == 1 && d.day == 26) ||
    (d.month == 8 && d.day == 15) ||
    (d.month == 10 && d.day == 2);

/// When you work: weekly offs, office hours, and how long it takes to get
/// from office or home to the bus stand or station.
class WorkWeek {
  const WorkWeek({
    this.offDays = const {DateTime.saturday, DateTime.sunday},
    this.officeStart = 9 * 60 + 30,
    this.officeEnd = 18 * 60 + 30,
    this.toStationMinutes = 45,
    this.holidays = const {},
    this.nationalHolidays = true,
    this.fridayEnd,
  });

  /// Weekdays off (DateTime.monday = 1 … DateTime.sunday = 7).
  final Set<int> offDays;

  /// Minutes after midnight.
  final int officeStart;
  final int officeEnd;

  /// When office ends on a Friday, when that's earlier (or later) than the
  /// other days; null means [officeEnd].
  final int? fridayEnd;

  /// When office ends on [day]: [fridayEnd] on a Friday, else [officeEnd].
  int officeEndOn(DateTime day) =>
      day.weekday == DateTime.friday ? fridayEnd ?? officeEnd : officeEnd;

  /// Office or home to the boarding point, and back home at the end.
  final int toStationMinutes;

  /// Extra days off (dates only): festivals, company holidays.
  final Set<DateTime> holidays;

  /// 26 Jan, 15 Aug and 2 Oct are off.
  final bool nationalHolidays;

  bool isWorkday(DateTime day) {
    final d = dateOnly(day);
    if (offDays.contains(d.weekday)) return false;
    if (holidays.contains(d)) return false;
    if (nationalHolidays && isNationalHoliday(d)) return false;
    return true;
  }

  WorkWeek copyWith({
    Set<int>? offDays,
    int? officeStart,
    int? officeEnd,
    int? toStationMinutes,
    Set<DateTime>? holidays,
    int? fridayEnd,
    bool clearFridayEnd = false,
  }) => WorkWeek(
    offDays: offDays ?? this.offDays,
    officeStart: officeStart ?? this.officeStart,
    officeEnd: officeEnd ?? this.officeEnd,
    toStationMinutes: toStationMinutes ?? this.toStationMinutes,
    holidays: holidays ?? this.holidays,
    nationalHolidays: nationalHolidays,
    fridayEnd: clearFridayEnd ? null : fridayEnd ?? this.fridayEnd,
  );

  Map<String, Object?> toJson() => {
    'offDays': offDays.toList()..sort(),
    'officeStart': officeStart,
    'officeEnd': officeEnd,
    'toStation': toStationMinutes,
    'holidays': [for (final h in holidays) h.toIso8601String()],
    if (fridayEnd != null) 'fridayEnd': fridayEnd,
  };

  factory WorkWeek.fromJson(Map<String, Object?> j) => WorkWeek(
    offDays: {
      for (final d in (j['offDays'] as List? ?? const [6, 7])) (d as num).toInt(),
    },
    officeStart: (j['officeStart'] as num?)?.toInt() ?? 9 * 60 + 30,
    officeEnd: (j['officeEnd'] as num?)?.toInt() ?? 18 * 60 + 30,
    toStationMinutes: (j['toStation'] as num?)?.toInt() ?? 45,
    holidays: {
      for (final h in (j['holidays'] as List? ?? const []))
        if (DateTime.tryParse('$h') case final d?) dateOnly(d),
    },
    fridayEnd: (j['fridayEnd'] as num?)?.toInt(),
  );
}

/// How the user wants to use office leaves.
enum LeaveChoice {
  weekendOnly('Weekend only', 'No office leaves'),
  dayAfter('Monday leave', 'Stretch the weekend'),
  dayBefore('Friday leave', 'Start earlier'),
  both('Friday + Monday', 'A long weekend'),
  more('More leaves', 'Up to your limit'),
  recommend('Recommend for me', 'The best mix');

  const LeaveChoice(this.label, this.description);
  final String label;
  final String description;
}

/// One way to make the journey, as a daily pattern: a bus, a train with a
/// bus on, or a taxi (no timetable: leaves when you like).
class TripRide {
  const TripRide({
    required this.title,
    required this.mode,
    required this.minutes,
    this.departs,
    this.fareInr,
    this.fareMaxInr,
    this.approximate = false,
    this.boardAt,
    this.changes = 0,
    this.perCar = false,
  });

  /// "HRTC Volvo AC", "Train to Kalka, then bus".
  final String title;

  /// The main way of travelling (the longest leg).
  final TransportMode mode;

  /// Minutes after midnight it leaves; null for a taxi or your own car.
  final int? departs;

  /// Door of the first ride to the end of the last, waits included.
  final int minutes;

  /// Per person (per car for a taxi), when the fare is listed.
  final int? fareInr;
  final int? fareMaxInr;
  final bool approximate;

  /// Bus stand or station where it starts.
  final String? boardAt;
  final int changes;

  /// A taxi: the fare is for the car (up to four people).
  final bool perCar;

  bool get flexible => departs == null;

  /// Be there this long before it leaves.
  int get reportingMinutes => switch (mode) {
    TransportMode.flight => 90,
    TransportMode.train => 30,
    TransportMode.taxi => 0,
    _ => 15,
  };

  /// Getting to the boarding point: none for a taxi from the door.
  int doorMinutes(WorkWeek week) =>
      mode == TransportMode.taxi ? 0 : week.toStationMinutes;

  /// The fare for one person, low and high, or null when not listed.
  (int, int)? farePerPerson(int travellers) {
    final low = fareInr;
    if (low == null) return null;
    final high = fareMaxInr ?? low;
    if (!perCar) return (low, high);
    final people = math.max(travellers, 1);
    final cars = (people / 4).ceil();
    return ((low * cars / people).round(), (high * cars / people).round());
  }
}

/// A ride on a given day.
class TimedRide {
  const TimedRide(this.ride, this.departs);
  final TripRide ride;
  final DateTime departs;
  DateTime get arrives => departs.add(Duration(minutes: ride.minutes));

  /// Overnight: leaves in the evening, gets in the next morning.
  bool get overnight =>
      departs.hour >= 17 && dateOnly(arrives).isAfter(dateOnly(departs));

  /// When to leave home or office to catch it.
  DateTime leaveHome(WorkWeek week) => departs.subtract(
    Duration(minutes: ride.reportingMinutes + ride.doorMinutes(week)),
  );

  /// When you're home after it.
  DateTime homeAt(WorkWeek week) =>
      arrives.add(Duration(minutes: ride.doorMinutes(week)));
}

/// "Fri 7:15 PM".
String dayTime(DateTime t) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${days[t.weekday - 1]} ${formatClock(t.hour * 60 + t.minute)}';
}

const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Excellent", "Good"...
String scoreLabel(int score) => score >= 85
    ? 'Excellent'
    : score >= 70
    ? 'Good'
    : score >= 50
    ? 'Possible, with compromises'
    : 'Not recommended';

/// One way to do the trip: which days off, which rides, and how it adds up.
class LeaveScenario {
  const LeaveScenario({
    required this.label,
    required this.leaveDays,
    required this.firstDay,
    required this.lastDay,
    this.there,
    this.back,
    this.leaveHome,
    this.homeAt,
    this.sightMinutes = 0,
    this.hotelNights = 0,
    this.destinationDays = 0,
    this.placesPossible = 0,
    this.costPerPerson,
    this.costComplete = false,
    this.fatigue = 0,
    this.score = 0,
    this.why = const [],
    this.problem,
    this.checkInNote,
    this.officeNote,
    this.leavesBefore = 0,
    this.leavesAfter = 0,
  });

  /// "Weekend only", "+ Fri off".
  final String label;

  /// Leaves taken before the days off (a Friday) and after (a Monday).
  final int leavesBefore;
  final int leavesAfter;

  /// The workdays taken off.
  final List<DateTime> leaveDays;
  final DateTime firstDay;
  final DateTime lastDay;
  final TimedRide? there;
  final TimedRide? back;
  final DateTime? leaveHome;
  final DateTime? homeAt;

  /// Daylight at the destination (8 AM–7 PM), after settling in.
  final int sightMinutes;
  final int hotelNights;
  final int destinationDays;
  final int placesPossible;

  /// For one person: rides, hotel, food and local travel.
  final (int, int)? costPerPerson;

  /// False when a ride's fare isn't listed (the cost leaves it out).
  final bool costComplete;

  /// 0 (fresh) to 100 (exhausted).
  final int fatigue;
  final int score;

  /// Plain reasons for the score, best first.
  final List<String> why;

  /// Why it can't be done, when it can't.
  final String? problem;
  final String? checkInNote;
  final String? officeNote;

  int get leaves => leaveDays.length;
  bool get feasible => problem == null;

  /// Nothing with a timetable, there or back: a taxi or your own car.
  bool get byTaxiOnly =>
      (there?.ride.flexible ?? false) && (back?.ride.flexible ?? false);
  int get roadMinutes => (there?.ride.minutes ?? 0) + (back?.ride.minutes ?? 0);

  /// "Sat 2 – Sun 3 Jan · 2 nights · 0 leaves".
  String get summary {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final a = there?.departs ?? firstDay;
    final b = homeAt ?? lastDay;
    final from = '${_weekdayShort[a.weekday - 1]} ${a.day} ${months[a.month - 1]}';
    final to = '${_weekdayShort[b.weekday - 1]} ${b.day} ${months[b.month - 1]}';
    return '$from – $to · $hotelNights '
        '${hotelNights == 1 ? 'night' : 'nights'} at the place · '
        '$leaves ${leaves == 1 ? 'leave' : 'leaves'}';
  }

  LeaveScenario withScore(int score, List<String> why) => LeaveScenario(
    label: label,
    leaveDays: leaveDays,
    firstDay: firstDay,
    lastDay: lastDay,
    there: there,
    back: back,
    leaveHome: leaveHome,
    homeAt: homeAt,
    sightMinutes: sightMinutes,
    hotelNights: hotelNights,
    destinationDays: destinationDays,
    placesPossible: placesPossible,
    costPerPerson: costPerPerson,
    costComplete: costComplete,
    fatigue: fatigue,
    score: score,
    why: why,
    problem: problem,
    checkInNote: checkInNote,
    officeNote: officeNote,
    leavesBefore: leavesBefore,
    leavesAfter: leavesAfter,
  );
}

/// The days off around [around]: the first run of non-working days on or
/// after it (a Saturday–Sunday, or longer with a holiday).
({DateTime start, DateTime end}) offBlock(WorkWeek week, DateTime around) {
  var start = dateOnly(around);
  var guard = 0;
  while (week.isWorkday(start) && guard++ < 14) {
    start = start.add(const Duration(days: 1));
  }
  var end = start;
  while (!week.isWorkday(end.add(const Duration(days: 1))) && guard++ < 30) {
    end = end.add(const Duration(days: 1));
  }
  return (start: start, end: end);
}

/// The day to plan around when none is chosen: the next days off that are
/// still whole, with the evening before them (when the night buses go) ahead
/// of [now].
DateTime nextTimeOff(WorkWeek week, DateTime now) {
  final block = offBlock(week, now);
  final eve = block.start.subtract(const Duration(days: 1));
  return now.isBefore(atMinute(eve, week.officeEndOn(eve)))
      ? block.start
      : offBlock(week, block.end.add(const Duration(days: 1))).start;
}

/// [n] workdays next to [from], going [step] days at a time (-1 back).
List<DateTime> _workdays(WorkWeek week, DateTime from, int n, int step) {
  final out = <DateTime>[];
  var d = from;
  var guard = 0;
  while (out.length < n && guard++ < 30) {
    d = d.add(Duration(days: step));
    if (week.isWorkday(d)) out.add(d);
  }
  return out;
}

/// Daylight minutes (8 AM–7 PM) between [from] and [to].
int daylightMinutes(DateTime from, DateTime to) {
  if (!to.isAfter(from)) return 0;
  var total = 0;
  var day = dateOnly(from);
  while (!day.isAfter(to)) {
    final a = atMinute(day, 8 * 60);
    final b = atMinute(day, 19 * 60);
    final s = from.isAfter(a) ? from : a;
    final e = to.isBefore(b) ? to : b;
    if (e.isAfter(s)) total += e.difference(s).inMinutes;
    day = day.add(const Duration(days: 1));
  }
  return total;
}

/// Hotel nights between getting in and leaving: a night counts when you're
/// there by 10 PM and still there at 8 AM.
int hotelNightsBetween(DateTime arrive, DateTime leave) {
  var nights = 0;
  var day = dateOnly(arrive);
  while (day.isBefore(dateOnly(leave))) {
    final night = atMinute(day, 22 * 60);
    final morning = atMinute(day.add(const Duration(days: 1)), 8 * 60);
    if (!arrive.isAfter(night) && !leave.isBefore(morning)) nights++;
    day = day.add(const Duration(days: 1));
  }
  return nights;
}

/// Every timed ride over [days] (taxis get one run, at [flexibleAt] if
/// given).
List<TimedRide> _timed(
  List<TripRide> Function(DateTime day) ridesOn,
  Iterable<DateTime> days,
) => [
  for (final day in days)
    for (final r in ridesOn(day))
      if (r.departs case final m?) TimedRide(r, atMinute(day, m)),
];

/// The scenarios for the off days around [around], each with its rides,
/// times, nights, cost, tiredness and score. [ridesThere] and [ridesBack]
/// give the timetable rides on a day (from the bundled data).
///
/// With [reachBy], the ride there must get in by then (the latest such
/// ride is taken: less waiting). A trip that would spend more time on the
/// road than at the place scores under 50. Nothing leaves before [now].
List<LeaveScenario> leaveScenarios({
  required WorkWeek week,
  required DateTime around,
  required int maxLeaves,
  required List<TripRide> Function(DateTime day) ridesThere,
  required List<TripRide> Function(DateTime day) ridesBack,
  TripBudget budget = TripBudget.moderate,
  int travellers = 1,
  int? budgetPerPersonInr,
  DateTime? reachBy,
  DateTime? now,
  bool snowRisk = false,
}) {
  final block = offBlock(week, around);
  final limit = math.min(math.max(maxLeaves, 0), 6);
  final raw = <LeaveScenario>[];
  for (var before = 0; before <= limit; before++) {
    for (var after = 0; before + after <= limit; after++) {
      final pre = _workdays(week, block.start, before, -1);
      final post = _workdays(week, block.end, after, 1);
      final first = pre.isEmpty ? block.start : pre.last;
      final last = post.isEmpty ? block.end : post.last;
      raw.add(
        _scenario(
          week: week,
          block: block,
          first: first,
          last: last,
          label: _label(pre, post, week),
          ridesThere: ridesThere,
          ridesBack: ridesBack,
          budget: budget,
          travellers: travellers,
          reachBy: reachBy,
          now: now,
        ),
      );
    }
  }

  // The same rides with more days off: keep the one with fewer.
  final seen = <String, LeaveScenario>{};
  for (final s in raw) {
    final key = s.feasible
        ? '${s.there!.departs}|${s.there!.ride.title}|${s.back!.departs}|${s.back!.ride.title}'
        : 'x${s.label}';
    final had = seen[key];
    if (had == null || s.leaves < had.leaves) seen[key] = s;
  }
  final kept = seen.values.toList();
  final cheapest = kept
      .where((s) => s.feasible && s.costComplete)
      .map((s) => s.costPerPerson!.$1)
      .fold<int?>(null, (m, c) => m == null || c < m ? c : m);
  final scored = [
    for (final s in kept)
      _scored(
        s,
        maxLeaves: limit,
        budgetPerPersonInr: budgetPerPersonInr,
        cheapest: cheapest,
        snowRisk: snowRisk,
      ),
  ]..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.leaves.compareTo(b.leaves);
    });
  return scored;
}

String _label(List<DateTime> pre, List<DateTime> post, WorkWeek week) {
  if (pre.isEmpty && post.isEmpty) {
    return week.offDays.containsAll({DateTime.saturday, DateTime.sunday})
        ? 'Weekend only'
        : 'Days off only';
  }
  final all = [...pre, ...post]..sort();
  final days = [for (final d in all) _weekdayShort[d.weekday - 1]];
  if (days.length <= 2) return '+ ${days.join(' & ')} off';
  return '+ ${days.length} days off (${days.join(', ')})';
}

LeaveScenario _scenario({
  required WorkWeek week,
  required ({DateTime start, DateTime end}) block,
  required DateTime first,
  required DateTime last,
  required String label,
  required List<TripRide> Function(DateTime day) ridesThere,
  required List<TripRide> Function(DateTime day) ridesBack,
  required TripBudget budget,
  required int travellers,
  DateTime? reachBy,
  DateTime? now,
}) {
  final dayBefore = first.subtract(const Duration(days: 1));
  final dayAfter = last.add(const Duration(days: 1));
  // Free from office on the evening before, back before office after.
  final free = week.isWorkday(dayBefore)
      ? atMinute(dayBefore, week.officeEndOn(dayBefore))
      : atMinute(first, 5 * 60);
  // A bus that has gone can't be caught.
  final earliestLeave = now != null && now.isAfter(free) ? now : free;
  final latestHome = week.isWorkday(dayAfter)
      ? atMinute(dayAfter, week.officeStart - 60)
      : atMinute(dayAfter, 23 * 60);

  LeaveScenario none(String problem) => LeaveScenario(
    label: label,
    leaveDays: const [],
    firstDay: first,
    lastDay: last,
    problem: problem,
  );

  final days = <DateTime>[
    for (var d = dayBefore; !d.isAfter(dayAfter); d = d.add(const Duration(days: 1)))
      d,
  ];

  // There: the earliest in, among rides you can catch after office.
  var thereOptions = [
    for (final t in _timed(ridesThere, days))
      if (!t.leaveHome(week).isBefore(earliestLeave)) t,
    // A taxi or your own car leaves when you do (not at night).
    for (final r in ridesThere(first))
      if (r.flexible) TimedRide(r, _flexibleStart(earliestLeave)),
  ];
  if (reachBy != null) {
    thereOptions = [
      for (final t in thereOptions)
        if (!t.arrives.isAfter(reachBy)) t,
    ];
    if (thereOptions.isEmpty) {
      return none('Nothing gets there by ${dayTime(reachBy)} from these days.');
    }
  }
  if (thereOptions.isEmpty) return none('No ride there fits these days.');
  thereOptions.sort((a, b) {
    if (reachBy != null) {
      // Latest departure that still makes it: less waiting at the place.
      final byLeave = b.departs.compareTo(a.departs);
      if (byLeave != 0) return byLeave;
    }
    final byArrival = a.arrives.compareTo(b.arrives);
    if (byArrival != 0) return byArrival;
    return (a.ride.fareInr ?? 1 << 30).compareTo(b.ride.fareInr ?? 1 << 30);
  });
  final there = thereOptions.first;

  // Back: the latest out that still gets you home before office.
  final settle = there.overnight || there.arrives.hour < 7 ? 90 : 45;
  final readyFrom = there.arrives.add(Duration(minutes: settle + 120));
  final backOptions = [
    for (final t in _timed(ridesBack, days))
      if (!t.departs.isBefore(readyFrom) && !t.homeAt(week).isAfter(latestHome))
        t,
    for (final r in ridesBack(last))
      if (r.flexible)
        if (_flexibleBack(r, last, week, latestHome) case final t?)
          if (!t.departs.isBefore(readyFrom)) t,
  ];
  if (backOptions.isEmpty) {
    return none(
      week.isWorkday(dayAfter)
          ? 'No ride back gets you home before office on '
                '${dayTime(atMinute(dayAfter, week.officeStart))}.'
          : 'No ride back fits these days.',
    );
  }
  backOptions.sort((a, b) {
    final byLeave = b.departs.compareTo(a.departs);
    if (byLeave != 0) return byLeave;
    return a.arrives.compareTo(b.arrives);
  });
  final back = backOptions.first;

  final leaveHome = there.leaveHome(week);
  final homeAt = back.homeAt(week);
  // A workday counts as a leave when the trip runs into office hours.
  final leaveDays = <DateTime>[
    for (final d in days)
      if (week.isWorkday(d) &&
          leaveHome.isBefore(atMinute(d, week.officeEndOn(d))) &&
          homeAt.isAfter(atMinute(d, week.officeStart)))
        d,
  ];

  final before = leaveDays.where((d) => d.isBefore(block.start)).toList();
  final after = leaveDays.where((d) => d.isAfter(block.end)).toList();

  final from = there.arrives.add(Duration(minutes: settle));
  final until = back.departs.subtract(const Duration(minutes: 60));
  final sight = daylightMinutes(from, until);
  final nights = hotelNightsBetween(there.arrives, back.departs);
  final destDays =
      dateOnly(back.departs).difference(dateOnly(there.arrives)).inDays + 1;
  final places = (sight / 150).floor();

  // Cost for one person.
  final fareThere = there.ride.farePerPerson(travellers);
  final fareBack = back.ride.farePerPerson(travellers);
  final hotel = budget.hotelNightPerPersonInr;
  final daily = budget.dailySpendPerPersonInr;
  var low = nights * hotel.$1 + destDays * daily.$1;
  var high = nights * hotel.$2 + destDays * daily.$2;
  for (final f in [fareThere, fareBack]) {
    if (f != null) {
      low += f.$1;
      high += f.$2;
    }
  }

  // Tiredness.
  var fatigue = 0;
  for (final t in [there, back]) {
    if (t.overnight) fatigue += 20;
    if (t.ride.minutes > 8 * 60) fatigue += 10;
    fatigue += 5 * t.ride.changes;
  }
  if (there.arrives.hour < 6) fatigue += 10;
  final workAfter = week.isWorkday(dayAfter);
  final officeAt = atMinute(dayAfter, week.officeStart);
  final restBeforeOffice = officeAt.difference(homeAt).inMinutes;
  if (workAfter && back.overnight && restBeforeOffice < 4 * 60) fatigue += 25;
  fatigue = math.min(fatigue, 100);

  String? checkIn;
  if (there.arrives.hour < 11 && nights > 0) {
    checkIn =
        'You get in at ${dayTime(there.arrives)}; check-in is usually '
        '12 PM. Early check-in isn\'t guaranteed: ask the hotel, leave your '
        'bags there, or book the night before.';
  }
  String officeNote;
  if (!workAfter) {
    officeNote = 'Home ${dayTime(homeAt)}.';
  } else if (dateOnly(homeAt).isBefore(dateOnly(dayAfter))) {
    officeNote =
        'Home ${dayTime(homeAt)}: a night\'s sleep before office on '
        '${dayTime(officeAt)}.';
  } else {
    final h = restBeforeOffice ~/ 60;
    final m = restBeforeOffice % 60;
    officeNote =
        'Home ${dayTime(homeAt)}, office at ${dayTime(officeAt)}: '
        '${h > 0 ? '$h h ' : ''}${m > 0 ? '$m min ' : ''}to freshen up'
        '${back.overnight ? ', after a night on the road' : ''}.';
  }

  return LeaveScenario(
    // Named by the days actually taken off (a Friday leave that the
    // evening bus doesn't need is no leave).
    label: _label(before, after, week),
    leavesBefore: before.length,
    leavesAfter: after.length,
    leaveDays: leaveDays,
    firstDay: first,
    lastDay: last,
    there: there,
    back: back,
    leaveHome: leaveHome,
    homeAt: homeAt,
    sightMinutes: sight,
    hotelNights: nights,
    destinationDays: destDays,
    placesPossible: places,
    costPerPerson: (low, high),
    costComplete: fareThere != null && fareBack != null,
    fatigue: fatigue,
    checkInNote: checkIn,
    officeNote: officeNote,
  );
}

/// A drive starts when you're free, but not between 9 PM and 5 AM.
DateTime _flexibleStart(DateTime free) {
  if (free.hour >= 21) {
    return atMinute(free.add(const Duration(days: 1)), 6 * 60);
  }
  if (free.hour < 5) return atMinute(free, 6 * 60);
  return free;
}

/// A drive home that gets in by 9 PM on [last] (or before [latestHome]).
TimedRide? _flexibleBack(
  TripRide r,
  DateTime last,
  WorkWeek week,
  DateTime latestHome,
) {
  var home = atMinute(last, 21 * 60);
  if (home.isAfter(latestHome)) home = latestHome;
  final departs = home.subtract(Duration(minutes: r.minutes));
  return TimedRide(r, departs);
}

LeaveScenario _scored(
  LeaveScenario s, {
  required int maxLeaves,
  required int? budgetPerPersonInr,
  required int? cheapest,
  required bool snowRisk,
}) {
  if (!s.feasible) return s.withScore(0, [s.problem!]);
  final why = <String>[];
  final sightH = s.sightMinutes / 60;
  final roadH = s.roadMinutes / 60;

  // Time at the place (30).
  final ratio = sightH + roadH == 0 ? 0.0 : sightH / (sightH + roadH);
  final dest = 30 * (0.6 * math.min(sightH / 16, 1) + 0.4 * ratio);
  why.add(
    'About ${sightH.round()} h of daylight there'
    '${s.placesPossible > 0 ? ' (about ${s.placesPossible} places)' : ''}',
  );

  // Time on the road (15).
  final travel = 15 * (1 - math.min(roadH / 36, 1));
  why.add('${roadH.round()} h on the road, there and back');

  // Convenience (10).
  final changes = (s.there?.ride.changes ?? 0) + (s.back?.ride.changes ?? 0);
  final approximate =
      (s.there?.ride.approximate ?? false) || (s.back?.ride.approximate ?? false);
  final convenience = math.max(0, 10 - 3 * changes - (approximate ? 1 : 0));
  if (changes > 0) why.add('$changes ${changes == 1 ? 'change' : 'changes'}');

  // Budget (15).
  double money;
  final cost = s.costPerPerson;
  if (!s.costComplete || cost == null) {
    money = 8;
    why.add('A fare isn\'t listed, so the cost is incomplete');
  } else if (budgetPerPersonInr != null) {
    money = cost.$1 <= budgetPerPersonInr
        ? 15
        : cost.$1 <= budgetPerPersonInr * 1.2
        ? 10
        : 4;
    why.add(
      cost.$1 <= budgetPerPersonInr
          ? 'Fits your budget'
          : 'Over your budget',
    );
  } else {
    money = cheapest == null ? 10 : 15 * (cheapest / math.max(cost.$1, 1));
  }

  // Leaves (10).
  final leavesPts = 10 * (1 - s.leaves / (maxLeaves + 1));
  why.add(
    s.leaves == 0
        ? 'No office leaves'
        : '${s.leaves} ${s.leaves == 1 ? 'leave' : 'leaves'}',
  );

  // Weather (5).
  final weather = snowRisk ? 2.0 : 5.0;
  if (snowRisk) why.add('Snow can close roads and cancel buses then');

  // Tiredness (10).
  final rest = 10 * (1 - s.fatigue / 100);
  if (s.fatigue >= 40) why.add('Tiring: night journeys and an early office');

  // Things to do (5).
  final activities = 5 * math.min(s.placesPossible / 6, 1);

  var score = math.max(
    0,
    math.min(
      100,
      (dest + travel + convenience + money + leavesPts + weather + rest +
              activities)
          .round(),
    ),
  );
  if (sightH < roadH / 2) {
    score = math.min(score, 49);
    why.insert(0, 'More time on the road than at the place');
  }
  return s.withScore(score, why);
}

/// The three to show: best overall, lowest cost (fares all listed), and
/// the fewest leaves that still works well (score 50+).
({LeaveScenario? best, LeaveScenario? cheapest, LeaveScenario? fewestLeaves})
pickThree(List<LeaveScenario> scenarios) {
  final ok = scenarios.where((s) => s.feasible).toList();
  if (ok.isEmpty) return (best: null, cheapest: null, fewestLeaves: null);
  final best = ok.reduce((a, b) => b.score > a.score ? b : a);
  final priced = ok.where((s) => s.costComplete).toList();
  final cheapest = priced.isEmpty
      ? null
      : priced.reduce(
          (a, b) => b.costPerPerson!.$1 < a.costPerPerson!.$1 ||
                  (b.costPerPerson!.$1 == a.costPerPerson!.$1 &&
                      b.score > a.score)
              ? b
              : a,
        );
  final workable = ok.where((s) => s.score >= 50).toList();
  final fewest = (workable.isEmpty ? ok : workable).reduce(
    (a, b) => b.leaves < a.leaves || (b.leaves == a.leaves && b.score > a.score)
        ? b
        : a,
  );
  return (best: best, cheapest: cheapest, fewestLeaves: fewest);
}

/// Only the scenarios that match the user's [choice] (Recommend: all).
List<LeaveScenario> forChoice(
  List<LeaveScenario> scenarios,
  LeaveChoice choice,
) => [
  for (final s in scenarios)
    if (switch (choice) {
      LeaveChoice.weekendOnly => s.leaves == 0,
      LeaveChoice.dayAfter => s.leavesBefore == 0 && s.leavesAfter == 1,
      LeaveChoice.dayBefore => s.leavesBefore == 1 && s.leavesAfter == 0,
      LeaveChoice.both => s.leavesBefore == 1 && s.leavesAfter == 1,
      LeaveChoice.more => s.leaves >= 1,
      LeaveChoice.recommend => true,
    })
      s,
];

/// Ways to get there by [reachBy]: the latest departures that make it
/// (least waiting), with when to leave home and whether it eats into
/// office hours. Looks at the two days before.
List<({TimedRide ride, DateTime leaveHome, bool duringOffice})> waysToArriveBy({
  required DateTime reachBy,
  required WorkWeek week,
  required List<TripRide> Function(DateTime day) ridesThere,
  int limit = 3,
}) {
  final day = dateOnly(reachBy);
  final options = [
    for (final t in _timed(ridesThere, [
      day.subtract(const Duration(days: 2)),
      day.subtract(const Duration(days: 1)),
      day,
    ]))
      if (!t.arrives.isAfter(reachBy)) t,
  ]..sort((a, b) => b.departs.compareTo(a.departs));
  return [
    for (final t in options.take(limit))
      (
        ride: t,
        leaveHome: t.leaveHome(week),
        // Leaving home before office ends on a workday takes a leave.
        duringOffice:
            week.isWorkday(t.leaveHome(week)) &&
            t.leaveHome(week).isBefore(
              atMinute(t.leaveHome(week), week.officeEndOn(t.leaveHome(week))),
            ),
      ),
  ];
}
