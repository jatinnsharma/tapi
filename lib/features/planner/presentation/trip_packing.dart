import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../places/data/place_catalog_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/data/ways_there_repository.dart';
import '../domain/before_you_go.dart';
import '../domain/trip_extras.dart';
import '../domain/trip_plan.dart';

/// What to pack for [plan], with what the mountains need. The same list on
/// Home and on the trip, so both say the same count.
List<PackingSection> watchPackingList(WidgetRef ref, TripPlan plan) =>
    packingListFor(
      plan,
      maxAltitudeM: maxAltitudeOf(
        plan,
        index: ref.watch(transitIndexProvider).value,
        catalog: ref.watch(placeCatalogProvider).value,
        areas: ref.watch(travelAreasProvider).value,
      ),
    );
