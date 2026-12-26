import '../../transit/domain/travel_areas.dart';
import 'city.dart';

/// What kind of place suits a month in most of India, and why.
({Set<String> categories, String why}) seasonFor(int month) => switch (month) {
  11 || 12 || 1 || 2 => (
    categories: {'beach', 'coastal', 'heritage'},
    why: 'Cool, dry days: the season for beaches, forts and old towns',
  ),
  3 || 4 || 5 || 6 => (
    categories: {'hill_station', 'adventure'},
    why: 'Get away from the heat in the hills',
  ),
  7 || 8 || 9 => (
    categories: {'nature', 'spiritual'},
    why: 'Monsoon green. Check roads before you go',
  ),
  _ => (
    categories: {'heritage', 'spiritual', 'nature'},
    why: 'Clear skies after the rains, and the festival season',
  ),
};

/// The cities whose kind suits the month of [day], without the ones that are
/// shut or cut off then. One of each state in turn, so the first few aren't
/// all from one corner of India.
List<City> seasonPicks(
  List<City> cities,
  DateTime day, {
  TravelAreas areas = TravelAreas.empty,
}) {
  final kinds = seasonFor(day.month).categories;
  final good = [
    for (final c in cities)
      if (kinds.contains(c.category) &&
          areas.seasonNote(c.location, day) == null)
        c,
  ];
  final seen = <String, int>{};
  final turn = <City, int>{
    for (final c in good) c: seen[c.state] = (seen[c.state] ?? 0) + 1,
  };
  final last = seen.values.fold(0, (a, b) => a > b ? a : b);
  return [
    for (var round = 1; round <= last; round++)
      for (final c in good)
        if (turn[c] == round) c,
  ];
}
