import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/verified_trek.dart';

const trekAssetPath = 'assets/data/treks_himachal.json';

/// The bundled treks (works offline); empty when the file can't be read.
final trekCatalogProvider = FutureProvider<TrekCatalog>((ref) async {
  try {
    final raw = await rootBundle.loadString(trekAssetPath);
    return TrekCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return const TrekCatalog.empty();
  }
});
