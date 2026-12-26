import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../tracking/data/directions_service.dart';
import '../../transit/domain/ways_there.dart';
import '../domain/city.dart';
import 'city_repository.dart';

/// Where the road distances to cities are asked from.
typedef RoughSpot = ({double lat, double lng});

/// [at] to about a kilometre: enough for the way to a city, no new request
/// for every step someone takes, and nobody is told exactly where they are.
RoughSpot roughSpot(LatLng at) => (
  lat: double.parse(at.latitude.toStringAsFixed(2)),
  lng: double.parse(at.longitude.toStringAsFixed(2)),
);

/// Km by road from a spot to the cities around it, by the city's id: one
/// request for all of them. No value while offline; it tries again a few
/// times, for when the connection comes back.
final cityRoadKmProvider = FutureProvider.autoDispose
    .family<Map<String, int>, RoughSpot>(
      (ref, spot) async {
        final from = LatLng(spot.lat, spot.lng);
        final directions = ref.read(directionsServiceProvider);
        final repository = ref.watch(cityRepositoryProvider);
        // Cities stay where they are: asking once is enough, unless it failed.
        final kept = ref.keepAlive();
        try {
          final cities = await repository.getNearbyCities(from, limit: 60);
          final meters = await directions.distancesFrom(
            from: from,
            to: [for (final c in cities) c.location],
            mode: TravelMode.car,
          );
          return {
            for (var i = 0; i < cities.length && i < meters.length; i++)
              if (meters[i] case final m?) cities[i].id: (m / 1000).round(),
          };
        } catch (_) {
          kept.close();
          rethrow;
        }
      },
      retry: (count, _) =>
          count < 5 ? Duration(seconds: 5 * (count + 1)) : null,
    );

const _distance = Distance();

/// Km from [from] to [city] as the crow flies. In the hills the road is
/// often three times as long.
double straightKmTo(LatLng from, City city) =>
    _distance(from, city.location) / 1000;

/// "412 km by road"; "≈ 105 km away" (the straight line) until that's known.
String kmAwayLabel(LatLng from, City city, Map<String, int> roadKm) =>
    switch (roadKm[city.id]) {
      final km? => '$km km by road',
      null => '≈ ${straightKmTo(from, city).round()} km away',
    };

/// [cities] nearest first: by road as far as that's known, else by the
/// straight line and the bends a road usually has.
List<City> nearestFirst(
  List<City> cities,
  LatLng from,
  Map<String, int> roadKm,
) {
  final away = {
    for (final c in cities)
      c: roadKm[c.id]?.toDouble() ?? straightKmTo(from, c) * 1.4,
  };
  return [...cities]..sort((a, b) => away[a]!.compareTo(away[b]!));
}

/// Whether [city] makes a trip of two or three days from [from]: far enough
/// to feel like one, and not a day each way on the road.
bool isWeekendAway(LatLng from, City city, Map<String, int> roadKm) {
  if (roadKm[city.id] case final km?) {
    // 200 km through the hills take as long as 350 km across the plains,
    // and the way out of a valley is hill road too.
    final most = inHills(from)
        ? 200
        : inHills(city.location)
        ? 300
        : 350;
    return km >= 80 && km <= most;
  }
  final km = straightKmTo(from, city);
  if (km < 80 || km > 350) return false;
  // Out of a valley the road can be four times the straight line, down to
  // the plains (Chitkul to Dehradun) as much as to the next valley: say
  // nothing until it's known.
  if (inHills(from)) return false;
  return roughGroundHours(from, city.location) <= 8;
}
