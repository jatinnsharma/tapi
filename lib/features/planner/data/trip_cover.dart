import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../explore/data/city_repository.dart';
import '../../explore/domain/city.dart';
import '../domain/trip_plan.dart';

/// What a trip's photo is looked up by.
typedef TripCoverKey = ({
  String? cityId,
  String destination,
  double? lat,
  double? lng,
});

TripCoverKey tripCoverKey(TripPlan plan) {
  final first = plan.days.expand((d) => d.stops).firstOrNull;
  return (
    cityId: plan.cityId,
    destination: plan.destination,
    lat: first?.latitude,
    lng: first?.longitude,
  );
}

/// A photo this far from a trip's first stop still shows the same area.
const _maxCoverKm = 40.0;

/// The city whose photo stands for a trip: the one it was planned for, else
/// one of that name, else the nearest one to its first stop. Null where the
/// app has no photo of the area: better none than one of another place.
City? coverCityFor(List<City> cities, TripCoverKey key) {
  if (key.cityId case final id?) {
    for (final c in cities) {
      if (c.id == id) return c;
    }
  }
  final name = _names(key.destination).firstOrNull;
  if (name != null) {
    for (final c in cities) {
      if (_names(c.name).contains(name)) return c;
    }
  }
  final (lat, lng) = (key.lat, key.lng);
  if (lat == null || lng == null) return null;
  const distance = Distance();
  final at = LatLng(lat, lng);
  City? nearest;
  var best = _maxCoverKm;
  for (final c in cities) {
    final km = distance.as(LengthUnit.Meter, at, c.location) / 1000;
    if (km <= best) {
      best = km;
      nearest = c;
    }
  }
  return nearest;
}

/// "Havelock Island (Swaraj Dweep)": havelock island, swaraj dweep.
List<String> _names(String text) => [
  for (final part in text.toLowerCase().split(RegExp(r'[,()&/]|\band\b')))
    if (part.trim() case final name when name.isNotEmpty) name,
];

final tripCoverProvider = FutureProvider.family<City?, TripCoverKey>(
  (ref, key) async =>
      coverCityFor(await ref.watch(cityRepositoryProvider).getCities(), key),
);

/// A place at its best in [month], for the photo over "Plan a trip".
String seasonCityId(int month) => switch (month) {
  1 => 'rann-of-kutch',
  2 => 'hampi',
  3 => 'udaipur',
  4 => 'munnar',
  5 => 'tirthan-valley',
  6 => 'pangong-tso',
  7 => 'valley-of-flowers',
  8 => 'nubra-valley',
  9 => 'spiti-valley',
  10 => 'jodhpur',
  11 => 'varanasi',
  _ => 'alleppey',
};

final seasonCityProvider = FutureProvider.family<City?, int>(
  (ref, month) =>
      ref.watch(cityRepositoryProvider).getCityById(seasonCityId(month)),
);
