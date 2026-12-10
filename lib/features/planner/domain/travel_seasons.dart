import 'dart:convert';

import 'package:latlong2/latlong.dart';

import 'trip_plan.dart';

/// Bundled seasonal hazards and busy dates (fog, monsoon roads, heat,
/// holiday rushes), from `assets/data/travel_seasons.json`.
const travelSeasonsAsset = 'assets/data/travel_seasons.json';

/// One heads-up: where and when it applies, and what to do.
class SeasonAlert {
  const SeasonAlert({
    required this.id,
    required this.title,
    required this.text,
    this.months = const {},
    this.from,
    this.to,
    this.areas = const [],
    this.source,
  });

  final String id;
  final String title;
  final String text;

  /// Months it applies in (1-12); empty when it goes by [from] and [to].
  final Set<int> months;

  /// "MM-DD": a span of dates, which may wrap past the new year.
  final String? from;
  final String? to;

  /// Boxes as [south, west, north, east].
  final List<List<double>> areas;
  final String? source;

  factory SeasonAlert.fromJson(Map<String, dynamic> json) {
    final dates = json['dates'] as List<dynamic>?;
    return SeasonAlert(
      id: json['id'] as String,
      title: json['title'] as String? ?? '',
      text: json['text'] as String? ?? '',
      months: {
        for (final m in json['months'] as List<dynamic>? ?? const [])
          (m as num).toInt(),
      },
      from: dates != null && dates.length == 2 ? '${dates[0]}' : null,
      to: dates != null && dates.length == 2 ? '${dates[1]}' : null,
      areas: [
        for (final box in json['areas'] as List<dynamic>? ?? const [])
          [for (final v in box as List<dynamic>) (v as num).toDouble()],
      ],
      source: json['source'] as String?,
    );
  }

  bool covers(LatLng point) => areas.any(
    (b) =>
        b.length == 4 &&
        point.latitude >= b[0] &&
        point.latitude <= b[2] &&
        point.longitude >= b[1] &&
        point.longitude <= b[3],
  );

  /// Whether it applies on [day].
  bool on(DateTime day) {
    if (months.isNotEmpty) return months.contains(day.month);
    final start = from;
    final end = to;
    if (start == null || end == null) return false;
    final key =
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    return start.compareTo(end) <= 0
        ? key.compareTo(start) >= 0 && key.compareTo(end) <= 0
        : key.compareTo(start) >= 0 || key.compareTo(end) <= 0;
  }
}

List<SeasonAlert> parseTravelSeasons(String raw) {
  try {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return [
      for (final a in json['alerts'] as List<dynamic>? ?? const [])
        SeasonAlert.fromJson(a as Map<String, dynamic>),
    ];
  } catch (_) {
    return const [];
  }
}

/// The alerts for a trip at [point] from [start] for [days] days, each
/// once.
List<SeasonAlert> seasonAlertsFor(
  List<SeasonAlert> alerts,
  LatLng point,
  DateTime start,
  int days,
) {
  final dates = [
    for (var i = 0; i < (days < 1 ? 1 : days); i++)
      DateTime(start.year, start.month, start.day + i),
  ];
  return [
    for (final a in alerts)
      if (a.covers(point) && dates.any(a.on)) a,
  ];
}

/// The alerts for [plan]: where its first placed stop is, over its dates.
/// Empty without a start date or a placed stop.
List<SeasonAlert> seasonAlertsForPlan(
  List<SeasonAlert> alerts,
  TripPlan plan,
) {
  final start = plan.startDate;
  final point = plan.days
      .expand((d) => d.stops)
      .where((s) => s.hasValidCoordinates)
      .map((s) => s.coordinates)
      .firstOrNull;
  if (start == null || point == null) return const [];
  return seasonAlertsFor(alerts, point, start, plan.daysCount);
}
