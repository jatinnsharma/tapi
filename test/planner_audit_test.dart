// Planner audit: prints realistic plans in full, as a traveller would read
// them, for reviewing the planner by eye (TRANSIT.md, "Planner audit").
// Never fails on what it finds: the quality test does the counting.
//
//   flutter test test/planner_audit_test.dart
//       Offline rules planner, network blocked.
//   flutter test test/planner_audit_test.dart \
//       --dart-define=PLANNER_QUALITY_AI=true --dart-define=GEMINI_API_KEY=...
//       The real AI planner.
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
import 'package:real_world_exploration/features/planner/domain/before_you_go.dart';
import 'package:real_world_exploration/features/planner/domain/day_feasibility.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _useAi = bool.fromEnvironment('PLANNER_QUALITY_AI');

class _FileAssetBundle extends Fake implements AssetBundle {
  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsString();
}

/// The audit cases: what a traveller would type, as the form takes it.
/// `note` says what the form can't express (people, ₹ budget, food).
final _cases = <({String name, String note, PlannerInput input})>[
  (
    name: 'Chandigarh → Kalpa, 4 days, December, 2 friends',
    note: '₹12k each',
    input: PlannerInput(
      destination: 'Kinnaur (Kalpa & Chitkul)',
      cityId: 'kinnaur',
      daysCount: 4,
      travelingFrom: 'Chandigarh',
      startDate: DateTime(2026, 12, 18),
      companion: TripCompanion.friends,
      budget: TripBudget.budget,
    ),
  ),
  (
    name: 'Delhi → Manali, weekend (Fri night–Sun), couple, Volvo',
    note: 'leaves Friday night, back Sunday night',
    input: PlannerInput(
      destination: 'Manali',
      cityId: 'manali',
      daysCount: 2,
      travelingFrom: 'New Delhi',
      startDate: DateTime(2026, 12, 19),
      companion: TripCompanion.couple,
    ),
  ),
  (
    name: 'Delhi → Varanasi, 3 days, family with parents 60+',
    note: 'veg only',
    input: PlannerInput(
      destination: 'Varanasi',
      cityId: 'varanasi',
      daysCount: 3,
      travelingFrom: 'New Delhi',
      startDate: DateTime(2026, 12, 24),
      companion: TripCompanion.family,
      pace: TripPace.relaxed,
      walking: WalkingLevel.little,
      interests: const ['Spiritual', 'Food'],
    ),
  ),
  (
    name: 'Jaipur, 2 days in May, solo woman, low budget',
    note: 'heat; safety',
    input: PlannerInput(
      destination: 'Jaipur',
      cityId: 'jaipur',
      daysCount: 2,
      startDate: DateTime(2027, 5, 14),
      companion: TripCompanion.solo,
      budget: TripBudget.budget,
    ),
  ),
  (
    name: 'Agra day trip on a Friday',
    note: 'Taj Mahal is closed on Fridays',
    input: PlannerInput(
      destination: 'Agra',
      cityId: 'agra',
      daysCount: 1,
      travelingFrom: 'New Delhi',
      startDate: DateTime(2026, 12, 11),
      companion: TripCompanion.couple,
    ),
  ),
  (
    name: 'Chandigarh → Spiti/Kaza in January',
    note: 'Kunzum closed; only via Kinnaur',
    input: PlannerInput(
      destination: 'Spiti Valley',
      cityId: 'spiti',
      daysCount: 6,
      travelingFrom: 'Chandigarh',
      startDate: DateTime(2027, 1, 15),
      companion: TripCompanion.friends,
    ),
  ),
  (
    name: 'Shimla, Independence Day long weekend, by car',
    note: 'by car; traffic; monsoon',
    input: PlannerInput(
      destination: 'Shimla',
      cityId: 'shimla',
      daysCount: 3,
      travelingFrom: 'Chandigarh',
      startDate: DateTime(2027, 8, 13),
      companion: TripCompanion.family,
    ),
  ),
  (
    name: 'Hinglish: "kal se 3 din Kasol, 4 log, budget 8k per head"',
    note: 'typed into the destination box as it is',
    input: PlannerInput(
      destination: 'kal se 3 din Kasol, 4 log, budget 8k per head',
      daysCount: 3,
      startDate: DateTime(2026, 12, 11),
    ),
  ),
];

String _clock(int m) =>
    '${(m ~/ 60 % 24).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

void main() {
  if (!_useAi) TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('planner audit: plans in full', () async {
    SharedPreferences.setMockInitialValues({});
    final bundle = _FileAssetBundle();
    final cityRepo = CityRepository(bundle: bundle);
    final dio = Dio();
    final locRepo = LocationRepository(DatabaseService());
    final transitRepo = TransitRepository(bundle: bundle);
    final placesRepo = PlaceCatalogRepository(bundle: bundle);
    final routesRepo = RouteModesRepository(bundle: bundle);
    final service = TripPlannerService(
      geminiClient: GeminiClient(dio),
      nearbyPlacesService: NearbyPlacesService(dio, locRepo),
      locationRepository: locRepo,
      cityRepository: cityRepo,
      placeSearchService: PlaceSearchService(dio: dio, cityRepository: cityRepo),
      isAiReady: _useAi && geminiApiKey.isNotEmpty,
      transitRepository: transitRepo,
      placeCatalogRepository: placesRepo,
      routeModesRepository: routesRepo,
    );
    final index = await transitRepo.load();
    final catalog = await placesRepo.load();
    final routes = await routesRepo.load();
    final out = StringBuffer('=== PLANNER AUDIT (${_useAi ? 'AI' : 'offline'}) ===\n');

    for (final c in _cases) {
      final plan = await service.generatePlan(c.input);
      final month = c.input.startDate?.month;
      final dayIndex = month == null ? index : index.forMonth(month);
      out.writeln('\n##### ${c.name}  [${c.note}]');
      out.writeln('Title: ${plan.title} · destination: ${plan.destination} · '
          'start ${plan.startDate?.toIso8601String().substring(0, 10)} · '
          '${plan.companion.name}/${plan.pace.name}/${plan.budget.name}');
      out.writeln('Overview: ${plan.overview}');
      final modes = TripPlannerService.transitFor(
        dayIndex,
        c.input,
        null,
        routes: routes,
      ).modes;
      if (modes != null) {
        try {
          out.writeln('Modes: ${jsonEncode(modes.toJson())}');
        } catch (_) {
          out.writeln('Modes: ${modes.toJson()}');
        }
      }
      for (final leg in plan.gettingThere) {
        out.writeln('There: ${leg.mode.name} ${leg.from}→${leg.to} '
            '${leg.departs} ${leg.durationMinutes}min ${leg.operator ?? ''} '
            '₹${leg.fareInr} approx=${leg.approximate} ${leg.note ?? ''}');
      }
      for (final leg in plan.returnJourney) {
        out.writeln('Back: ${leg.mode.name} ${leg.from}→${leg.to} '
            '${leg.departs} ${leg.durationMinutes}min ${leg.operator ?? ''}');
      }
      for (var i = 0; i < plan.days.length; i++) {
        final day = plan.days[i];
        final ctx = contextForDay(
          plan,
          i,
          index: dayIndex,
          catalog: catalog,
          walkKm: plan.walking.walkKm,
        );
        final check = checkDay(day, ctx);
        out.writeln('-- Day ${day.dayNumber}: ${day.title} '
            '(${day.theme ?? ''}) sleep=${day.sleepAt} '
            'ends by ${_clock(check.endOfDay)}');
        if (day.dayTip != null) out.writeln('   tip: ${day.dayTip}');
        for (final s in check.schedule.stops) {
          final st = s.stop;
          out.writeln('   ${_clock(s.arrive)} ${st.placeName} '
              '[${st.category}, ${st.durationMinutes}min, ${st.timeSlot}, '
              'trust=${st.trust?.name}, hours=${st.openingHours}, '
              'fee=${st.entryFeeInr}] '
              '${st.legFromPrevious == null ? '' : 'leg=${st.legFromPrevious!.mode.name} ${st.legFromPrevious!.departs}'}');
        }
        for (final issue in check.issues) {
          out.writeln('   !! ${issue.kind.name}: ${issue.message}');
        }
        final planB = planBFor(plan, i, index: dayIndex, catalog: catalog);
        if (planB != null) out.writeln('   Plan B: $planB');
        if (day.foodSuggestions.isNotEmpty) {
          out.writeln('   Food: ${day.foodSuggestions.join(' | ')}');
        }
      }
      final budget = estimateBudget(plan);
      out.writeln('Budget: ₹${budget.low}–${budget.high} total for '
          '${budget.travellers}, ₹${budget.perPersonLow}–${budget.perPersonHigh} pp, '
          '${budget.nights} nights, travel included=${budget.travelIncluded}');
      for (final l in budget.lines) {
        out.writeln('   ${l.label}: ₹${l.low}–${l.high}');
      }
      for (final section in beforeYouGo(plan, index: dayIndex, catalog: catalog)) {
        out.writeln('Before you go · ${section.title}: ${section.items.join(' / ')}');
      }
    }
    // ignore: avoid_print
    print(out);
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('planner audit: why sample-trip days fail', () async {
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
      isAiReady: false,
      transitRepository: transitRepo,
      placeCatalogRepository: placesRepo,
      routeModesRepository: RouteModesRepository(bundle: bundle),
    );
    final index = await transitRepo.load();
    final catalog = await placesRepo.load();
    final trips = jsonDecode(
      await File('test/planner_quality/sample_trips.json').readAsString(),
    ) as List<dynamic>;
    final kinds = <String, int>{};
    final out = StringBuffer('=== WHY DAYS FAIL ===\n');
    for (final raw in trips) {
      final t = raw as Map<String, dynamic>;
      final input = PlannerInput(
        destination: t['destination'] as String,
        cityId: t['cityId'] as String?,
        daysCount: (t['days'] as num).toInt(),
        travelingFrom: t['from'] as String?,
        startDate: t['start'] == null ? null : DateTime.parse(t['start'] as String),
      );
      final plan = await service.generatePlan(input);
      final month = input.startDate?.month;
      final dayIndex = month == null ? index : index.forMonth(month);
      for (var i = 0; i < plan.days.length; i++) {
        final check = checkDay(
          plan.days[i],
          contextForDay(plan, i, index: dayIndex, catalog: catalog),
        );
        for (final issue in check.issues) {
          kinds.update(issue.kind.name, (n) => n + 1, ifAbsent: () => 1);
          out.writeln('${t['name']} · Day ${i + 1} · ${issue.kind.name}: '
              '${issue.message}');
        }
      }
    }
    out.writeln('By kind: $kinds');
    // ignore: avoid_print
    print(out);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
