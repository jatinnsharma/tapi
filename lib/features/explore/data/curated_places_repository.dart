import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../passport/data/passport_catalog_repository.dart';
import '../../passport/domain/passport_spot.dart';
import '../../places/data/place_catalog_repository.dart';
import '../../places/domain/verified_place.dart';
import '../domain/curated_places.dart';
import 'city_repository.dart';

/// The app's hand-checked places (verified places and passport spots), for
/// search and for city and area pages. Bundled, so it works offline; a file
/// that can't be read just leaves its places out.
final curatedPlacesProvider = FutureProvider<List<CuratedPlace>>((ref) async {
  PlaceCatalog? verified;
  PassportCatalog? passport;
  var cityNames = const <String, String>{};
  try {
    verified = await ref.watch(placeCatalogProvider.future);
  } catch (_) {}
  try {
    passport = await ref.watch(passportCatalogProvider.future);
  } catch (_) {}
  try {
    final cities = await ref.watch(cityRepositoryProvider).getCities();
    cityNames = {for (final c in cities) c.id: c.name};
  } catch (_) {}
  return curatedPlaces(
    verified: verified,
    passport: passport,
    cityNames: cityNames,
  );
});
