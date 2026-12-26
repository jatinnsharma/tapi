import '../../locations/domain/location.dart';
import 'curated_places.dart';

/// Words that say what a place is, not which one: "Prayer wheel", "Mani
/// wall", "Stupa", "Temple".
const _kinds = {
  'and',
  'big',
  'chorten',
  'church',
  'fountain',
  'garden',
  'ghat',
  'gompa',
  'gurudwara',
  'mandir',
  'mani',
  'masjid',
  'memorial',
  'monastery',
  'monument',
  'mosque',
  'new',
  'of',
  'old',
  'park',
  'point',
  'prayer',
  'shrine',
  'small',
  'statue',
  'stupa',
  'temple',
  'the',
  'view',
  'viewpoint',
  'wall',
  'wheel',
  'wheels',
};

List<String> _words(String name) => [
  for (final w in name.toLowerCase().split(RegExp(r'[^a-z0-9\u0900-\u097f]+')))
    if (w.isNotEmpty) w,
];

/// Whether [name] is only a kind of place ("Prayer wheel"), which tells a
/// visitor nothing about which one it is.
bool isUnnamed(String name) {
  final words = _words(name);
  return words.isEmpty || words.every(_kinds.contains);
}

/// [places] (nearest first) as a visitor wants them: the ones checked by
/// hand, then the ones with a photo, then the other named ones, and last the
/// map's nameless ones, each of those once. Nearest first within each.
List<ExploreLocation> bestFirst(List<ExploreLocation> places) {
  int rank(ExploreLocation p) => isCuratedId(p.id)
      ? 0
      : isUnnamed(p.name)
      ? 3
      : (p.imageUrl?.isNotEmpty ?? false)
      ? 1
      : 2;
  final seen = <String>{};
  final ranked = [
    for (final (i, p) in places.indexed)
      if (rank(p) < 3 || seen.add(_words(p.name).join(' ')))
        (rank: rank(p), at: i, place: p),
  ]..sort((a, b) => a.rank != b.rank ? a.rank - b.rank : a.at - b.at);
  return [for (final r in ranked) r.place];
}
