import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/flights.dart';
import '../domain/travel_areas.dart';

const flightNetworkAsset = 'assets/data/flight_network.json';
const travelAreasAsset = 'assets/data/travel_areas.json';

/// Direct flights between Indian airports, bundled with the app. Empty if
/// the file can't be read.
final flightNetworkProvider = FutureProvider<FlightNetwork>((ref) async {
  try {
    return FlightNetwork.fromJson(
      jsonDecode(await rootBundle.loadString(flightNetworkAsset))
          as Map<String, dynamic>,
    );
  } catch (_) {
    return FlightNetwork.empty;
  }
});

/// Roads, ferries and temples that shut for a season, bundled with the app.
/// Empty if the file can't be read.
final travelAreasProvider = FutureProvider<TravelAreas>((ref) async {
  try {
    return TravelAreas.fromJson(
      jsonDecode(await rootBundle.loadString(travelAreasAsset))
          as Map<String, dynamic>,
    );
  } catch (_) {
    return TravelAreas.empty;
  }
});
