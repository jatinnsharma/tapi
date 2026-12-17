import 'package:latlong2/latlong.dart';

import '../../places/domain/verified_trek.dart';
import '../../transit/domain/transit_index.dart';
import 'trip_plan.dart';

/// Months as words, for "Out of season in December".
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December',
];

/// The bus-stand towns the trip passes: the destination, and the nearest
/// stop to each planned place.
Set<String> tripTowns(TripPlan plan, TransitIndex? index) {
  if (index == null) return const {};
  return {
    ?index.matchStop(plan.destination)?.id,
    for (final day in plan.days)
      for (final s in day.stops)
        ?index.nearestStop(LatLng(s.latitude, s.longitude), maxKm: 25)?.id,
  };
}

/// A trek near the trip, with what to know for this group and these dates.
class TrekFit {
  const TrekFit(this.trek, this.notes);
  final VerifiedTrek trek;

  /// "Out of season in December (...)", "Hard for children and people over
  /// 60". Empty when nothing stands out.
  final List<String> notes;

  bool get inSeason => notes.every((n) => !n.startsWith('Out of season'));
}

/// Treks that start near the trip's towns, easiest first; in-season ones
/// before the rest.
List<TrekFit> treksForPlan(
  TripPlan plan,
  TrekCatalog catalog,
  TransitIndex? index,
) {
  final month = plan.startDate?.month;
  final group = plan.childAges.isNotEmpty || plan.seniors > 0;
  final fits = [
    for (final t in catalog.near(tripTowns(plan, index)))
      TrekFit(t, [
        if (month != null && !t.inSeason(month))
          'Out of season in ${_months[month - 1]} (usually walked in '
              '${t.bestMonths.map((m) => _months[m - 1].substring(0, 3)).join(', ')}).',
        if (group && t.difficulty == TrekDifficulty.difficult)
          'Hard for children and people over 60.',
      ]),
  ];
  fits.sort((a, b) {
    if (a.inSeason != b.inSeason) return a.inSeason ? -1 : 1;
    return a.trek.difficulty.index.compareTo(b.trek.difficulty.index);
  });
  return fits;
}
