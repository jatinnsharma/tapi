import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../locations/domain/location.dart';
import '../../places/domain/verified_place.dart';
import 'day_feasibility.dart' show travelMinutes;
import 'opening_hours.dart';
import 'travel_seasons.dart';
import 'trip_leg.dart' show formatDuration;
import 'trip_plan.dart';

/// Why a place near the destination isn't in the plan.
enum LeftOutReason {
  closed('Closed on your dates'),
  season('Off season or road closed'),
  permit('Needs a permit or a full day'),
  far('Too far from your route'),
  time('Not enough time');

  const LeftOutReason(this.label);
  final String label;

  static LeftOutReason parse(String? raw) => LeftOutReason.values.firstWhere(
    (r) => r.name == raw,
    orElse: () => LeftOutReason.time,
  );
}

/// A place the planner had but didn't use, with the reason from its data.
class LeftOutPlace {
  const LeftOutPlace({
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.reason,
    required this.detail,
    this.placeId,
    this.category,
    this.visitMinutes,
  });

  final String name;
  final String? placeId;
  final double latitude;
  final double longitude;
  final String? category;
  final LeftOutReason reason;

  /// "Closed on Fridays", "28 km from your route, about 1 h 10 min by
  /// road"…
  final String detail;
  final int? visitMinutes;

  LatLng get point => LatLng(latitude, longitude);

  Map<String, dynamic> toJson() => {
    'name': name,
    'placeId': placeId,
    'latitude': latitude,
    'longitude': longitude,
    'category': category,
    'reason': reason.name,
    'detail': detail,
    'visitMinutes': visitMinutes,
  };

  factory LeftOutPlace.fromJson(Map<String, dynamic> json) => LeftOutPlace(
    name: json['name'] as String? ?? '',
    placeId: json['placeId'] as String?,
    latitude: (json['latitude'] as num?)?.toDouble() ?? 0,
    longitude: (json['longitude'] as num?)?.toDouble() ?? 0,
    category: json['category'] as String?,
    reason: LeftOutReason.parse(json['reason'] as String?),
    detail: json['detail'] as String? ?? '',
    visitMinutes: (json['visitMinutes'] as num?)?.toInt(),
  );
}

/// One stop's road time from the route above which it's "too far".
const farFromRouteMinutes = 60;

/// A visit this long takes a day of its own.
const fullDayMinutes = 300;

/// Usual visit when the data has none (the planner's own default).
const defaultVisitMinutes = 75;

/// The places in [candidates] that [plan] doesn't visit, each with the
/// first reason that applies, from real data only: closed on every trip
/// date (opening hours), off season (best months, winter risk, the
/// season's alerts), a permit or a full day, far from the planned stops
/// (road time), else not enough time.
List<LeftOutPlace> leftOutPlaces({
  required List<ExploreLocation> candidates,
  required TripPlan plan,
  PlaceCatalog? catalog,
  List<SeasonAlert> alerts = const [],
}) {
  final stops = [for (final d in plan.days) ...d.stops];
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final inPlanNames = {for (final s in stops) norm(s.placeName)};
  final inPlanIds = {
    for (final s in stops) ...[?s.placeId, ?s.verifiedPlaceId],
  };
  final route = [
    for (final s in stops)
      if (s.hasValidCoordinates) s.coordinates,
  ];
  final start = plan.startDate;
  final dates = start == null
      ? const <DateTime>[]
      : [
          for (var i = 0; i < plan.daysCount; i++)
            DateTime(start.year, start.month, start.day + i),
        ];
  final months = {for (final d in dates) d.month};
  final notes = [
    for (final d in plan.days) ?d.dayTip,
  ].join(' ');

  final out = <LeftOutPlace>[];
  final seen = <String>{};
  for (final c in candidates) {
    final key = norm(c.name);
    if (key.isEmpty || !seen.add(key)) continue;
    final verified = catalog?.match(c.name, near: LatLng(c.latitude, c.longitude));
    if (inPlanIds.contains(c.id) ||
        inPlanNames.contains(key) ||
        (verified != null && inPlanIds.contains(verified.id)) ||
        (verified != null && inPlanNames.contains(norm(verified.name)))) {
      continue;
    }
    final visit = verified?.visitMinutes;
    final (reason, detail) = _why(
      c,
      verified,
      route: route,
      dates: dates,
      months: months,
      alerts: alerts,
      notes: notes,
      daysCount: plan.daysCount,
    );
    out.add(
      LeftOutPlace(
        name: verified?.name ?? c.name,
        placeId: c.id,
        latitude: c.latitude,
        longitude: c.longitude,
        category: c.category.name,
        reason: reason,
        detail: detail,
        visitMinutes: visit,
      ),
    );
  }
  out.sort((a, b) => a.reason.index.compareTo(b.reason.index));
  return out;
}

(LeftOutReason, String) _why(
  ExploreLocation c,
  VerifiedPlace? v, {
  required List<LatLng> route,
  required List<DateTime> dates,
  required Set<int> months,
  required List<SeasonAlert> alerts,
  required String notes,
  required int daysCount,
}) {
  // Closed on every day of the trip.
  final hours = OpeningHours.parse(v?.openingHours);
  if (hours != null && dates.isNotEmpty) {
    final shut = <int>{};
    var allShut = true;
    for (final d in dates) {
      final ranges = hours.on(d.weekday);
      if (ranges != null && ranges.isEmpty) {
        shut.add(d.weekday);
      } else {
        allShut = false;
      }
    }
    if (allShut && shut.isNotEmpty) {
      return (
        LeftOutReason.closed,
        'Closed on ${[for (final w in shut) _weekdayPlurals[w - 1]].join(' and ')}',
      );
    }
  }

  // Off season, a closed road, or a season alert on the way.
  if (v != null && months.isNotEmpty) {
    const winter = {12, 1, 2, 3};
    if (v.winterRisk != null && months.any(winter.contains)) {
      return (LeftOutReason.season, v.winterRisk!);
    }
    if (v.bestMonths.isNotEmpty && !months.any(v.bestMonths.contains)) {
      return (LeftOutReason.season, 'Best in ${_monthSpan(v.bestMonths)}');
    }
  }
  if (dates.isNotEmpty) {
    for (final a in alerts) {
      if (a.id.startsWith('landslides') &&
          a.covers(LatLng(c.latitude, c.longitude)) &&
          dates.any(a.on)) {
        return (LeftOutReason.season, '${a.title}: ${_firstSentence(a.text)}');
      }
    }
  }

  // A permit, or a day of its own.
  if (v?.permit case final permit?) {
    return (LeftOutReason.permit, permit);
  }
  final visit = v?.visitMinutes ?? defaultVisitMinutes;
  if (visit >= fullDayMinutes) {
    return (LeftOutReason.permit, 'Needs a full day (about ${formatDuration(visit)})');
  }

  // Far from every planned stop.
  if (route.isNotEmpty) {
    final hills = (v?.altitudeM ?? 0) >= 1000;
    var best = 1 << 30;
    LatLng? nearest;
    for (final p in route) {
      final m = travelMinutes(
        p,
        LatLng(c.latitude, c.longitude),
        hills: hills,
      );
      if (m < best) {
        best = m;
        nearest = p;
      }
    }
    if (nearest != null && best > farFromRouteMinutes) {
      final km =
          const Distance().as(
            LengthUnit.Kilometer,
            nearest,
            LatLng(c.latitude, c.longitude),
          ) *
          (hills ? 1.6 : 1.3);
      return (
        LeftOutReason.far,
        '${km.round()} km from your route, about ${formatDuration(best)} by road',
      );
    }
  }

  // The planner had to leave it out, or there was no room.
  final name = c.name.toLowerCase();
  if (notes.toLowerCase().contains('left out $name')) {
    return (LeftOutReason.time, 'Did not fit in any day');
  }
  final priority = v?.priority;
  return (
    LeftOutReason.time,
    [
      if (priority != null && priority >= 2)
        'Lower priority than the places planned'
      else
        'No room left in $daysCount ${daysCount == 1 ? 'day' : 'days'}',
      '${formatDuration(visit)} visit',
    ].join(' · '),
  );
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

const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Oct–Mar" for {10, 11, 12, 1, 2, 3}; months listed when they're apart.
String _monthSpan(Set<int> months) {
  if (months.length >= 12) return 'any month';
  // Start just after a month that isn't in the set, so a span that wraps
  // the new year reads in order.
  var first = 1;
  for (var m = 1; m <= 12; m++) {
    final before = m == 1 ? 12 : m - 1;
    if (months.contains(m) && !months.contains(before)) {
      first = m;
      break;
    }
  }
  final ordered = [
    for (var i = 0; i < 12; i++)
      if (months.contains((first - 1 + i) % 12 + 1)) (first - 1 + i) % 12 + 1,
  ];
  var contiguous = true;
  for (var i = 1; i < ordered.length; i++) {
    if (ordered[i] != ordered[i - 1] % 12 + 1) contiguous = false;
  }
  if (contiguous && ordered.length > 1) {
    return '${_monthNames[ordered.first - 1]}–${_monthNames[ordered.last - 1]}';
  }
  return ordered.map((m) => _monthNames[m - 1]).join(', ');
}

String _firstSentence(String text) {
  final i = text.indexOf('. ');
  return i < 0 ? text : text.substring(0, i + 1);
}

/// How many of [places] fit, and how many days they'd all need, for an
/// honest "21 places here · about 8–10 fit in 3 days · all need about 6
/// days". A day is about 8 hours of sightseeing; each place takes its
/// visit plus about 45 minutes of getting there and a break.
({int low, int high, int allDays}) placesThatFit(
  List<ExploreLocation> places,
  int days, {
  PlaceCatalog? catalog,
}) {
  if (places.isEmpty) return (low: 0, high: 0, allDays: 0);
  const dayMinutes = 8 * 60;
  const between = 45;
  final costs = [
    for (final p in places)
      (catalog
                  ?.match(p.name, near: LatLng(p.latitude, p.longitude))
                  ?.visitMinutes ??
              defaultVisitMinutes) +
          between,
  ]..sort();
  final total = costs.fold<int>(0, (a, b) => a + b);
  final allDays = math.max(1, (total / dayMinutes).ceil());
  // Comfortable: the planner's moderate pace (3 a day) up to what the
  // shortest visits allow in the time, never more than there are.
  var fitByTime = 0;
  var used = 0;
  for (final c in costs) {
    if (used + c > dayMinutes * days) break;
    used += c;
    fitByTime++;
  }
  final low = math.min(places.length, 3 * days);
  final high = math.min(places.length, math.max(low, math.min(fitByTime, 4 * days)));
  return (low: low, high: high, allDays: allDays);
}
