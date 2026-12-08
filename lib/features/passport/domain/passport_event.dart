import 'package:intl/intl.dart';

import 'passport_spot.dart';

/// When an event stamp can be earned. Either fixed dates ("2026-11-24") or
/// the same days every year ("02-18" to "02-27"); a yearly window may run
/// over New Year ("12-15" to "02-28").
class EventWindow {
  const EventWindow._({
    required this.fromMonth,
    required this.fromDay,
    required this.toMonth,
    required this.toDay,
    this.fromYear,
    this.toYear,
  });

  /// Parses "YYYY-MM-DD" (fixed) or "MM-DD" (every year) bounds, or null.
  static EventWindow? parse(String from, String to) {
    final a = _parseDay(from);
    final b = _parseDay(to);
    if (a == null || b == null || (a.year == null) != (b.year == null)) {
      return null;
    }
    return EventWindow._(
      fromYear: a.year,
      fromMonth: a.month,
      fromDay: a.day,
      toYear: b.year,
      toMonth: b.month,
      toDay: b.day,
    );
  }

  final int? fromYear;
  final int fromMonth;
  final int fromDay;
  final int? toYear;
  final int toMonth;
  final int toDay;

  bool get recurring => fromYear == null;

  /// Whether the local calendar day of [when] is in the window.
  bool contains(DateTime when) {
    if (!recurring) {
      final day = DateTime(when.year, when.month, when.day);
      return !day.isBefore(DateTime(fromYear!, fromMonth, fromDay)) &&
          !day.isAfter(DateTime(toYear!, toMonth, toDay));
    }
    final at = when.month * 100 + when.day;
    final from = fromMonth * 100 + fromDay;
    final to = toMonth * 100 + toDay;
    return from <= to ? at >= from && at <= to : at >= from || at <= to;
  }

  /// The next start of this window on or after [now] (today counts while the
  /// window is open), or null when a fixed window is over.
  DateTime? nextStart(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    if (!recurring) {
      final end = DateTime(toYear!, toMonth, toDay);
      if (today.isAfter(end)) return null;
      final start = DateTime(fromYear!, fromMonth, fromDay);
      return start.isBefore(today) ? today : start;
    }
    if (contains(today)) return today;
    final thisYear = DateTime(today.year, fromMonth, fromDay);
    return thisYear.isBefore(today)
        ? DateTime(today.year + 1, fromMonth, fromDay)
        : thisYear;
  }

  /// "24 Nov 2026", "6–10 Nov 2026" or "18–27 Feb every year".
  String get label {
    final from = DateFormat('d MMM').format(DateTime(2000, fromMonth, fromDay));
    final to = DateFormat('d MMM').format(DateTime(2000, toMonth, toDay));
    if (recurring) {
      return fromMonth == toMonth
          ? '$fromDay–$toDay ${to.split(' ').last} every year'
          : '$from – $to every year';
    }
    if (fromYear == toYear && fromMonth == toMonth && fromDay == toDay) {
      return '$from $fromYear';
    }
    if (fromYear == toYear && fromMonth == toMonth) {
      return '$fromDay–$toDay ${to.split(' ').last} $toYear';
    }
    return '$from $fromYear – $to $toYear';
  }
}

({int? year, int month, int day})? _parseDay(String value) {
  final parts = value.split('-').map(int.tryParse).toList();
  if (parts.any((p) => p == null)) return null;
  final (year, month, day) = switch (parts.length) {
    3 => (parts[0], parts[1]!, parts[2]!),
    2 => (null, parts[0]!, parts[1]!),
    _ => (null, 0, 0),
  };
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return (year: year, month: month, day: day);
}

/// A seasonal or festival stamp: earned by a counted visit to its city
/// while one of its windows is open (Varanasi at Dev Deepawali).
class PassportEvent {
  const PassportEvent({
    required this.id,
    required this.cityId,
    required this.name,
    required this.kind,
    required this.windows,
    this.rarity = StampRarity.rare,
  });

  final String id;
  final String cityId;
  final String name;

  /// festival, season, kite… picks the seal's symbol.
  final String kind;
  final List<EventWindow> windows;
  final StampRarity rarity;

  bool isOn(DateTime when) => windows.any((w) => w.contains(when));

  /// The soonest window still to come (or open now), or null.
  EventWindow? nextWindow(DateTime now) {
    EventWindow? best;
    DateTime? bestStart;
    for (final window in windows) {
      final start = window.nextStart(now);
      if (start != null && (bestStart == null || start.isBefore(bestStart))) {
        best = window;
        bestStart = start;
      }
    }
    return best;
  }

  factory PassportEvent.fromJson(Map<String, dynamic> json) {
    final windows = <EventWindow>[];
    for (final raw in json['windows'] as List<dynamic>? ?? const []) {
      final map = raw as Map<String, dynamic>;
      final window = EventWindow.parse(
        map['from'] as String,
        map['to'] as String,
      );
      if (window != null) windows.add(window);
    }
    return PassportEvent(
      id: json['id'] as String,
      cityId: json['cityId'] as String,
      name: json['name'] as String,
      kind: json['kind'] as String? ?? 'festival',
      rarity: StampRarity.parse(json['rarity'] as String? ?? 'rare'),
      windows: windows,
    );
  }
}

/// An event stamp, earned on the first counted visit during the event.
class EventStamp {
  const EventStamp({required this.event, required this.earnedAt});

  final PassportEvent event;
  final DateTime earnedAt;
}
