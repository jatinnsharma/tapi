import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../explore/data/city_repository.dart';
import '../../explore/domain/city.dart';
import '../../tracking/data/adventure_repository.dart';
import '../data/passport_catalog_repository.dart';
import '../data/passport_local_store.dart';
import '../domain/passport_region.dart';
import '../domain/passport_stamp.dart';

/// The user's passport stamps, first earned first, each with its spot seals
/// and event stamps. Rebuilt whenever a trip reaches a place (the tracking
/// service refreshes [visitedPlaceIdsProvider]) or a check-in is saved.
final passportStampsProvider = FutureProvider<List<PassportStamp>>((ref) async {
  ref.watch(visitedPlaceIdsProvider);
  final visits = await ref
      .watch(adventureRepositoryProvider)
      .getCountedPlaceVisits();
  final cities = await ref.watch(cityRepositoryProvider).getCities();
  final catalog = await ref.watch(passportCatalogProvider.future);
  final checkIns = await ref.watch(passportCheckInsProvider.future);
  final choices = await ref.watch(passportSpotChoicesProvider.future);
  return buildStamps(
    visits,
    cities,
    catalog: catalog,
    checkIns: checkIns,
    spotChoices: choices,
  );
});

/// Every catalog city (for state and country progress).
final passportCitiesProvider = FutureProvider<List<City>>(
  (ref) => ref.watch(cityRepositoryProvider).getCities(),
);

/// The passport by state, and the whole country: country → state → city.
typedef PassportRegions = ({
  List<RegionProgress> regions,
  int stampedCities,
  int totalCities,
});

final passportRegionsProvider = FutureProvider<PassportRegions>((ref) async {
  final stamps = await ref.watch(passportStampsProvider.future);
  final cities = await ref.watch(cityRepositoryProvider).getCities();
  return (
    regions: regionProgress(stamps, cities),
    stampedCities: stamps.length,
    totalCities: cities.length,
  );
});
