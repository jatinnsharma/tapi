import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/passport_spot.dart';

const passportSpotsAsset = 'assets/data/passport_spots.json';

/// The passport's spots, from [passportSpotsAsset]. A missing or broken file
/// gives an empty catalog: city stamps still work, just without spots.
final passportCatalogProvider = FutureProvider<PassportCatalog>((ref) async {
  try {
    final raw = await rootBundle.loadString(passportSpotsAsset);
    return parsePassportCatalog(raw);
  } catch (_) {
    return PassportCatalog.empty;
  }
});

PassportCatalog parsePassportCatalog(String raw) =>
    PassportCatalog.fromJson(json.decode(raw) as Map<String, dynamic>);
