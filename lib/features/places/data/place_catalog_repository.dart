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

/// Verified places bundled with the app (works offline): Kinnaur in detail,
/// and the big sights elsewhere with their weekly closures and aarti times.
/// Add a region by adding a file to [assetPaths].
class PlaceCatalogRepository {
  PlaceCatalogRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const assetPath = 'assets/data/places_himachal.json';
  static const indiaAssetPath = 'assets/data/places_india.json';
  static const assetPaths = [assetPath, indiaAssetPath];

  final AssetBundle _bundle;
  Future<PlaceCatalog>? _loading;

  Future<PlaceCatalog> load() => _loading ??= _read();

  /// Every file that can be read, as one catalog. A file that's missing or
  /// broken is skipped.
  Future<PlaceCatalog> _read() async {
    final parts = <PlaceCatalog>[];
    for (final path in assetPaths) {
      try {
        final raw = await _bundle.loadString(path);
        parts.add(PlaceCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>));
      } catch (_) {}
    }
    if (parts.isEmpty) return PlaceCatalog.empty();
    return PlaceCatalog(
      [for (final p in parts) ...p.places],
      checkedOn: parts.first.checkedOn,
      disclaimer: parts.first.disclaimer,
    );
  }
}
