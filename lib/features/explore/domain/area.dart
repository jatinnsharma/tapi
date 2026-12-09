import 'package:latlong2/latlong.dart';

import 'city.dart';

/// How far around a searched place its page looks for sub-places, by the
/// kind of place in OpenStreetMap (`osm_key`, `osm_value`). Null for places
/// that aren't areas (a temple, a café): those open their details instead.
double? areaRadiusKm(String? osmKey, String? osmValue) =>
    switch ((osmKey, osmValue)) {
      ('place', 'city') => 25.0,
      ('place', 'town') => 15.0,
      (
        'place',
        'village' || 'suburb' || 'quarter' || 'neighbourhood' || 'locality',
      ) =>
        8.0,
      ('place', 'hamlet' || 'isolated_dwelling') => 6.0,
      ('place', 'island' || 'archipelago') => 20.0,
      ('place', 'county' || 'district' || 'municipality') => 40.0,
      ('place', 'state' || 'region' || 'province') => 60.0,
      ('boundary', 'administrative') => 40.0,
      ('boundary', 'national_park' || 'protected_area') => 30.0,
      ('natural', 'valley') => 25.0,
      ('leisure', 'nature_reserve') => 20.0,
      _ => null,
    };

/// Villages in the app's own data (Kalpa, Chitkul) open an area page this
/// wide.
const villageAreaKm = 6.0;

/// A stable id for the area around [at], for things kept per area (the
/// offline map pack).
String areaId(LatLng at) =>
    'area-${at.latitude.toStringAsFixed(3)},${at.longitude.toStringAsFixed(3)}';

/// An area that isn't in the city catalog, as a city the city page can show:
/// no blurb or photo of its own (the page uses its sub-places' photos).
City areaCity({
  required String name,
  required LatLng at,
  String? state,
  String? kind,
}) => City(
  id: areaId(at),
  name: name,
  state: state ?? '',
  latitude: at.latitude,
  longitude: at.longitude,
  blurb: '',
  imageUrl: '',
  category: kind ?? 'place',
);

/// The link to an area's page: `/area?name=…&lat=…&lng=…&km=…`.
String areaLocation({
  required String name,
  required LatLng at,
  required double radiusKm,
  String? state,
  String? kind,
}) => Uri(
  path: '/area',
  queryParameters: {
    'name': name,
    'lat': at.latitude.toStringAsFixed(5),
    'lng': at.longitude.toStringAsFixed(5),
    'km': radiusKm.toStringAsFixed(0),
    if (state != null && state.isNotEmpty) 'state': state,
    if (kind != null && kind.isNotEmpty) 'kind': kind,
  },
).toString();
