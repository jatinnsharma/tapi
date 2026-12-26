import 'package:latlong2/latlong.dart';

import '../../transit/domain/transit_index.dart';
import 'city.dart';
import 'curated_places.dart';

/// What someone at [at] would say when asked where they are: the village or
/// the timetable's town they're in, else the city they're close to. Null in
/// the middle of nowhere. From the app's own places, so it works offline.
String? townNear(
  LatLng at, {
  TransitIndex? index,
  List<CuratedPlace> curated = const [],
  List<City> cities = const [],
}) {
  const distance = Distance();
  String? nearest(Iterable<(String, LatLng)> places, double withinKm) {
    String? name;
    var best = withinKm * 1000;
    for (final (n, p) in places) {
      final m = distance(at, p);
      if (m <= best) (name, best) = (n, m);
    }
    return name;
  }

  return nearest([
        for (final s in index?.stops.values ?? const Iterable.empty())
          (s.town, LatLng(s.latitude, s.longitude)),
        for (final c in curated)
          if (c.areaKm != null)
            (
              c.place.name.replaceFirst(RegExp(r' [Vv]illage$'), ''),
              LatLng(c.place.latitude, c.place.longitude),
            ),
      ], 6) ??
      nearest([
        for (final c in cities)
          // "Spiti Valley (Kaza)" is "Spiti Valley" in a short line.
          (c.name.replaceFirst(RegExp(r' \(.*\)$'), ''), c.location),
      ], 25);
}
