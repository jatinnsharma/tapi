/// How a leg of the trip is travelled.
enum TripLegMode {
  walk('Walk'),
  cab('Cab'),
  bus('Bus'),
  sharedJeep('Shared jeep'),
  train('Train'),
  flight('Flight'),
  other('Travel');

  const TripLegMode(this.label);
  final String label;

  /// Public transport that runs to a timetable: missing it changes the plan.
  bool get isScheduled =>
      this == TripLegMode.bus ||
      this == TripLegMode.sharedJeep ||
      this == TripLegMode.train ||
      this == TripLegMode.flight;

  static TripLegMode parse(String? raw) {
    final text = (raw ?? '').trim().toLowerCase().replaceAll(' ', '');
    for (final mode in TripLegMode.values) {
      if (mode.name.toLowerCase() == text) return mode;
    }
    if (text.contains('jeep') || text.contains('maxi') || text.contains('shared')) {
      return TripLegMode.sharedJeep;
    }
    if (text.contains('bus') || text.contains('hrtc') || text.contains('volvo')) {
      return TripLegMode.bus;
    }
    if (text.contains('walk') || text.contains('foot') || text.contains('trek')) {
      return TripLegMode.walk;
    }
    if (text.contains('cab') || text.contains('taxi') || text.contains('car') ||
        text.contains('auto')) {
      return TripLegMode.cab;
    }
    if (text.contains('train') || text.contains('rail')) return TripLegMode.train;
    if (text.contains('flight') || text.contains('air')) return TripLegMode.flight;
    return TripLegMode.other;
  }
}

/// One way of getting from A to B: a bus with its departure, a cab, a walk.
///
/// Replaces the free-text "15 min cab / walk" wherever real data is known,
/// so the app can tell what time to be at the bus stand and when the last
/// bus back leaves.
class TripLeg {
  const TripLeg({
    required this.mode,
    this.from,
    this.to,
    this.departs,
    this.durationMinutes,
    this.operator,
    this.serviceName,
    this.boardingPoint,
    this.fareInr,
    this.note,
    this.approximate = false,
    this.afterStopId,
  });

  /// [TripDayPlan.legInto] uses this for the start of the day.
  static const dayStart = '_start';

  final TripLegMode mode;
  final String? from;
  final String? to;

  /// Local departure time as "HH:mm" (24 hour), when the leg has one.
  final String? departs;
  final int? durationMinutes;

  /// Who runs it, e.g. "HRTC", and which service, e.g. "Himmani Deluxe".
  final String? operator;
  final String? serviceName;

  /// Where exactly to board, e.g. "ISBT Sector 43 (HRTC counters)".
  final String? boardingPoint;
  final int? fareInr;
  final String? note;

  /// Timings taken from listings that may be out of date.
  final bool approximate;

  /// The stop this leg leaves from (or [dayStart]), so a leg that no longer
  /// follows that stop after a reorder isn't shown. Null on legs saved
  /// before anchoring existed.
  final String? afterStopId;

  /// Minutes after midnight of [departs], or null when it has none or can't
  /// be read.
  int? get departsMinutes => parseClock(departs);

  /// Minutes after midnight of the departure day; more than 1440 means it
  /// arrives on a later day.
  int? get arrivesMinutes {
    final start = departsMinutes;
    final length = durationMinutes;
    if (start == null || length == null) return null;
    return start + length;
  }

  /// "Bus 5:50 PM → 6:35 AM (+1) · HRTC Himmani Deluxe · ₹953".
  String get summary {
    final parts = <String>[];
    final start = departsMinutes;
    final end = arrivesMinutes;
    if (start != null) {
      parts.add(
        end != null
            ? '${mode.label} ${formatClock(start)} → ${formatClock(end)}'
            : '${mode.label} ${formatClock(start)}',
      );
    } else if (durationMinutes != null) {
      parts.add('${formatDuration(durationMinutes!)} ${mode.label.toLowerCase()}');
    } else {
      parts.add(mode.label);
    }
    final who = [?operator, ?serviceName].join(' ');
    if (who.isNotEmpty) parts.add(who);
    if (start != null && durationMinutes != null) {
      parts.add(formatDuration(durationMinutes!));
    }
    if (fareInr != null) parts.add('₹$fareInr');
    if (approximate && start != null) parts.add('check time locally');
    return parts.join(' · ');
  }

  TripLeg copyWith({
    TripLegMode? mode,
    String? from,
    String? to,
    String? departs,
    int? durationMinutes,
    String? operator,
    String? serviceName,
    String? boardingPoint,
    int? fareInr,
    String? note,
    bool? approximate,
    String? afterStopId,
  }) {
    return TripLeg(
      mode: mode ?? this.mode,
      from: from ?? this.from,
      to: to ?? this.to,
      departs: departs ?? this.departs,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      operator: operator ?? this.operator,
      serviceName: serviceName ?? this.serviceName,
      boardingPoint: boardingPoint ?? this.boardingPoint,
      fareInr: fareInr ?? this.fareInr,
      note: note ?? this.note,
      approximate: approximate ?? this.approximate,
      afterStopId: afterStopId ?? this.afterStopId,
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'from': from,
    'to': to,
    'departs': departs,
    'durationMinutes': durationMinutes,
    'operator': operator,
    'serviceName': serviceName,
    'boardingPoint': boardingPoint,
    'fareInr': fareInr,
    'note': note,
    'approximate': approximate,
    'afterStopId': afterStopId,
  };

  /// Reads a saved leg, or the AI's, which may use loose values ("17:50",
  /// "5:50 PM", "taxi"). Returns null for anything that isn't an object.
  static TripLeg? tryParse(Object? json) {
    if (json is! Map) return null;
    String? text(String key) {
      final value = json[key];
      if (value == null) return null;
      final s = value.toString().trim();
      return s.isEmpty ? null : s;
    }

    int? whole(String key) {
      final value = json[key];
      if (value is num) return value.round();
      if (value is String) return int.tryParse(value.replaceAll(RegExp(r'[^0-9]'), ''));
      return null;
    }

    final rawDeparts = text('departs');
    final departsAt = parseClock(rawDeparts);
    return TripLeg(
      mode: TripLegMode.parse(text('mode')),
      from: text('from'),
      to: text('to'),
      departs: departsAt == null ? null : toClockString(departsAt),
      durationMinutes: whole('durationMinutes'),
      operator: text('operator'),
      serviceName: text('serviceName'),
      boardingPoint: text('boardingPoint'),
      fareInr: whole('fareInr'),
      note: text('note'),
      approximate: json['approximate'] == true,
      afterStopId: text('afterStopId'),
    );
  }

  static List<TripLeg> listFromJson(Object? json) {
    if (json is! List) return const [];
    return [for (final item in json) ?TripLeg.tryParse(item)];
  }
}

/// Minutes after midnight for "17:50", "5:50 PM", "5:50pm" or "05:50 am".
/// Null if it can't be read.
int? parseClock(String? raw) {
  if (raw == null) return null;
  final match = RegExp(
    r'^\s*(\d{1,2})(?::|\.)(\d{2})\s*([ap]\.?m\.?)?\s*$',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  final meridiem = match.group(3)?.toLowerCase().replaceAll('.', '');
  if (minute > 59) return null;
  if (meridiem != null) {
    if (hour < 1 || hour > 12) return null;
    if (meridiem == 'pm' && hour != 12) hour += 12;
    if (meridiem == 'am' && hour == 12) hour = 0;
  } else if (hour > 23) {
    return null;
  }
  return hour * 60 + minute;
}

/// "17:50" for 1070.
String toClockString(int minutes) {
  final m = minutes % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// "5:50 PM" for 1070; "6:35 AM (+1)" for a time on the next day.
String formatClock(int minutes) {
  final dayOffset = minutes ~/ 1440;
  final m = minutes % 1440;
  final hour24 = m ~/ 60;
  final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final suffix = hour24 < 12 ? 'AM' : 'PM';
  final time = '$hour12:${(m % 60).toString().padLeft(2, '0')} $suffix';
  return dayOffset > 0 ? '$time (+$dayOffset)' : time;
}

/// "12h 45m", "4h", "30 min".
String formatDuration(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}
