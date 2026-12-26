import 'package:latlong2/latlong.dart';

import '../../locations/domain/location.dart';
import '../../passport/domain/passport_spot.dart';
import '../../places/domain/verified_place.dart';
import 'area.dart';
import 'search_ranking.dart';

/// A place the app ships with, checked by hand: a verified place (with
/// hours, fees and tips) or a passport spot (a ghat, a fort, a village).
/// Search finds these, and city and area pages list them as sub-places, even
/// before anything has been fetched online.
class CuratedPlace {
  const CuratedPlace({
    required this.place,
    this.aliases = const [],
    this.areaKm,
  });

  final ExploreLocation place;

  /// Other names people use, lower case.
  final List<String> aliases;

  /// Villages open their own area page, this wide; null for other places.
  final double? areaKm;

  static const verifiedPrefix = 'verified-';
  static const spotPrefix = 'spot-';
}

/// Whether [placeId] is one of the app's hand-checked places.
bool isCuratedId(String placeId) =>
    placeId.startsWith(CuratedPlace.verifiedPrefix) ||
    placeId.startsWith(CuratedPlace.spotPrefix);

/// The app category for a curated kind of place, or null for kinds version
/// 1 doesn't show (cafés and dhabas).
LocationCategory? curatedCategory(String kind) => switch (kind) {
  'temple' ||
  'monastery' ||
  'fort' ||
  'palace' ||
  'tomb' ||
  'ghat' ||
  'observatory' ||
  'mosque' ||
  'church' ||
  'gurdwara' ||
  'museum' => LocationCategory.heritage,
  'lake' => LocationCategory.lake,
  'garden' || 'park' => LocationCategory.nature,
  'viewpoint' => LocationCategory.viewpoint,
  'village' => LocationCategory.hiddenGem,
  'food' || 'cafe' || 'restaurant' => null,
  _ => LocationCategory.photography,
};

/// "reckong-peo" → "Reckong Peo".
String _pretty(String raw) => raw
    .split(RegExp(r'[-_ ]+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

/// "Temple in Chitkul.", "A village near Sangla."
String _whatItIs(VerifiedPlace p, String town) => p.category != 'village'
    ? '${_pretty(p.category)} in $town.'
    : p.name.contains(town)
    ? 'A village to walk around.'
    : 'A village near $town.';

/// Every curated place, verified places first. A passport spot that is also
/// a verified place (Chitkul) appears once, as the verified place, with the
/// spot's names added. [cityNames] gives catalog city ids their names.
List<CuratedPlace> curatedPlaces({
  PlaceCatalog? verified,
  PassportCatalog? passport,
  Map<String, String> cityNames = const {},
}) {
  const distance = Distance();
  final out = <CuratedPlace>[];

  for (final p in verified?.places ?? const <VerifiedPlace>[]) {
    final category = curatedCategory(p.category);
    if (category == null) continue;
    final town = _pretty(p.town);
    out.add(
      CuratedPlace(
        place: ExploreLocation(
          id: '${CuratedPlace.verifiedPrefix}${p.id}',
          name: p.name,
          category: category,
          description: p.tip ?? _whatItIs(p, town),
          latitude: p.latitude,
          longitude: p.longitude,
          neighborhood: town,
          city: town,
          district: town,
          region: '',
        ),
        aliases: p.aliases,
        areaKm: p.category == 'village' ? villageAreaKm : null,
      ),
    );
  }

  for (final s in passport?.spots ?? const <PassportSpot>[]) {
    final category = curatedCategory(s.kind);
    if (category == null) continue;
    final twin = out.indexWhere(
      (c) =>
          distance(LatLng(c.place.latitude, c.place.longitude), s.location) <
              500 &&
          (nameScore(c.place.name, s.name) >= 80 ||
              nameScore(s.name, c.place.name) >= 80),
    );
    final names = [for (final a in s.aliases) a.toLowerCase()];
    if (twin >= 0) {
      final c = out[twin];
      out[twin] = CuratedPlace(
        place: c.place,
        aliases: {...c.aliases, ...names}.toList(),
        areaKm: c.areaKm ?? (s.kind == 'village' ? villageAreaKm : null),
      );
      continue;
    }
    final city = cityNames[s.cityId] ?? _pretty(s.cityId);
    out.add(
      CuratedPlace(
        place: ExploreLocation(
          id: '${CuratedPlace.spotPrefix}${s.id}',
          name: s.name,
          category: category,
          description: '${_pretty(s.kind)} in $city. Stamps your passport.',
          latitude: s.latitude,
          longitude: s.longitude,
          neighborhood: city,
          city: city,
          district: city,
          region: '',
        ),
        aliases: names,
        areaKm: s.kind == 'village' ? villageAreaKm : null,
      ),
    );
  }
  return out;
}

/// The places to list within [km] of [centre]: the saved ones and the
/// curated ones, nearest first. A saved place that is the same as a curated
/// one (same name, within 400 m) gives way to it, passing on its photo.
List<ExploreLocation> withCurated(
  List<ExploreLocation> saved,
  List<CuratedPlace> curated, {
  required LatLng centre,
  required double km,
}) {
  const distance = Distance();
  double from(ExploreLocation p) =>
      distance(centre, LatLng(p.latitude, p.longitude));
  bool same(ExploreLocation a, ExploreLocation b) =>
      distance(
            LatLng(a.latitude, a.longitude),
            LatLng(b.latitude, b.longitude),
          ) <
          400 &&
      (nameScore(a.name, b.name) >= 80 || nameScore(b.name, a.name) >= 80);

  final inside = [
    for (final c in curated)
      if (from(c.place) / 1000 <= km) c.place,
  ];
  final kept = <ExploreLocation>[];
  final merged = <ExploreLocation>[];
  for (final c in inside) {
    final twin = saved.where((s) => same(s, c)).firstOrNull;
    final photo = twin?.imageUrl;
    merged.add(
      (c.imageUrl == null || c.imageUrl!.isEmpty) &&
              photo != null &&
              photo.isNotEmpty
          ? c.copyWith(imageUrl: photo)
          : c,
    );
  }
  for (final s in saved) {
    if (from(s) / 1000 > km) continue;
    if (inside.any((c) => same(s, c))) continue;
    kept.add(s);
  }
  return [...merged, ...kept]..sort((a, b) => from(a).compareTo(from(b)));
}
