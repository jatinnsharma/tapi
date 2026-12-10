// Planner quality: runs the trip planner on a fixed set of sample trips
// and reports how good the plans are (TRANSIT.md, "Quality test set").
//
//   flutter test test/planner_quality_test.dart
//       Offline rules planner, network blocked: fast and repeatable.
//   flutter test test/planner_quality_test.dart \
//       --dart-define=PLANNER_QUALITY_AI=true --dart-define=GEMINI_API_KEY=...
//       The real AI planner, for checking a prompt change.
//   add --dart-define=WRITE_BASELINE=true to save the result as the new
//       baseline (test/planner_quality/baseline[_ai].json).
//
// With a baseline saved, the test fails when legs verified fall or failing
// days or invented places rise. Run it before merging any planner or
// prompt change.

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/database/database_service.dart';
import 'package:real_world_exploration/core/services/ai_status.dart';
import 'package:real_world_exploration/features/ai/data/gemini_client.dart';
import 'package:real_world_exploration/features/explore/data/city_repository.dart';
import 'package:real_world_exploration/features/explore/data/place_search_service.dart';
import 'package:real_world_exploration/features/locations/data/location_repository.dart';
import 'package:real_world_exploration/features/locations/data/nearby_places_service.dart';
import 'package:real_world_exploration/features/places/data/place_catalog_repository.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/plan_quality.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_request_parser.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _useAi = bool.fromEnvironment('PLANNER_QUALITY_AI');
const _writeBaseline = bool.fromEnvironment('WRITE_BASELINE');

/// Serves bundled assets straight from the repo's files.
class _FileAssetBundle extends Fake implements AssetBundle {
  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsString();
}

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.firstWhere((v) => v.name == name, orElse: () => fallback);

PlannerInput _inputFrom(Map<String, dynamic> t) => PlannerInput(
  destination: t['destination'] as String,
  cityId: t['cityId'] as String?,
  daysCount: (t['days'] as num).toInt(),
  travelingFrom: t['from'] as String?,
  startDate: t['start'] == null ? null : DateTime.parse(t['start'] as String),
  companion: _enum(TripCompanion.values, t['companion'], TripCompanion.friends),
  pace: _enum(TripPace.values, t['pace'], TripPace.moderate),
  budget: _enum(TripBudget.values, t['budget'], TripBudget.moderate),
  walking: WalkingLevel.parse(t['walking'] as String?),
  interests: [for (final i in t['interests'] as List<dynamic>? ?? []) '$i'],
  travellers: (t['travellers'] as num?)?.toInt(),
  budgetPerPersonInr: (t['budgetPerPersonInr'] as num?)?.toInt(),
  food: FoodPreference.parse(t['food'] as String?),
);

void main() {
  // The test binding blocks the network, which keeps the offline run
  // repeatable; the AI run needs it.
  if (!_useAi) TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test(
    'planner quality on the sample trips',
    () async {
      SharedPreferences.setMockInitialValues({});
      final bundle = _FileAssetBundle();
      final cityRepo = CityRepository(bundle: bundle);
      final dio = Dio();
      final locRepo = LocationRepository(DatabaseService());
      final transitRepo = TransitRepository(bundle: bundle);
      final placesRepo = PlaceCatalogRepository(bundle: bundle);
      final service = TripPlannerService(
        geminiClient: GeminiClient(dio),
        nearbyPlacesService: NearbyPlacesService(dio, locRepo),
        locationRepository: locRepo,
        cityRepository: cityRepo,
        placeSearchService: PlaceSearchService(dio: dio, cityRepository: cityRepo),
        isAiReady: _useAi && geminiApiKey.isNotEmpty,
        transitRepository: transitRepo,
        placeCatalogRepository: placesRepo,
      );
      final index = await transitRepo.load();
      final catalog = await placesRepo.load();
      final routes = await RouteModesRepository(bundle: bundle).load();

      final trips = jsonDecode(
        await File('test/planner_quality/sample_trips.json').readAsString(),
      ) as List<dynamic>;
      // 25 sample trips, the 8 planner-audit cases (PLANNER_AUDIT.md) and
      // 4 for the Indian money and time rules (December follow-ups).
      expect(trips.length, inInclusiveRange(20, 40));

      final results = <PlanQuality>[];
      for (final raw in trips) {
        final t = raw as Map<String, dynamic>;
        final input = _inputFrom(t);
        final plan = await service.generatePlan(input);
        // A request typed as text ("3 din Kasol") sets its own days.
        expect(
          plan.days,
          hasLength(applyTripRequest(input).daysCount),
          reason: t['name'] as String,
        );
        final month = input.startDate?.month;
        results.add(
          measurePlan(
            plan,
            index: month == null ? index : index.forMonth(month),
            catalog: catalog,
            routes: routes,
          ),
        );
      }

      final summary = QualitySummary(results);
      // ignore: avoid_print
      print(summary.report());
      final out = File('build/planner_quality${_useAi ? '_ai' : ''}.json');
      await out.parent.create(recursive: true);
      await out.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'summary': summary.toJson(),
          'trips': [for (final r in results) r.toJson()],
        }),
      );

      final baselineFile = File(
        'test/planner_quality/baseline${_useAi ? '_ai' : ''}.json',
      );
      if (_writeBaseline) {
        await baselineFile.writeAsString(
          const JsonEncoder.withIndent('  ').convert(summary.toJson()),
        );
      } else if (baselineFile.existsSync()) {
        final baseline =
            jsonDecode(await baselineFile.readAsString()) as Map<String, dynamic>;
        final worse = summary.regressionsAgainst(baseline);
        expect(worse, isEmpty, reason: worse.join(' '));
      }
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
