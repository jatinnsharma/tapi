import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/local_rentals.dart';

const localRentalsAssetPath = 'assets/data/local_rentals.json';

/// The bundled scooter and motorbike hire (works offline); empty when the
/// file can't be read.
final rentalCatalogProvider = FutureProvider<RentalCatalog>((ref) async {
  try {
    final raw = await rootBundle.loadString(localRentalsAssetPath);
    return RentalCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return const RentalCatalog.empty();
  }
});
