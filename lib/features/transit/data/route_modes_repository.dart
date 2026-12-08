import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/route_modes.dart';

const routeModesAsset = 'assets/data/route_modes.json';

/// The route table, bundled with the app (works offline). A missing or
/// broken file gives an empty table: only the taxi estimate shows.
final routeModesCatalogProvider = FutureProvider<RouteModesCatalog>((
  ref,
) async {
  try {
    return parseRouteModes(await rootBundle.loadString(routeModesAsset));
  } catch (_) {
    return RouteModesCatalog.empty;
  }
});

RouteModesCatalog parseRouteModes(String raw) =>
    RouteModesCatalog.fromJson(json.decode(raw) as Map<String, dynamic>);

/// The bus timetable as [availableModes] sees it. Override with an adapter
/// over `transit_index.dart` so direct buses and hub → destination buses
/// come from the real timetable; until then only trains, flights and taxis
/// show.
final busLookupProvider = Provider<BusLookup>((ref) => const NoBuses());

/// The ways from one place to another on a day.
typedef TravelModesQuery = ({String from, String to, DateTime? day});

final travelModesProvider = FutureProvider.autoDispose
    .family<TravelModes?, TravelModesQuery>((ref, query) async {
      final catalog = await ref.watch(routeModesCatalogProvider.future);
      return availableModes(
        catalog,
        query.from,
        query.to,
        buses: ref.watch(busLookupProvider),
        day: query.day,
      );
    });
