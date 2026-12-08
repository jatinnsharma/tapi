import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/verified_place.dart';

final placeCatalogRepositoryProvider = Provider<PlaceCatalogRepository>((ref) {
  return PlaceCatalogRepository();
});

/// The bundled verified places, loaded once. Empty if they can't be read.
final placeCatalogProvider = FutureProvider<PlaceCatalog>((ref) {
  return ref.watch(placeCatalogRepositoryProvider).load();
});

/// Verified places bundled with the app (works offline). Starts with
/// Kinnaur; add a region by adding its places to the file.
class PlaceCatalogRepository {
  PlaceCatalogRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const assetPath = 'assets/data/places_himachal.json';

  final AssetBundle _bundle;
  Future<PlaceCatalog>? _loading;

  Future<PlaceCatalog> load() => _loading ??= _read();

  Future<PlaceCatalog> _read() async {
    try {
      final raw = await _bundle.loadString(assetPath);
      return PlaceCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return PlaceCatalog.empty();
    }
  }
}
