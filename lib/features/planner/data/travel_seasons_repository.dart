import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/travel_seasons.dart';

/// The bundled seasonal alerts, loaded once. Empty if they can't be read.
final travelSeasonsProvider = FutureProvider<List<SeasonAlert>>((ref) async {
  try {
    return parseTravelSeasons(await rootBundle.loadString(travelSeasonsAsset));
  } catch (_) {
    return const [];
  }
});
