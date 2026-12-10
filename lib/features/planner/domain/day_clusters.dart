import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

const _distance = Distance();

/// Splits [places] (best first) into days of [counts] places each, so a
/// day's stops sit close together: each day starts from the best place
/// still free and takes the places nearest to it, then visits them in
/// nearest-next order. The same places are used as taking them in order
/// would use; only which day they fall on and their order change.
List<List<T>> clusterIntoDays<T>(
  List<T> places,
  List<int> counts,
  LatLng Function(T place) at,
) {
  final total = counts.fold(0, (a, b) => a + math.max(b, 0));
  final left = places.take(total).toList();
  final days = <List<T>>[];
  for (final count in counts) {
    if (count <= 0 || left.isEmpty) {
      days.add(<T>[]);
      continue;
    }
    final seed = left.removeAt(0);
    final from = at(seed);
    final near = [...left]
      ..sort(
        (a, b) => _distance(from, at(a)).compareTo(_distance(from, at(b))),
      );
    final group = [seed, ...near.take(count - 1)];
    left.removeWhere(group.contains);
    days.add(_nearestNextOrder(group, at));
  }
  return days;
}

/// [group] from its first place, always going to the nearest one not yet
/// visited.
List<T> _nearestNextOrder<T>(List<T> group, LatLng Function(T) at) {
  if (group.length < 3) return group;
  final rest = group.skip(1).toList();
  final ordered = [group.first];
  while (rest.isNotEmpty) {
    final here = at(ordered.last);
    rest.sort(
      (a, b) => _distance(here, at(a)).compareTo(_distance(here, at(b))),
    );
    ordered.add(rest.removeAt(0));
  }
  return ordered;
}

/// [day] with the places that shut by 5 PM ([closesAt], minutes after
/// midnight, null when not known) first, earliest closing first, so the
/// evening slot goes to a place still open then. The rest keep their order.
List<T> closingEarlyFirst<T>(List<T> day, int? Function(T place) closesAt) {
  const evening = 17 * 60;
  final early = [
    for (final p in day)
      if (closesAt(p) case final c? when c <= evening) (place: p, closes: c),
  ]..sort((a, b) => a.closes.compareTo(b.closes));
  final earlyPlaces = [for (final e in early) e.place];
  return [
    ...earlyPlaces,
    for (final p in day)
      if (!earlyPlaces.contains(p)) p,
  ];
}

/// Places per day when [available] places are spread over [days] days with
/// at most [perDay] a day, as the rules planner does: no day runs out
/// early while later days have spare.
List<int> placesPerDay(int available, int days, int perDay) {
  final counts = <int>[];
  var left = available;
  for (var d = 1; d <= days; d++) {
    final daysLeft = days - d + 1;
    final n = math.min(math.max(perDay, 0), (left / daysLeft).ceil());
    final take = math.max(0, math.min(n, left));
    counts.add(take);
    left -= take;
  }
  return counts;
}
