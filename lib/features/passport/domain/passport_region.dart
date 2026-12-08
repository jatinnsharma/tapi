import '../../explore/domain/city.dart';
import 'passport_stamp.dart';

/// The passport's country. Country → state → city → spot.
const passportCountry = 'India';

/// How much of one state the passport covers: its cities in the catalog,
/// and how many are stamped. Every city stamped earns the region badge.
class RegionProgress {
  const RegionProgress({
    required this.state,
    required this.stamped,
    required this.total,
  });

  final String state;
  final int stamped;
  final int total;

  bool get complete => total > 0 && stamped >= total;

  /// "2 / 7".
  String get label => '$stamped / $total';
}

/// The states the user has stamped at least one city in: complete ones
/// first, then the closest to complete.
List<RegionProgress> regionProgress(
  List<PassportStamp> stamps,
  List<City> cities,
) {
  final totals = <String, Set<String>>{};
  for (final city in cities) {
    (totals[city.state] ??= {}).add(city.id);
  }
  final stamped = <String, Set<String>>{};
  for (final stamp in stamps) {
    (stamped[stamp.city.state] ??= {}).add(stamp.city.id);
  }
  final regions = [
    for (final entry in stamped.entries)
      RegionProgress(
        state: entry.key,
        stamped: entry.value.length,
        total: totals[entry.key]?.length ?? 0,
      ),
  ];
  double share(RegionProgress r) => r.total == 0 ? 0 : r.stamped / r.total;
  regions.sort((a, b) {
    if (a.complete != b.complete) return a.complete ? -1 : 1;
    final byShare = share(b).compareTo(share(a));
    return byShare != 0 ? byShare : a.state.compareTo(b.state);
  });
  return regions;
}

/// Cities in the catalog and how many are stamped, for the whole country.
({int stamped, int total}) countryProgress(
  List<PassportStamp> stamps,
  List<City> cities,
) => (stamped: stamps.length, total: cities.length);
