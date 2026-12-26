import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../explore/data/city_repository.dart';
import '../../explore/data/place_search_service.dart';
import 'route_modes_repository.dart';
import 'transit_repository.dart';
import 'ways_there_repository.dart';

/// A town someone typed: its name, where it is, and its state when known.
typedef TownAt = ({String name, LatLng at, String? state});

/// Where the town [name] is: from the lists in the app when one has exactly
/// that name (so it works offline), else from the search. Null when nothing
/// has that name.
final townAtProvider = FutureProvider.autoDispose.family<TownAt?, String>((
  ref,
  name,
) async {
  final wanted = name.split(',').first.trim().toLowerCase();
  if (wanted.isEmpty) return null;

  final cities = await ref.watch(cityRepositoryProvider).getCities();
  for (final c in cities) {
    if (c.name.toLowerCase() == wanted) {
      return (name: c.name, at: c.location, state: c.state);
    }
  }
  final routes = await ref.watch(routeModesCatalogProvider.future);
  for (final p in routes.places) {
    if (p.name.toLowerCase() == wanted) {
      return (name: p.name, at: p.location, state: p.state);
    }
  }
  final index = await ref.watch(transitIndexProvider.future);
  for (final s in index.stops.values) {
    if (s.town.toLowerCase() == wanted) {
      return (name: s.town, at: s.location, state: s.region);
    }
  }
  final airport = (await ref.watch(flightNetworkProvider.future)).named(name);
  if (airport != null) {
    return (name: airport.city.split(' (').first, at: airport.at, state: null);
  }
  final found = await ref.watch(namedTownProvider(name).future);
  if (found == null) return null;
  return (
    name: found.title,
    at: found.location,
    state: found.state ?? found.subtitle,
  );
}, retry: (_, _) => null);
