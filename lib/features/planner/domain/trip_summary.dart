import 'trip_leg.dart';
import 'trip_plan.dart';

/// When a journey leaves and gets in: [departs] is minutes after midnight
/// on the day it leaves, [arrives] minutes after that same midnight (past
/// 1440 when it gets in the next day). Null without a timed leg.
({int departs, int arrives})? journeySpan(List<TripLeg> legs) {
  int? start;
  int? at;
  for (final leg in legs) {
    final length = leg.durationMinutes;
    if (length == null) return null;
    final departs = leg.departsMinutes;
    if (departs == null) {
      // An untimed leg (a cab, a walk) follows straight on.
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
    start ??= d;
    at = d + length;
  }
  if (start == null || at == null) return null;
  return (departs: start, arrives: at);
}

/// The trip at a glance: days, hotel nights, and when the journeys there
/// and home leave and get in.
class TripSummary {
  const TripSummary({
    required this.days,
    required this.nights,
    this.travelNights = 0,
    this.overnightMode,
    this.leaveDay,
    this.leaveMinute,
    this.leaveVia,
    this.backDay,
    this.backMinute,
  });

  final int days;

  /// Hotel nights: one fewer than the days, as in the budget.
  final int nights;

  /// Nights spent on a bus or train (there and back).
  final int travelNights;
  final TripLegMode? overnightMode;

  /// The date the journey there leaves (null without trip dates) and the
  /// time.
  final DateTime? leaveDay;
  final int? leaveMinute;

  /// "HRTC Himmani from ISBT Sector 43".
  final String? leaveVia;

  final DateTime? backDay;
  final int? backMinute;

  bool get hasJourney => leaveMinute != null;

  /// One line in the trip's language ('en', 'hinglish' or 'hi'), e.g.
  /// "3 days · 2 nights (+1 on the bus) · Leave Thu 5:50 PM (HRTC from
  /// ISBT 43) · Back Mon 6:30 AM". Without a journey it ends with "Choose
  /// how you'll travel". [short] leaves out the bus and where to board it
  /// (for the trip screen, where Getting there has them).
  String line([String language = 'en', bool short = false]) => [
    basics(language),
    if (!hasJourney) chooseLabel(language),
    ?times(language, short),
  ].join(' · ');

  /// "Leave Thu 5:50 PM · Back Mon 6:30 AM"; null without a journey.
  String? times([String language = 'en', bool short = true]) {
    final w = _words[language] ?? _words['en']!;
    final parts = [
      if (leaveMinute case final leave?)
        [
          w.leave,
          if (leaveDay != null) w.weekday(leaveDay!),
          _clock(leave),
          if (leaveVia != null && !short) '($leaveVia)',
        ].join(' '),
      if (backMinute case final back?)
        [
          w.back,
          if (backDay != null) w.weekday(backDay!),
          _clock(back),
        ].join(' '),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// "3 days · 2 nights (+1 on the bus)".
  String basics([String language = 'en']) {
    final w = _words[language] ?? _words['en']!;
    return [
      '$days ${days == 1 ? w.day : w.days}',
      [
        '$nights ${nights == 1 ? w.night : w.nights}',
        if (travelNights > 0)
          '(+$travelNights ${overnightMode == TripLegMode.train ? w.onTrain : w.onBus})',
      ].join(' '),
    ].join(' · ');
  }

  /// "Choose how you'll travel" in [language].
  static String chooseLabel([String language = 'en']) =>
      (_words[language] ?? _words['en']!).choose;
}

/// The summary for [plan], from its saved journeys there and home.
TripSummary tripSummaryFor(TripPlan plan) {
  final days = plan.daysCount < 1 ? 1 : plan.daysCount;
  final nights = days - 1;
  final start = plan.startDate;
  final there = journeySpan(plan.gettingThere);
  final home = journeySpan(plan.returnJourney);

  var travelNights = 0;
  TripLegMode? overnight;
  DateTime? leaveDay;
  if (there != null) {
    // Day 1 is the day the journey gets in.
    final daysOnTheWay = there.arrives ~/ 1440;
    travelNights += daysOnTheWay;
    if (daysOnTheWay > 0) overnight = _mainMode(plan.gettingThere);
    if (start != null) {
      leaveDay = DateTime(start.year, start.month, start.day - daysOnTheWay);
    }
  }
  DateTime? backDay;
  if (home != null) {
    final daysOnTheWay = home.arrives ~/ 1440;
    travelNights += daysOnTheWay;
    if (daysOnTheWay > 0) overnight ??= _mainMode(plan.returnJourney);
    if (start != null) {
      backDay = DateTime(
        start.year,
        start.month,
        start.day + days - 1 + daysOnTheWay,
      );
    }
  }
  return TripSummary(
    days: days,
    nights: nights,
    travelNights: travelNights,
    overnightMode: overnight,
    leaveDay: leaveDay,
    leaveMinute: there?.departs,
    leaveVia: there == null ? null : _via(plan.gettingThere),
    backDay: backDay,
    backMinute: home == null ? null : home.arrives % 1440,
  );
}

/// The longest leg's mode: what the night is spent on.
TripLegMode? _mainMode(List<TripLeg> legs) {
  TripLeg? longest;
  for (final l in legs) {
    if ((l.durationMinutes ?? 0) > (longest?.durationMinutes ?? -1)) {
      longest = l;
    }
  }
  return longest?.mode;
}

/// "HRTC Himmani from ISBT Sector 43": the first timed leg's service and
/// where to board it.
String? _via(List<TripLeg> legs) {
  final first = legs.where((l) => l.departs != null).firstOrNull;
  if (first == null) return null;
  final who = [?first.operator, ?first.serviceName]
      .where((s) => s.trim().isNotEmpty)
      .toSet()
      .join(' ');
  final what = who.isEmpty ? first.mode.label : who;
  final where = first.boardingPoint ?? first.from;
  return where == null || where.isEmpty ? what : '$what from $where';
}

String _clock(int minutes) => formatClock(minutes % 1440);

class _Words {
  const _Words({
    required this.day,
    required this.days,
    required this.night,
    required this.nights,
    required this.onBus,
    required this.onTrain,
    required this.leave,
    required this.back,
    required this.choose,
    required this.weekdays,
  });

  final String day, days, night, nights, onBus, onTrain, leave, back, choose;
  final List<String> weekdays;

  String weekday(DateTime d) => weekdays[d.weekday - 1];
}

const _words = {
  'en': _Words(
    day: 'day',
    days: 'days',
    night: 'night',
    nights: 'nights',
    onBus: 'on the bus',
    onTrain: 'on the train',
    leave: 'Leave',
    back: 'Back',
    choose: "Choose how you'll travel",
    weekdays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  ),
  'hinglish': _Words(
    day: 'din',
    days: 'din',
    night: 'raat',
    nights: 'raat',
    onBus: 'bus mein',
    onTrain: 'train mein',
    leave: 'Niklo',
    back: 'Wapsi',
    choose: 'Kaise jaoge, chuno',
    weekdays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  ),
  'hi': _Words(
    day: 'दिन',
    days: 'दिन',
    night: 'रात',
    nights: 'रात',
    onBus: 'बस में',
    onTrain: 'ट्रेन में',
    leave: 'रवाना',
    back: 'वापसी',
    choose: 'कैसे जाएँगे, चुनें',
    weekdays: ['सोम', 'मंगल', 'बुध', 'गुरु', 'शुक्र', 'शनि', 'रवि'],
  ),
};
