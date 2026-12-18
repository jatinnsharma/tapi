import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../locations/data/nearby_places_service.dart';
import '../domain/planner_input.dart' show TripBudget;

/// A place to stay from OpenStreetMap: a hotel, guest house, homestay or
/// hostel. OpenStreetMap has no prices or availability; it's for knowing
/// what's there and calling ahead.
class Stay {
  const Stay({
    required this.id,
    required this.name,
    required this.kind,
    required this.latitude,
    required this.longitude,
    this.phone,
    this.website,
    this.stars,
    this.wheelchair,
  });

  final String id;
  final String name;

  /// "Hotel", "Guest house", "Hostel", "Homestay", "Camp site".
  final String kind;
  final double latitude;
  final double longitude;
  final String? phone;
  final String? website;
  final int? stars;

  /// "Wheelchair access", "Limited wheelchair access" or "No wheelchair
  /// access", from the OpenStreetMap wheelchair tag; null when untagged.
  final String? wheelchair;

  LatLng get location => LatLng(latitude, longitude);
}

/// Stays from an Overpass answer, best documented first (with a phone or
/// website, then by stars), without duplicates or nameless entries.
List<Stay> parseStays(List<Map<String, dynamic>> elements, {LatLng? near}) {
  const distance = Distance();
  final seen = <String>{};
  final stays = <Stay>[];
  for (final e in elements) {
    final tags = <String, String>{
      for (final entry in ((e['tags'] as Map?) ?? const {}).entries)
        entry.key.toString(): entry.value.toString(),
    };
    final name = (tags['name:en'] ?? tags['name'])?.trim();
    if (name == null || name.isEmpty) continue;
    if (!seen.add(name.toLowerCase())) continue;
    final center = e['center'] as Map?;
    final lat = (e['lat'] ?? center?['lat']) as num?;
    final lon = (e['lon'] ?? center?['lon']) as num?;
    if (lat == null || lon == null) continue;
    final tourism = tags['tourism'] ?? '';
    final homestay = tags['guest_house'] == 'homestay' ||
        name.toLowerCase().contains('homestay') ||
        name.toLowerCase().contains('home stay');
    stays.add(
      Stay(
        id: '${e['type'] ?? 'node'}/${e['id']}',
        name: name,
        kind: homestay
            ? 'Homestay'
            : switch (tourism) {
                'hotel' || 'motel' => 'Hotel',
                'guest_house' || 'chalet' || 'apartment' => 'Guest house',
                'hostel' => 'Hostel',
                'camp_site' => 'Camp site',
                _ => 'Stay',
              },
        latitude: lat.toDouble(),
        longitude: lon.toDouble(),
        phone: tags['phone'] ?? tags['contact:phone'],
        website: tags['website'] ?? tags['contact:website'],
        stars: int.tryParse(tags['stars'] ?? ''),
        wheelchair: switch (tags['wheelchair']) {
          'yes' || 'designated' => 'Wheelchair access',
          'limited' => 'Limited wheelchair access',
          'no' => 'No wheelchair access',
          _ => null,
        },
      ),
    );
  }
  int score(Stay s) =>
      (s.phone != null ? 2 : 0) + (s.website != null ? 1 : 0);
  stays.sort((a, b) {
    final byScore = score(b).compareTo(score(a));
    if (byScore != 0) return byScore;
    if (near != null) {
      return distance(near, a.location).compareTo(distance(near, b.location));
    }
    return a.name.compareTo(b.name);
  });
  return stays;
}

final staysServiceProvider = Provider<StaysService>((ref) {
  return StaysService(
    Dio(BaseOptions(connectTimeout: const Duration(seconds: 10))),
  );
});

/// Stays near a point, keyed "lat,lng" (rounded to ~100 m). Empty when
/// OpenStreetMap can't be reached.
final staysNearProvider = FutureProvider.autoDispose
    .family<List<Stay>, String>((ref, key) {
      final parts = key.split(',');
      return ref
          .read(staysServiceProvider)
          .near(LatLng(double.parse(parts[0]), double.parse(parts[1])));
    });

/// The [staysNearProvider] key for [point].
String staysKey(LatLng point) =>
    '${point.latitude.toStringAsFixed(3)},${point.longitude.toStringAsFixed(3)}';

/// Finds stays in OpenStreetMap through the public Overpass API (no key).
class StaysService {
  StaysService(this._dio);

  final Dio _dio;
  final Map<String, List<Stay>> _cache = {};

  Future<List<Stay>> near(LatLng point, {int radiusMeters = 4000}) async {
    final key = '${staysKey(point)}@$radiusMeters';
    final cached = _cache[key];
    if (cached != null) return cached;
    final query =
        '[out:json][timeout:25];'
        'nwr["tourism"~"^(hotel|motel|guest_house|hostel|chalet|apartment|camp_site)\$"]'
        '(around:$radiusMeters,${point.latitude},${point.longitude});'
        'out center tags 60;';
    for (final endpoint in NearbyPlacesService.overpassEndpoints) {
      try {
        final response = await _dio.post<Map<String, dynamic>>(
          endpoint,
          data: {'data': query},
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            receiveTimeout: const Duration(seconds: 30),
          ),
        );
        final elements = [
          for (final e in response.data?['elements'] as List<dynamic>? ?? [])
            Map<String, dynamic>.from(e as Map),
        ];
        return _cache[key] = parseStays(elements, near: point);
      } catch (_) {
        // Try the next instance.
      }
    }
    return const [];
  }
}

/// [stays] in the order that suits [budget]: hostels, homestays and guest
/// houses first on a budget; starred hotels first for luxury; as listed
/// otherwise. No prices are known, so it's the kind of place that moves.
List<Stay> staysForBudget(List<Stay> stays, TripBudget budget) {
  int rank(Stay s) => switch (budget) {
    TripBudget.budget => switch (s.kind) {
      'Hostel' => 0,
      'Homestay' => 1,
      'Guest house' => 2,
      'Camp site' => 3,
      _ => 4,
    },
    TripBudget.luxury => s.kind == 'Hotel' ? 0 - (s.stars ?? 0) : 10,
    TripBudget.moderate => switch (s.kind) {
      'Hotel' || 'Guest house' => 0,
      'Homestay' => 1,
      _ => 2,
    },
  };
  final indexed = [for (var i = 0; i < stays.length; i++) (i, stays[i])];
  indexed.sort((a, b) {
    final r = rank(a.$2).compareTo(rank(b.$2));
    return r != 0 ? r : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
