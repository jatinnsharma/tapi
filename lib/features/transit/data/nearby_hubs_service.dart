import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../tracking/data/directions_service.dart';
import '../domain/nearby_hubs.dart';

/// Every stand, station and airport in India, from the bundled file.
final hubCatalogProvider = FutureProvider<HubCatalog>((ref) async {
  final json = await rootBundle.loadString(NearbyHubsService.assetPath);
  return HubCatalog.fromJson(jsonDecode(json) as Map<String, dynamic>);
}, retry: (_, _) => null);

/// The hubs around a place, with the detour each makes on the way home when
/// that's given: the list at once, then with road distances.
final nearbyHubsProvider = StreamProvider.autoDispose
    .family<List<NearbyHub>, HubsQuery>((ref, q) async* {
      final catalog = await ref.watch(hubCatalogProvider.future);
      yield* NearbyHubsService(
        catalog,
        ref.read(directionsServiceProvider),
      ).watch(
        LatLng(q.lat, q.lng),
        home: q.homeLat == null || q.homeLng == null
            ? null
            : LatLng(q.homeLat!, q.homeLng!),
      );
    }, retry: (_, _) => null);

typedef HubsQuery = ({
  double lat,
  double lng,
  double? homeLat,
  double? homeLng,
});

/// [HubsQuery] with positions rounded to about a kilometre, so a small move
/// doesn't ask for the roads again.
HubsQuery hubsQuery(LatLng at, {LatLng? home}) {
  double r(double v) => double.parse(v.toStringAsFixed(2));
  return (
    lat: r(at.latitude),
    lng: r(at.longitude),
    homeLat: home == null ? null : r(home.latitude),
    homeLng: home == null ? null : r(home.longitude),
  );
}

/// The stands and stations around any place in India ([HubCatalog]), with
/// road distances from OSRM, which are kept on the phone.
class NearbyHubsService {
  const NearbyHubsService(this._catalog, this._directions);

  final HubCatalog _catalog;
  final DirectionsService _directions;

  static const assetPath = 'assets/data/transport_hubs.json';
  static const _cacheKey = 'nearby_hubs_v2';
  static const _maxSaved = 30;

  /// Roads change little, but the bundled places may with an update.
  static const maxAge = Duration(days: 60);

  /// What's around [at] straight away, by straight line (or the road
  /// distances saved before), then with road distances and, given [home],
  /// how far out of the way home each is.
  Stream<List<NearbyHub>> watch(LatLng at, {LatLng? home}) async* {
    final hubs = _catalog.near(at);
    if (hubs.isEmpty) {
      yield hubs;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final key = [
      at,
      ?home,
    ].map((p) => '${p.latitude},${p.longitude}').join('|');
    final now = DateTime.now().millisecondsSinceEpoch;
    final saved = _readAll(prefs);
    final entry = saved[key];
    if (entry != null && now - entry.at <= maxAge.inMilliseconds) {
      yield entry.hubs;
      return;
    }
    yield hubs;
    final byRoad = await _addRoads(at, hubs, home);
    if (byRoad == null) return;
    saved[key] = (at: now, hubs: byRoad);
    final newest = saved.entries.toList()
      ..sort((a, b) => b.value.at.compareTo(a.value.at));
    await prefs.setString(
      _cacheKey,
      jsonEncode({
        for (final e in newest.take(_maxSaved))
          e.key: {
            'at': e.value.at,
            'hubs': [for (final h in e.value.hubs) h.toJson()],
          },
      }),
    );
    yield byRoad;
  }

  /// Null when the roads can't be looked up now (no network).
  Future<List<NearbyHub>?> _addRoads(
    LatLng at,
    List<NearbyHub> hubs,
    LatLng? home,
  ) async {
    final points = [for (final h in hubs) h.location];
    double? km(double? metres) => metres == null ? null : metres / 1000;
    try {
      final (out, back) = await (
        _directions.distancesFrom(
          from: at,
          to: [...points, ?home],
          mode: TravelMode.car,
        ),
        home == null
            ? Future.value(const <double?>[])
            : _directions.distancesFrom(
                from: home,
                to: points,
                mode: TravelMode.car,
              ),
      ).wait;
      return withRoads(
        hubs,
        toHubs: [for (final m in out.take(hubs.length)) km(m)],
        hubsToHome: [for (final m in back) km(m)],
        toHome: home == null ? null : km(out.last),
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, ({int at, List<NearbyHub> hubs})> _readAll(
    SharedPreferences prefs,
  ) {
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return {};
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in json.entries)
          e.key: (
            at: (e.value['at'] as num).toInt(),
            hubs: [
              for (final h in e.value['hubs'] as List<dynamic>)
                ?NearbyHub.fromJson(h as Map<String, dynamic>),
            ],
          ),
      };
    } catch (_) {
      return {};
    }
  }
}
