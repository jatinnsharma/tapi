import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../planner/domain/planner_input.dart' show TripBudget;
import '../domain/route_modes.dart';
import '../domain/timetable_bus_lookup.dart';
import 'transit_repository.dart';

const routeModesAsset = 'assets/data/route_modes.json';

/// The route table bundled with the app (works offline), loaded once. A
/// missing or broken file gives an empty table: only taxis show.
class RouteModesRepository {
  RouteModesRepository({AssetBundle? bundle}) : _bundle = bundle;

  final AssetBundle? _bundle;
  Future<RouteModesCatalog>? _loading;

  Future<RouteModesCatalog> load() => _loading ??= _read();

  Future<RouteModesCatalog> _read() async {
    try {
      final bundle = _bundle ?? rootBundle;
      return parseRouteModes(await bundle.loadString(routeModesAsset));
    } catch (_) {
      return RouteModesCatalog.empty;
    }
  }
}

final routeModesRepositoryProvider = Provider<RouteModesRepository>(
  (ref) => RouteModesRepository(),
);

final routeModesCatalogProvider = FutureProvider<RouteModesCatalog>(
  (ref) => ref.watch(routeModesRepositoryProvider).load(),
);

RouteModesCatalog parseRouteModes(String raw) =>
    RouteModesCatalog.fromJson(json.decode(raw) as Map<String, dynamic>);

/// The ways from one place to another on a day.
typedef TravelModesQuery = ({
  String from,
  String to,
  DateTime? day,
  TripBudget? budget,
});

/// Trains and flights from the route table, buses from the bundled
/// timetable (for the travel month), taxi as the fallback. Both tables ship
/// with the app, so this works offline.
final travelModesProvider = FutureProvider.autoDispose
    .family<TravelModes?, TravelModesQuery>((ref, query) async {
      final catalog = await ref.watch(routeModesCatalogProvider.future);
      final timetable = await ref.watch(transitIndexProvider.future);
      final day = query.day ?? DateTime.now();
      return availableModes(
        catalog,
        query.from,
        query.to,
        buses: timetable.isEmpty
            ? const NoBuses()
            : TimetableBusLookup(
                timetable.forMonth(day.month),
                catalog,
                budget: query.budget,
              ),
        day: day,
        budget: query.budget,
      );
    });
