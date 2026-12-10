import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../locations/data/nearby_places_service.dart';

/// A hospital, police station or petrol pump from OpenStreetMap.
class EmergencyPlace {
  const EmergencyPlace({
    required this.kind,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.distanceKm,
    this.phone,
  });

  /// "hospital", "police" or "fuel".
  final String kind;
  final String name;
  final double latitude;
  final double longitude;
  final double distanceKm;
  final String? phone;
}

/// The nearest of each kind to [from] from an Overpass answer: hospitals
/// (and clinics), police, and fuel. Nameless places get a generic name.
List<EmergencyPlace> parseEmergency(
  List<Map<String, dynamic>> elements,
  LatLng from,
) {
  const distance = Distance();
  final best = <String, EmergencyPlace>{};
  final bestScore = <String, double>{};
  for (final e in elements) {
    final tags = <String, String>{
      for (final entry in ((e['tags'] as Map?) ?? const {}).entries)
        entry.key.toString(): entry.value.toString(),
    };
    final center = e['center'] as Map?;
    final lat = (e['lat'] ?? center?['lat']) as num?;
    final lon = (e['lon'] ?? center?['lon']) as num?;
    if (lat == null || lon == null) continue;
    final amenity = tags['amenity'] ?? '';
    final kind = switch (amenity) {
      'hospital' || 'clinic' || 'doctors' => 'hospital',
      'police' => 'police',
      'fuel' => 'fuel',
      _ => null,
    };
    if (kind == null) continue;
    final km = distance(from, LatLng(lat.toDouble(), lon.toDouble())) / 1000;
    // A hospital beats a clinic nearby: count clinics 30% further away.
    final effective = kind == 'hospital' && amenity != 'hospital' ? km * 1.3 : km;
    if (effective >= (bestScore[kind] ?? double.infinity)) continue;
    bestScore[kind] = effective;
    final fallbackName = switch (kind) {
      'hospital' => amenity == 'hospital' ? 'Hospital' : 'Clinic',
      'police' => 'Police station',
      _ => 'Petrol pump',
    };
    best[kind] = EmergencyPlace(
      kind: kind,
      name: (tags['name:en'] ?? tags['name'] ?? fallbackName).trim(),
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      distanceKm: km,
      phone: tags['phone'] ?? tags['contact:phone'] ?? tags['emergency:phone'],
    );
  }
  const order = ['hospital', 'police', 'fuel'];
  return [for (final k in order) ?best[k]];
}

final emergencyServiceProvider = Provider<EmergencyService>((ref) {
  return EmergencyService(
    Dio(BaseOptions(connectTimeout: const Duration(seconds: 10))),
  );
});

/// Emergency places near "lat,lng" (rounded to ~100 m). An error when
/// OpenStreetMap can't be reached, so "none nearby" is never shown offline.
final emergencyNearProvider = FutureProvider.autoDispose
    .family<List<EmergencyPlace>, String>((ref, key) {
      final parts = key.split(',');
      return ref
          .read(emergencyServiceProvider)
          .near(LatLng(double.parse(parts[0]), double.parse(parts[1])));
    });

String emergencyKey(LatLng p) =>
    '${p.latitude.toStringAsFixed(3)},${p.longitude.toStringAsFixed(3)}';

/// Finds hospitals, police and fuel in OpenStreetMap (Overpass, no key).
class EmergencyService {
  EmergencyService(this._dio);

  final Dio _dio;
  final Map<String, List<EmergencyPlace>> _cache = {};

  Future<List<EmergencyPlace>> near(LatLng point, {int radiusMeters = 30000}) async {
    final key = '${emergencyKey(point)}@$radiusMeters';
    final cached = _cache[key];
    if (cached != null) return cached;
    final around = '(around:$radiusMeters,${point.latitude},${point.longitude})';
    final query =
        '[out:json][timeout:25];('
        'nwr["amenity"~"^(hospital|clinic|doctors)\$"]$around;'
        'nwr["amenity"="police"]$around;'
        'nwr["amenity"="fuel"]$around;'
        ');out center tags 200;';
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
        return _cache[key] = parseEmergency(elements, point);
      } catch (_) {
        // Try the next instance.
      }
    }
    // Not "nothing nearby": we just couldn't look.
    throw const EmergencyLookupFailed();
  }
}

/// No OpenStreetMap server answered (offline, or all busy).
class EmergencyLookupFailed implements Exception {
  const EmergencyLookupFailed();

  @override
  String toString() => 'Could not reach the map to look for help nearby.';
}
