import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/services/ai_status.dart';
import '../../../core/ui/friendly_error.dart';
import '../../ai/data/gemini_client.dart';
import '../../explore/data/city_repository.dart';
import '../../explore/data/curated_places_repository.dart';
import '../../explore/data/place_search_service.dart';
import '../../explore/domain/city.dart';
import '../../explore/domain/curated_places.dart';
import '../../locations/data/location_repository.dart';
import '../../locations/data/nearby_places_service.dart';
import '../../locations/domain/location.dart';
import '../../passport/data/passport_catalog_repository.dart';
import '../../passport/domain/passport_spot.dart';
import '../../places/data/place_catalog_repository.dart';
import '../../places/domain/stop_grounding.dart';
import '../../places/domain/verified_place.dart';
import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../transit/domain/route_modes.dart';
import '../../transit/domain/timetable_bus_lookup.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../../transit/domain/travel_areas.dart';
import '../domain/day_clusters.dart';
import '../domain/day_feasibility.dart';
import '../domain/journey_legs.dart';
import '../domain/left_out_places.dart';
import '../domain/must_visit.dart';
import '../domain/opening_hours.dart' show OpeningHours;
import '../domain/planner_input.dart';
import '../domain/rest_days.dart';
import '../domain/trip_leg.dart';
import '../domain/trip_party.dart';
import '../domain/trip_plan.dart';
import '../domain/travel_seasons.dart';
import '../domain/trip_request_parser.dart';
import '../domain/trip_timing.dart' show toStationMinutes;
import 'itinerary_repair.dart';

final tripPlannerServiceProvider = Provider<TripPlannerService>((ref) {
  return TripPlannerService(
    geminiClient: ref.watch(geminiClientProvider),
    nearbyPlacesService: ref.watch(nearbyPlacesServiceProvider),
    locationRepository: ref.watch(locationRepositoryProvider),
    cityRepository: ref.watch(cityRepositoryProvider),
    placeSearchService: ref.watch(placeSearchServiceProvider),
    isAiReady: ref.watch(aiReadyProvider),
    transitRepository: ref.watch(transitRepositoryProvider),
    placeCatalogRepository: ref.watch(placeCatalogRepositoryProvider),
    routeModesRepository: ref.watch(routeModesRepositoryProvider),
    curatedPlaces: () => ref.read(curatedPlacesProvider.future),
    travelAreas: () => ref.read(travelAreasProvider.future),
  );
});

/// What the bundled bus timetable knows about a trip: the stops at each
/// end, the suggested way there and back, and the buses around the
/// destination (for the AI to plan day trips around).
class TripTransit {
  const TripTransit({
    this.index,
    this.origin,
    this.destination,
    this.there,
    this.back,
    this.nearby = const [],
    this.modes,
  });

  /// The timetable these come from.
  final TransitIndex? index;
  final TransitStop? origin;
  final TransitStop? destination;
  final TransitJourney? there;
  final TransitJourney? back;
  final List<TransitService> nearby;

  /// Every way from the start to the destination: buses, trains and
  /// flights through hubs, taxi. Null without a starting city.
  final TravelModes? modes;

  static const none = TripTransit();

  /// "Arrive around 7:30 AM after the overnight HRTC bus from Chandigarh:
  /// keep the morning easy." Null without a journey.
  String? get arrivalTip {
    final j = there;
    if (j == null) return null;
    final from = j.first.from.town;
    final operator = j.first.service.operator;
    final arrives = j.arrives % 1440;
    final at = formatClock(arrives);
    final hours = (j.totalMinutes / 60).round();
    // Overnight means arriving the next morning; a journey of a day or more
    // that gets in later is just long.
    if (j.arrives >= 1440 && arrives < 12 * 60 && j.totalMinutes < 20 * 60) {
      return 'You arrive around $at after the overnight $operator bus from $from: freshen up and keep the morning easy.';
    }
    if (j.arrives >= 1440) {
      return 'A long journey (about $hours hours) from $from by $operator: you arrive around $at, so Day 1 is for resting.';
    }
    if (arrives >= 15 * 60) {
      return 'You arrive around $at by $operator from $from: just settle in and walk around in the evening.';
    }
    if (arrives >= 12 * 60) {
      return 'You arrive around $at by $operator from $from, so Day 1 is mostly settling in.';
    }
    return 'You arrive around $at by $operator from $from.';
  }
}

class TripPlannerService {
  TripPlannerService({
    required this.geminiClient,
    required this.nearbyPlacesService,
    required this.locationRepository,
    required this.cityRepository,
    required this.placeSearchService,
    required this.isAiReady,
    TransitRepository? transitRepository,
    PlaceCatalogRepository? placeCatalogRepository,
    RouteModesRepository? routeModesRepository,
    this.curatedPlaces,
    this.travelAreas,
  }) : transitRepository = transitRepository ?? TransitRepository(),
       placeCatalogRepository =
           placeCatalogRepository ?? PlaceCatalogRepository(),
       routeModesRepository = routeModesRepository ?? RouteModesRepository();

  final GeminiClient geminiClient;
  final NearbyPlacesService nearbyPlacesService;
  final LocationRepository locationRepository;
  final CityRepository cityRepository;
  final PlaceSearchService placeSearchService;
  final bool isAiReady;
  final TransitRepository transitRepository;

  /// Trains and flights between hubs, so the AI only suggests ones that run.
  final RouteModesRepository routeModesRepository;
  final PlaceCatalogRepository placeCatalogRepository;

  /// The app's hand-checked places (verified places and passport spots).
  /// Without it they're read from the bundled files.
  final Future<List<CuratedPlace>> Function()? curatedPlaces;

  /// Roads and temples that shut for a season, and places high enough to
  /// need rest first. Without it they're read from the bundled file.
  final Future<TravelAreas> Function()? travelAreas;

  static const _uuid = Uuid();
  static const Distance _distance = Distance();

  /// AI plans by request, kept across restarts so asking for the same trip
  /// twice costs one Gemini call. Rules-based plans are cheap and aren't
  /// cached, so a later request can still get an AI plan once AI is back.
  static const _planCacheKey = 'trip_plan_cache_v1';
  static const _planCacheMax = 15;
  static const _planCacheMaxAge = Duration(days: 30);

  /// Generates a comprehensive, day-by-day trip plan.
  /// Grounded in real OpenStreetMap/Wikipedia places for that destination.
  Future<TripPlan> generatePlan(PlannerInput request) async {
    // "kal se 3 din Kasol, 4 log" → Kasol, 3 days from tomorrow, 4 people.
    final input = applyTripRequest(request);
    final interests = [...input.interests]..sort();
    final start = input.startDate;
    final cacheKey = [
      input.destination.trim().toLowerCase(),
      input.daysCount,
      input.companion.name,
      input.pace.name,
      input.budget.name,
      input.language,
      interests.join('+').toLowerCase(),
      // A plan is for its dates, start and people: December isn't May.
      if (start != null) '${start.year}-${start.month}-${start.day}',
      input.travelingFrom?.trim().toLowerCase() ?? '',
      input.walking.name,
      input.travellers ?? '',
      input.budgetPerPersonInr ?? '',
      input.food?.name ?? '',
      if (input.eldersOrKids) 'elders',
      if (input.ownCar) 'car',
      if (input.childAges.isNotEmpty) 'kids${input.childAges.join('-')}',
      if (input.seniors > 0) 'seniors${input.seniors}',
      if (input.leaveAfter != null) 'after${input.leaveAfter}',
      if (input.homeBy != null) 'by${input.homeBy}',
      if (meetsAway(input.starters, input.meetPlace)) 'meet',
      if (input.mustVisit.isNotEmpty)
        'must${input.mustVisit.join('+').toLowerCase()}',
    ].join('_');

    final transitIndex = await _transitIndex();
    final catalog = await _placeCatalog();
    final routes = await routeModesRepository.load();

    final cached = await _readCachedPlan(cacheKey);
    if (cached != null) {
      final trip = _asNewTrip(
        cached,
        input,
        transitFor(
          transitIndex,
          input,
          input.destinationCoordinates,
          routes: routes,
        ),
        catalog,
      );
      final centre = input.destinationCoordinates;
      return centre == null
          ? trip
          : _withLeftOut(
              trip,
              await _fetchGroundingPlaces(centre),
              catalog,
              at: centre,
            );
    }

    // 1. Resolve coordinates & city info
    final (coords, matchedCity) = await _resolveDestination(input);
    final transit = transitFor(transitIndex, input, coords, routes: routes);

    // 2. Fetch and ground with real places around this destination
    final realPlaces = mustVisitFirst(
      await _withWanted(
        await _fetchGroundingPlaces(coords),
        input,
        coords,
      ),
      input.mustVisit,
    );

    // 3. Attempt Gemini generation if AI is configured
    if (isAiReady) {
      try {
        final plan =
            await _generateWithGemini(
              input: input,
              coords: coords,
              city: matchedCity,
              groundedPlaces: realPlaces,
              transit: transit,
              verifiedPlaces: catalog.near(coords, km: 60),
              seasonRules: seasonRulesForPrompt(
                await _areas(),
                coords,
                input,
              ),
            ).timeout(
              // Never keep the user waiting forever: past this, use the
              // rules planner below.
              const Duration(seconds: 100),
            );
        if (plan != null) {
          final full = withMustVisit(
            plan,
            input.mustVisit,
            realPlaces,
            newId: _uuid.v4,
          );
          await _writeCachedPlan(cacheKey, full);
          return await _withLeftOut(
            _asNewTrip(full, input, transit, catalog),
            realPlaces,
            catalog,
            at: coords,
          );
        }
      } catch (_) {
        // Fallback gracefully to deterministic rules planner (this includes
        // AiLimitException once the device's AI allowance is used up).
      }
    }

    // 4. Deterministic rules-based grounded planner fallback
    final fallbackPlan = _generateRulesBasedPlan(
      input: input,
      coords: coords,
      city: matchedCity,
      groundedPlaces: realPlaces,
      catalog: catalog,
      home: input.ownCar ? null : transit.back,
    );
    return _withLeftOut(
      _asNewTrip(
        withMustVisit(
          fallbackPlan,
          input.mustVisit,
          realPlaces,
          newId: _uuid.v4,
        ),
        input,
        transit,
        catalog,
      ),
      realPlaces,
      catalog,
      at: coords,
    );
  }

  /// [trip] with the places it had but didn't use, and why ("Not in this
  /// plan").
  Future<TripPlan> _withLeftOut(
    TripPlan trip,
    List<ExploreLocation> candidates,
    PlaceCatalog catalog, {
    LatLng? at,
  }) async {
    final areas = await _areas();
    trip = withoutShutTemples(trip, areas);
    if (at != null) {
      final from = (await _transitIndex())
          .matchStop(trip.travelingFrom)
          ?.location;
      trip = withRestDays(trip, at, areas, from: from);
    }
    final start = trip.startDate;
    final centre = trip.days
        .expand((d) => d.stops)
        .where((s) => s.hasValidCoordinates)
        .map((s) => s.coordinates)
        .firstOrNull;
    final alerts = start == null || centre == null
        ? const <SeasonAlert>[]
        : seasonAlertsFor(await _seasonAlerts(), centre, start, trip.daysCount);
    return trip.copyWith(
      notInPlan: leftOutPlaces(
        candidates: candidates,
        plan: trip,
        catalog: catalog,
        alerts: alerts,
      ),
    );
  }

  Future<TravelAreas> _areas() async {
    try {
      final loader = travelAreas;
      if (loader != null) return await loader();
      return TravelAreas.fromJson(
        jsonDecode(await rootBundle.loadString(travelAreasAsset))
            as Map<String, dynamic>,
      );
    } catch (_) {
      return TravelAreas.empty;
    }
  }

  Future<List<CuratedPlace>> _curated() async {
    final loader = curatedPlaces;
    if (loader != null) {
      try {
        return await loader();
      } catch (_) {
        return const [];
      }
    }
    PassportCatalog? passport;
    try {
      passport = parsePassportCatalog(
        await rootBundle.loadString(passportSpotsAsset),
      );
    } catch (_) {}
    return bundledCuratedPlaces(await _placeCatalog(), passport);
  }

  List<SeasonAlert>? _seasons;

  /// Fog, monsoon roads, heat and holiday rushes (bundled). Empty if they
  /// can't be read.
  Future<List<SeasonAlert>> _seasonAlerts() async {
    final known = _seasons;
    if (known != null) return known;
    try {
      return _seasons = parseTravelSeasons(
        await rootBundle.loadString(travelSeasonsAsset),
      );
    } catch (_) {
      return const [];
    }
  }

  Future<PlaceCatalog> _placeCatalog() async {
    try {
      return await placeCatalogRepository.load();
    } catch (_) {
      return PlaceCatalog.empty();
    }
  }

  Future<TransitIndex> _transitIndex() async {
    try {
      return await transitRepository.load();
    } catch (_) {
      return TransitIndex.empty();
    }
  }

  /// The buses for this trip from the timetable: where it starts and ends,
  /// the suggested journeys there and back, and the services near the
  /// destination.
  static TripTransit transitFor(
    TransitIndex index,
    PlannerInput input,
    LatLng? coords, {
    RouteModesCatalog routes = RouteModesCatalog.empty,
  }) {
    final start = input.startDate;
    if (start != null && !index.isEmpty) index = index.forMonth(start.month);
    // Every way there that exists (trains and flights too), so the AI never
    // suggests one that doesn't run.
    TravelModes? modesTo(String destination) {
      final from = input.travelingFrom;
      if (from == null) return null;
      return availableModes(
        routes,
        from,
        destination,
        buses: index.isEmpty
            ? const NoBuses()
            : TimetableBusLookup(index, routes, budget: input.budget),
        day: start,
        budget: input.budget,
      );
    }

    if (index.isEmpty) {
      final modes = modesTo(input.destination);
      return modes == null ? TripTransit.none : TripTransit(modes: modes);
    }
    // A stop with the same name far from the destination is another town
    // (Rampur in Uttar Pradesh is not Rampur Bushahr).
    final named = index.matchStop(input.destination);
    final destination =
        named != null &&
            (coords == null ||
                _distance(coords, named.location) <= 60000)
        ? named
        : (coords == null ? null : index.nearestStop(coords, maxKm: 25));
    final origin = index.matchStop(input.travelingFrom);
    final nearbyPoint = coords ?? destination?.location;
    return TripTransit(
      index: index,
      origin: origin,
      destination: destination,
      there: origin != null && destination != null
          ? index.recommended(
              origin.id,
              destination.id,
              budget: input.budget,
              departsFrom: input.rideAfter == null
                  ? null
                  : input.rideAfter! + toStationMinutes,
            )
          : null,
      back: origin != null && destination != null
          ? index.recommended(
              destination.id,
              origin.id,
              budget: input.budget,
              arrivesBy: input.rideHomeBy == null
                  ? null
                  : input.rideHomeBy! - toStationMinutes,
            )
          : null,
      nearby: nearbyPoint == null
          ? const []
          : index.servicesNear(nearbyPoint, km: 60),
      modes: modesTo(destination?.id ?? input.destination),
    );
  }

  /// Every generated plan becomes its own trip: a fresh id (so a cached plan
  /// never overwrites a saved trip the user has since edited) plus the
  /// request's own details that the cache key leaves out.
  TripPlan _asNewTrip(
    TripPlan plan,
    PlannerInput input,
    TripTransit transit,
    PlaceCatalog catalog,
  ) {
    final now = DateTime.now();
    final arrivalTip = input.ownCar ? null : transit.arrivalTip;
    // Matched to the verified places first, so two names for one place
    // ("Kashi Vishwanath Corridor" and "… Temple") count as one.
    final grounded = dropRepeatedStops([
      for (final d in plan.days) groundDay(verifyLegs(d, transit.index), catalog),
    ]);
    final days = [
      for (final day in grounded.map(
        (d) => inSlotOrder(d).withLegsAnchored(),
      ))
        day.dayNumber == 1 && arrivalTip != null
            ? day.copyWith(
                dayTip: day.dayTip == null || day.dayTip!.isEmpty
                    ? arrivalTip
                    : '$arrivalTip ${day.dayTip}',
              )
            : day,
    ];
    final (carFrom, carTo) = (transit.origin, transit.destination);
    final carKm = input.ownCar && carFrom != null && carTo != null
        ? transit.index?.roadKm(carFrom.id, carTo.id)
        : null;
    final trip = TripPlan(
      id: _uuid.v4(),
      title: plan.title,
      destination: input.destination,
      cityId: plan.cityId ?? input.cityId,
      daysCount: plan.daysCount,
      companion: input.companion,
      pace: input.pace,
      walking: input.walking,
      budget: input.budget,
      interests: input.interests,
      startDate: input.startDate,
      createdAt: now,
      updatedAt: now,
      days: days,
      overview: plan.overview,
      travelingFrom: input.travelingFrom,
      travellers: input.travellers,
      budgetPerPersonInr: input.budgetPerPersonInr,
      food: input.food,
      language: input.language,
      childAges: input.childAges,
      seniors: input.seniors,
      leaveAfter: input.leaveAfter,
      homeBy: input.homeBy,
      mustVisit: input.mustVisit,
      starters: input.starters,
      meetPlace: input.meetPlace,
      // The road distance from the bundled routes, when known; the rest of
      // the car's costs are the traveller's to fill in.
      ownCar: input.ownCar ? OwnCar(kmOneWay: carKm) : null,
      // In their own car there's no bus or train to plan around.
      gettingThere: input.ownCar ? const [] : journeyThere(transit),
      returnJourney: input.ownCar
          ? const []
          : transit.back?.toTripLegs() ?? const [],
    );
    // Check every day and fix what can be fixed (order, too many stops)
    // before the traveller sees it; the rest shows as a warning on the day.
    final fixed = autoFixPlan(
      lightFirstDay(trip),
      index: transit.index,
      catalog: catalog,
      walkKm: input.walking.walkKm,
    );
    // A day out with no bus back: sleep there, when that leaves the plan
    // with fewer problems.
    final stayed = stayWhereTheBusEnds(
      fixed,
      index: transit.index,
      catalog: catalog,
      walkKm: input.walking.walkKm,
    );
    // Home from where the last day ends, when a bus goes from there.
    return returnFromLastTown(
      stayed,
      index: transit.index,
      catalog: catalog,
      walkKm: input.walking.walkKm,
    );
  }

  Future<TripPlan?> _readCachedPlan(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_planCacheKey);
      if (raw == null) return null;
      final entry = (jsonDecode(raw) as Map<String, dynamic>)[key];
      if (entry is! Map<String, dynamic>) return null;
      final at = DateTime.fromMillisecondsSinceEpoch(entry['at'] as int);
      if (DateTime.now().difference(at) > _planCacheMaxAge) return null;
      return TripPlan.fromJson(entry['plan'] as Map<String, dynamic>);
    } catch (_) {
      return null; // A broken cache just means a fresh plan.
    }
  }

  Future<void> _writeCachedPlan(String key, TripPlan plan) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_planCacheKey);
      final cache = raw == null
          ? <String, dynamic>{}
          : jsonDecode(raw) as Map<String, dynamic>;
      cache[key] = {
        'at': DateTime.now().millisecondsSinceEpoch,
        'plan': plan.toJson(),
      };
      // Keep only the newest entries.
      final keys = cache.keys.toList()
        ..sort(
          (a, b) => ((cache[b] as Map)['at'] as int).compareTo(
            (cache[a] as Map)['at'] as int,
          ),
        );
      for (final old in keys.skip(_planCacheMax)) {
        cache.remove(old);
      }
      await prefs.setString(_planCacheKey, jsonEncode(cache));
    } catch (_) {}
  }

  /// Regenerates a single day with fresh stops and activities, avoiding
  /// places already planned on the other days.
  Future<TripDayPlan> regenerateDay({
    required TripPlan currentPlan,
    required int dayNumber,
  }) async {
    final (coords, matchedCity) = await _resolveDestination(
      PlannerInput(
        destination: currentPlan.destination,
        cityId: currentPlan.cityId,
        // The trip's own stops say where it is, even offline.
        destinationCoordinates: currentPlan.cityId == null
            ? _centreOf(currentPlan)
            : null,
        daysCount: currentPlan.daysCount,
      ),
    );

    final realPlaces = await _fetchGroundingPlaces(coords);
    final usedElsewhere = {
      for (final day in currentPlan.days)
        if (day.dayNumber != dayNumber)
          for (final stop in day.stops) ?stop.placeId,
    };
    final repairer = _repairerFor(realPlaces, coords, currentPlan.destination);
    TripDayPlan fallback(int n, Set<String> used) => _rulesDay(
      dayNumber: n,
      places: realPlaces,
      used: used,
      stopsPerDay: _stopsPerDay(currentPlan.pace),
      destination: currentPlan.destination,
      center: coords,
      city: matchedCity,
    );

    if (isAiReady) {
      try {
        final available = realPlaces
            .where((p) => !usedElsewhere.contains(p.id))
            .take(30)
            .map(
              (p) =>
                  '- ${p.name} (${p.category.name}) at ${p.latitude}, ${p.longitude}: ${p.description}',
            )
            .join('\n');
        final prompt =
            '''
Regenerate Day $dayNumber for a ${currentPlan.daysCount}-day trip to ${currentPlan.destination} (${currentPlan.companion.label}, ${currentPlan.pace.label} pace).
Pick ${_stopsPerDay(currentPlan.pace)} stops from these real places, copying each "placeName" exactly as written here:
$available

Return ONLY JSON:
{
  "dayNumber": $dayNumber,
  "title": "Fresh Theme for Day $dayNumber",
  "theme": "Theme description",
  "dayTip": "Helpful local tip",
  "foodSuggestions": ["Food place 1", "Food place 2"],
  "stops": [
    {
      "placeName": "Exact name from the list",
      "description": "Activity description",
      "timeSlot": "Morning",
      "durationMinutes": 90,
      "travelTimeFromPrevious": "10 min walk",
      "latitude": ${coords.latitude},
      "longitude": ${coords.longitude},
      "category": "heritage",
      "tip": "Tip",
      "openingHours": "Tu-Su 09:30-17:00; Mo off"
    }
  ]
}
''';
        final raw = await geminiClient
            .sendMessage(userMessage: prompt, maxTokens: 4096, json: true)
            .timeout(const Duration(seconds: 60));
        final parsed = jsonDecode(_extractJson(raw)) as Map<String, dynamic>;
        final repaired = await repairer.repair(
          [TripDayPlan.fromJson(parsed)],
          daysCount: 1,
          fallbackDay: (_, used) => fallback(dayNumber, used),
          alreadyUsed: usedElsewhere,
        );
        final grounded = groundDay(
          verifyLegs(
            _dropLooseLegs(repaired.single.copyWith(dayNumber: dayNumber)),
            await _transitIndex(),
          ),
          await _placeCatalog(),
        );
        return dropRepeatedStops(
          [grounded],
          elsewhere: [
            for (final day in currentPlan.days)
              if (day.dayNumber != dayNumber) ...day.stops,
          ],
        ).single.withLegsAnchored();
      } catch (_) {}
    }

    // Rules fallback for this single day
    return fallback(dayNumber, usedElsewhere);
  }

  ItineraryRepairer _repairerFor(
    List<ExploreLocation> places,
    LatLng center,
    String destination,
  ) {
    return ItineraryRepairer(
      places: places,
      center: center,
      geocode: (name) async {
        final found = await placeSearchService.geocodePlace(
          name,
          near: center,
          cityName: destination,
        );
        if (found == null) return null;
        return (
          point: found.location,
          placeId: found.placeId ?? 'osm-${found.title}',
        );
      },
    );
  }

  /// Stops a day for [input]: by pace, at most two with elders or small
  /// children.
  static int _stopsPerDayFor(PlannerInput input) => input.eldersOrKids
      ? math.min(_stopsPerDay(input.pace), 2)
      : _stopsPerDay(input.pace);

  static int _stopsPerDay(TripPace pace) => switch (pace) {
    TripPace.relaxed => 2,
    TripPace.moderate => 3,
    TripPace.packed => 4,
  };

  Future<(LatLng, City?)> _resolveDestination(PlannerInput input) async {
    if (input.destinationCoordinates != null) {
      return (input.destinationCoordinates!, null);
    }

    if (input.cityId != null) {
      final city = await cityRepository.getCityById(input.cityId!);
      if (city != null) return (city.location, city);
    }

    final matched = await cityRepository.searchCities(input.destination);
    if (matched.isNotEmpty) {
      return (matched.first.location, matched.first);
    }

    // Search via PlaceSearchService (OSM Geocoding)
    final results = await placeSearchService.search(input.destination);
    if (results.isNotEmpty) {
      return (results.first.location, results.first.city);
    }

    // Never plan somewhere else quietly: say the place wasn't found.
    throw DestinationNotFound(input.destination);
  }

  Future<List<ExploreLocation>> _fetchGroundingPlaces(LatLng coords) async {
    try {
      // Trigger background Overpass / Wikipedia fetch with timeout
      await nearbyPlacesService
          .ensureFresh(coords)
          .timeout(const Duration(seconds: 4), onTimeout: () => 0);
    } catch (_) {}

    final all = await locationRepository.getAll();
    // Mystery places are left out of plans: an itinerary would print their
    // names. The app's hand-checked places join them, so a plan has real
    // places even offline.
    return withCurated(
      [for (final p in all) if (!p.isMystery) p],
      await _curated(),
      centre: coords,
      km: 40,
    );
  }

  /// [places] with the must-see ones it lacks, looked up on the map (up to
  /// five, within 60 km). One that isn't found is left for the trip to say.
  Future<List<ExploreLocation>> _withWanted(
    List<ExploreLocation> places,
    PlannerInput input,
    LatLng centre,
  ) async {
    final out = [...places];
    for (final name in input.mustVisit.take(5)) {
      if (findPlace(name, out) != null) continue;
      try {
        final found = await placeSearchService
            .geocodePlace(
              name,
              near: centre,
              cityName: input.destination,
              withinKm: 60,
            )
            .timeout(const Duration(seconds: 8));
        if (found == null) continue;
        out.add(
          ExploreLocation(
            id: found.placeId ?? 'osm-${found.title}',
            // As the traveller named it, so they recognise it.
            name: name,
            description: '',
            latitude: found.location.latitude,
            longitude: found.location.longitude,
            category: found.category,
          ),
        );
      } catch (_) {
        // Offline: the trip says the place wasn't found.
      }
    }
    return out;
  }

  Future<TripPlan?> _generateWithGemini({
    required PlannerInput input,
    required LatLng coords,
    required City? city,
    required List<ExploreLocation> groundedPlaces,
    TripTransit transit = TripTransit.none,
    List<VerifiedPlace> verifiedPlaces = const [],
    List<String> seasonRules = const [],
  }) async {
    final placesContext = groundedPlaces
        .take(40)
        .map((p) {
          return '- ${p.name} (Category: ${p.category.name}, Lat: ${p.latitude}, Lng: ${p.longitude}): ${p.description}';
        })
        .join('\n');

    final transitSection = transitPromptSection(transit);
    final placesSection = placesPromptSection(verifiedPlaces);
    // Only ask for bus legs where there's a timetable to take them from.
    final legExample = transitSection.isEmpty
        ? ''
        : ',\n          "legFromPrevious": {"mode": "bus / sharedJeep / cab / walk", "departs": "09:30", "durationMinutes": 150, "operator": "HRTC", "from": "Reckong Peo", "to": "Sangla"}';

    final sleepExample = transitSection.isEmpty
        ? ''
        : '\n      "sleepAt": "Town slept in after this day, only when it is not the usual base (e.g. Chitkul)",';

    final systemPrompt =
        '''
You are an expert Indian travel itinerary planner. You create vibrant, culturally authentic, and realistic day-by-day travel plans grounded in genuine places in India.
Ground your itinerary in the following REAL places known for this area:
$placesContext

STRICT REQUIREMENTS:
1. Return strictly raw JSON with NO markdown code fences, NO explanation.
2. Plan each stop for a time slot when the place is open (many museums close on Mondays or Fridays; temples often close in the afternoon).
3. Prefer places from the list above and copy their names exactly as written. Only add a place that is not listed if it is a well-known real landmark in this destination, and give its true coordinates.
4. Keep each day in one area: places close to each other go on the same day. See popular places early in the day (calmer before 10 AM, busier at weekends). Hotels usually check in at 12 PM and out at 11 AM, so plan the arrival and last day around bags. On a budget trip prefer shared jeeps, local buses and autos at the union rate over private cabs.
5. The JSON schema must match:
{
  "title": "Title of trip",
  "overview": "Overview of this trip",
  "days": [
    {
      "dayNumber": 1,
      "title": "Day title",
      "theme": "Day theme",
      "dayTip": "Local tip (e.g. dress code, best time to visit)",
      "foodSuggestions": ["Specific famous food or street eatery"],
      "planB": "One or two sentences: what to do instead if it rains, the road is closed or a bus is missed",$sleepExample
      "stops": [
        {
          "placeName": "Name of real place",
          "description": "What to do and see here",
          "timeSlot": "Morning / Afternoon / Evening",
          "durationMinutes": 90,
          "travelTimeFromPrevious": "15 min cab / walk",
          "latitude": 28.6139,
          "longitude": 77.2090,
          "category": "heritage / spiritual / food / nature",
          "tip": "Short insider tip",
          "openingHours": "Typical hours in OpenStreetMap format, e.g. Tu-Su 09:30-17:00; Mo off, or 24/7 for ghats, streets and open areas"$legExample
        }
      ]
    }
  ]
}
$transitSection$placesSection''';

    final langInstruction = switch (input.language) {
      'hi' =>
        '- Language: Write all titles, overview, day themes, descriptions, tips, and food suggestions in Hindi (हिंदी script).',
      'hinglish' =>
        '- Language: Hinglish, the way friends text in India: Hindi in Roman letters mixed with English (e.g. "Subah jaldi niklo, 9 baje tak bheed badh jaati hai"). Keep place names as they are.',
      _ =>
        '- Language: Simple, friendly English with local Indian words where they fit (dhaba, ghat, chai). Short sentences, like a friend who knows the place.',
    };

    final start = input.startDate;
    final seasonAlerts = start == null
        ? const <SeasonAlert>[]
        : seasonAlertsFor(
            await _seasonAlerts(),
            coords,
            start,
            input.daysCount,
          );
    final userMessage =
        '''
Create a ${input.daysCount}-day trip itinerary to ${input.destination}.
- Companion: ${input.companion.label} (${input.companion.description})
- Pacing: ${input.pace.label} (${input.pace.description})
- Budget: ${input.budget.label} (${input.budget.description})
- Walking: ${input.walking.label} (${input.walking.description}). Keep walks between stops within about ${input.walking.walkKm} km; further apart means a cab or bus.
- Interests: ${input.interests.isEmpty ? 'Highlights & Culture' : input.interests.join(', ')}
${input.travelingFrom != null ? '- Traveling from: ${input.travelingFrom}' : ''}
${tripFactsForPrompt(input, there: journeyThere(transit), back: transit.back?.toTripLegs() ?? const [], alerts: seasonAlerts).join('\n')}
${seasonRules.join('\n')}
$langInstruction

Generate exactly ${input.daysCount} days with 2 to 4 stops per day matching the pace.
''';

    final response = await geminiClient.sendMessage(
      systemPrompt: systemPrompt,
      userMessage: userMessage,
      maxTokens: 8192,
      json: true,
    );

    final cleanJson = _extractJson(response);
    final data = jsonDecode(cleanJson) as Map<String, dynamic>;

    final rawDays = data['days'] as List<dynamic>? ?? [];
    final parsedDays = rawDays
        .whereType<Map<String, dynamic>>()
        .map(TripDayPlan.fromJson)
        .map(_dropLooseLegs)
        .toList();
    if (parsedDays.isEmpty) return null;

    final days = await _repairerFor(groundedPlaces, coords, input.destination)
        .repair(
          parsedDays,
          daysCount: input.daysCount,
          fallbackDay: (n, used) => _rulesDay(
            dayNumber: n,
            places: groundedPlaces,
            used: used,
            stopsPerDay: _stopsPerDayFor(input),
            destination: input.destination,
            center: coords,
            city: city,
          ),
        );

    return TripPlan(
      id: _uuid.v4(),
      title:
          data['title'] as String? ??
          tripTitle(input.daysCount, input.destination),
      destination: input.destination,
      cityId: input.cityId ?? city?.id,
      daysCount: input.daysCount,
      companion: input.companion,
      pace: input.pace,
      budget: input.budget,
      interests: input.interests,
      startDate: input.startDate,
      createdAt: DateTime.now(),
      days: days,
      overview: data['overview'] as String?,
    );
  }

  TripPlan _generateRulesBasedPlan({
    required PlannerInput input,
    required LatLng coords,
    required City? city,
    required List<ExploreLocation> groundedPlaces,
    PlaceCatalog? catalog,
    TransitJourney? home,
  }) {
    final used = <String>{};
    final days = <TripDayPlan>[];
    // A journey home in the morning leaves no time for sightseeing that
    // day: the last day is for travel, and the places go on the others.
    final travelDay =
        home != null && input.daysCount > 1 && leavesBeforeNoon(home.departs);
    final sightDays = travelDay ? input.daysCount - 1 : input.daysCount;
    // Spread the places over the days rather than running out early, and
    // keep each day's places close together (the best place left starts
    // each day, its nearest neighbours join it).
    // Once each: the same place can come from two lists under two ids
    // ("Bering Nag Temple" as a hidden gem and as heritage).
    final unique = <String>{};
    final names = <String>{};
    final places = [
      for (final p in groundedPlaces)
        if (unique.add(p.id) && names.add(p.name.trim().toLowerCase())) p,
    ];
    final groups = clusterIntoDays(
      places,
      placesPerDay(places.length, sightDays, _stopsPerDayFor(input)),
      (p) => LatLng(p.latitude, p.longitude),
    );
    final start = input.startDate;
    for (var d = 1; d <= sightDays; d++) {
      final picked = start == null || catalog == null
          ? groups[d - 1]
          : closingEarlyFirst(groups[d - 1], (p) {
              // When the place shuts that day, from its verified hours.
              final v = catalog.match(
                p.name,
                near: LatLng(p.latitude, p.longitude),
              );
              final day = DateTime(start.year, start.month, start.day + d - 1);
              final ranges = OpeningHours.parse(v?.openingHours)
                  ?.on(day.weekday);
              if (ranges == null || ranges.isEmpty) return null;
              return ranges.map((r) => r.end).reduce(math.max);
            });
      days.add(
        _rulesDay(
          dayNumber: d,
          places: groundedPlaces,
          used: used,
          stopsPerDay: picked.length,
          destination: input.destination,
          center: coords,
          city: city,
          picked: picked,
        ),
      );
    }
    if (travelDay) days.add(travelHomeDay(input.daysCount, home));

    return TripPlan(
      id: _uuid.v4(),
      title: tripTitle(input.daysCount, input.destination),
      destination: input.destination,
      cityId: input.cityId ?? city?.id,
      daysCount: input.daysCount,
      companion: input.companion,
      pace: input.pace,
      budget: input.budget,
      interests: input.interests,
      startDate: input.startDate,
      createdAt: DateTime.now(),
      days: days,
      overview:
          'A curated journey through ${input.destination} tailored for a ${input.companion.label.toLowerCase()} trip at a ${input.pace.label.toLowerCase()} pace.',
    );
  }

  /// One day built from real places not in [used] (which it adds to). Stops
  /// carry the place's id, so arriving counts as visiting it. With no places
  /// left it's a free day: it never makes up places.
  TripDayPlan _rulesDay({
    required int dayNumber,
    required List<ExploreLocation> places,
    required Set<String> used,
    required int stopsPerDay,
    required String destination,
    required LatLng center,
    required City? city,
    List<ExploreLocation>? picked,
  }) {
    final fresh =
        picked ??
        places
            .where((p) => !used.contains(p.id))
            .take(math.max(0, stopsPerDay));

    final chosen = fresh.toList();
    TripStop stopFor(ExploreLocation p, int s) => TripStop(
      id: _uuid.v4(),
      placeName: p.name,
      description: p.description.isNotEmpty
          ? p.description
          : 'Take your time here and look around.',
      timeSlot: slotByCount(s, chosen.length),
      durationMinutes: 75,
      travelTimeFromPrevious: s > 0 ? 'Short cab ride or walk' : null,
      latitude: p.latitude,
      longitude: p.longitude,
      category: p.category.name,
      placeId: p.id,
      xpReward: p.xpReward,
    );

    final stops = <TripStop>[];
    for (final p in chosen) {
      used.add(p.id);
      stops.add(stopFor(p, stops.length));
    }

    final where = city?.name ?? destination;
    if (stops.isEmpty) {
      // Nothing (left) to suggest: say so instead of making places up.
      return TripDayPlan(
        dayNumber: dayNumber,
        title: places.isEmpty ? 'Explore $where' : 'Free day',
        theme: places.isEmpty
            ? 'Places around $where'
            : 'Rest, or see more of $where at your own pace',
        stops: const [],
        foodSuggestions: const [
          'Ask at your stay for the local favourite, and eat where it\'s busy.',
        ],
        dayTip: places.isEmpty
            ? 'We couldn\'t load places around $where. Connect to the '
                  'internet and regenerate this day, or ask your hosts what '
                  'to see nearby.'
            : 'A slower day: revisit a favourite, or ask locals for what '
                  'isn\'t on the map.',
      );
    }

    return TripDayPlan(
      dayNumber: dayNumber,
      title: switch (dayNumber) {
        1 => 'First look at $where',
        2 => 'Heritage and markets',
        3 => 'Quieter corners and views',
        _ => 'More of $where',
      },
      theme: stops.map((s) => s.placeName).take(2).join(' and '),
      stops: stops,
      foodSuggestions: const [
        'Breakfast near your stay: ask for the local favourite.',
        'Lunch at a busy local dhaba or thali place.',
      ],
      dayTip: 'Carry some cash for small shops and stay hydrated.',
    );
  }

  /// Bus timetables for the AI, with rules for planning around them. Empty
  /// when the timetable doesn't cover this trip.
  static String transitPromptSection(TripTransit transit) {
    final index = transit.index;
    final modes = transit.modes;
    final modesSection = modes == null
        ? ''
        : '\nGETTING THERE (every way that exists):\n'
              '${modesPromptSection(modes).trimRight()}';
    if (index == null || (transit.nearby.isEmpty && transit.there == null)) {
      return modesSection;
    }
    final lines = <String>[
      '',
      'PUBLIC TRANSPORT (real bus timetables for this area; plan around them):',
      for (final service in transit.nearby.take(20))
        index.describeForPrompt(service),
    ];
    final there = transit.there;
    if (there != null) {
      lines.add(
        'Getting there: ${there.toTripLegs().map((l) => '${l.from} → ${l.to}: ${l.summary}').join('; then ')}. '
        'The traveller arrives at ${formatClock(there.arrives % 1440)} on Day 1.',
      );
    }
    lines.addAll([
      '5. Day 1 starts when the traveller arrives. After an overnight bus keep Day 1 light; if they arrive after 12:00, plan at most one easy stop.',
      '6. Moving between towns (not within one) works only on the buses listed: give that stop a "legFromPrevious" with mode, departs (HH:mm, from the list), durationMinutes and operator. Never invent bus times.',
      '7. Make sure each day ends where the traveller sleeps, and mention the last bus back in "dayTip" when a day trip depends on it. If no bus gets them back the same day, give that day a "sleepAt" with the town they stay in, and start the next day from there. Where no listed bus fits, use "mode": "cab" and say so in the tip.',
    ]);
    if (modesSection.isNotEmpty) lines.add(modesSection);
    return lines.join('\n');
  }

  /// Checks the AI's bus legs against the timetable. A bus that's in it is
  /// replaced by the timetable's own ride (with the boarding point and
  /// fare); one that isn't is kept but marked approximate, so the app says
  /// to check it locally. Cabs and walks pass through.
  static TripDayPlan verifyLegs(TripDayPlan day, TransitIndex? index) {
    TripLeg check(TripLeg leg) {
      if (!leg.mode.isScheduled) return leg;
      final from = index?.matchStop(leg.from);
      final to = index?.matchStop(leg.to);
      final at = leg.departsMinutes;
      if (index != null && from != null && to != null && at != null) {
        for (final trip in index.trips(from.id, to.id, expandShuttles: true)) {
          if (trip.departs == at) return trip.toTripLeg();
        }
      }
      return leg.copyWith(approximate: true);
    }

    return day.copyWith(
      stops: [
        for (final stop in day.stops)
          stop.legFromPrevious == null
              ? stop
              : stop.copyWith(legFromPrevious: check(stop.legFromPrevious!)),
      ],
    );
  }

  /// An AI leg with no departure time and no duration says nothing the
  /// free-text estimate doesn't: drop it so the timeline shows the route.
  static TripDayPlan _dropLooseLegs(TripDayPlan day) => day.copyWith(
    stops: [
      for (final stop in day.stops)
        stop.legFromPrevious != null &&
                stop.legFromPrevious!.departs == null &&
                stop.legFromPrevious!.durationMinutes == null
            ? TripStop.fromJson({...stop.toJson(), 'legFromPrevious': null})
            : stop,
    ],
  );

  /// The JSON object in a reply, ignoring code fences or any text around it.
  String _extractJson(String response) {
    final text = response.trim();
    final first = text.indexOf('{');
    final last = text.lastIndexOf('}');
    if (first < 0 || last <= first) return text;
    return text.substring(first, last + 1);
  }
}

/// [curatedPlaces] from the two catalogs ([TripPlannerService] can't take
/// the Riverpod provider's copy outside the app).
List<CuratedPlace> bundledCuratedPlaces(
  PlaceCatalog verified,
  PassportCatalog? passport,
) => curatedPlaces(verified: verified, passport: passport);

/// The middle of a trip's stops, or null when it has none.
LatLng? _centreOf(TripPlan plan) {
  final stops = [
    for (final d in plan.days)
      for (final s in d.stops)
        if (s.latitude != 0 || s.longitude != 0) s,
  ];
  if (stops.isEmpty) return null;
  return LatLng(
    stops.map((s) => s.latitude).reduce((a, b) => a + b) / stops.length,
    stops.map((s) => s.longitude).reduce((a, b) => a + b) / stops.length,
  );
}

/// The destination couldn't be found: shown to the traveller instead of a
/// plan for somewhere else.
class DestinationNotFound implements Exception, UserFacingError {
  const DestinationNotFound(this.destination);

  final String destination;

  @override
  String get message =>
      'Couldn\'t find "$destination". Try the name of a town or place, '
      'like Kasol or Varanasi, or choose from popular cities.';

  @override
  String toString() => 'DestinationNotFound($destination)';
}

/// The trip's own facts for the AI, one line each: the dates and their
/// weekdays, when the journey gets in and when the one home leaves, the
/// people, the ₹ budget and food. Lines it doesn't know are left out.
List<String> tripFactsForPrompt(
  PlannerInput input, {
  List<TripLeg> there = const [],
  List<TripLeg> back = const [],
  List<SeasonAlert> alerts = const [],
}) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  final lines = <String>[];
  final start = input.startDate;
  if (start != null) {
    final end = start.add(Duration(days: input.daysCount - 1));
    lines.add(
      '- Dates: Day 1 is ${shortDate(start)} ${start.year}, the last day '
      '${shortDate(end)} (${months[start.month - 1]}). Put each stop on a '
      'day it is open (weekly closures), and suit the season.',
    );
  }
  final arrival = journeyArrival(there);
  if (arrival != null) {
    lines.add(
      '- Gets in on Day 1 at about ${formatClock(arrival)}. Start Day 1 '
      'after that, leaving time to check in and freshen up.',
    );
  }
  final departs = back.firstOrNull?.departsMinutes;
  if (departs != null) {
    lines.add(
      '- The journey home leaves on the last day at ${formatClock(departs)}: '
      'end that day at least an hour before.',
    );
  }
  final people = input.travellers;
  if (people != null) {
    lines.add('- People: $people');
  }
  final perPerson = input.budgetPerPersonInr;
  if (perPerson != null) {
    lines.add(
      '- Budget: about ${formatInr(perPerson)} per person for the whole '
      'trip, travel included. Suggest stays, food and transport that fit it.',
    );
  }
  final food = input.food;
  if (food != null) {
    lines.add(switch (food) {
      FoodPreference.veg =>
        '- Food: vegetarian only. Suggest veg places and dishes.',
      FoodPreference.jain =>
        '- Food: Jain (no onion, garlic or root vegetables). Suggest places '
            'that serve Jain food.',
      FoodPreference.nonVeg => '- Food: eats non-veg too.',
    });
  }
  if (input.eldersOrKids) {
    lines.add(
      '- Elders or small children are coming: at most 2 stops a day, short '
      'walks, few stairs or steep climbs, and a rest after lunch.',
    );
  }
  if (input.childAges.isNotEmpty) {
    final ages = [...input.childAges]..sort();
    lines.add(
      '- Children aged ${ages.join(', ')} are coming: pick places they '
      'will enjoy too, and note where a stop is unsuitable for them.',
    );
  }
  if (input.seniors > 0) {
    lines.add(
      '- ${input.seniors} of the group ${input.seniors == 1 ? 'is' : 'are'} '
      '60 or older: avoid long climbs and keep rest stops.',
    );
  }
  if (input.mustVisit.isNotEmpty) {
    lines.add(
      '- MUST include these places, each on a day it is open: '
      '${input.mustVisit.join('; ')}.',
    );
  }
  if (input.ownCar) {
    lines.add(
      '- Going in their own car: plan by road with driving times and '
      'parking; no bus or train legs. Avoid hill roads after dark.',
    );
  }
  for (final alert in alerts) {
    lines.add('- ${alert.title}: ${alert.text}');
  }
  return lines;
}

/// The journey there to plan Day 1 around: the timetable bus, else the
/// suggested way when it's a timed train (Delhi → Varanasi by the Vande
/// Bharat). A taxi or a flight without a time says nothing about when
/// Day 1 can start, so it isn't saved; the traveller can still pick one.
List<TripLeg> journeyThere(TripTransit transit) {
  final bus = transit.there?.toTripLegs();
  if (bus != null && bus.isNotEmpty) return bus;
  final suggested = transit.modes?.options
      .where((o) => o.suggested)
      .firstOrNull;
  if (suggested == null) return const [];
  final timedTrain = suggested.legs.any(
    (l) => l.mode == TransportMode.train && l.departs != null,
  );
  return timedTrain ? tripLegsFor(suggested) : const [];
}

/// "1 day in Agra", "3 days in Varanasi".
String tripTitle(int days, String destination) =>
    '$days ${days == 1 ? 'day' : 'days'} in $destination';


/// Morning or afternoon for stop [index] of [count] in a day the rules
/// planner builds: the first half in the morning, the rest after lunch. A
/// day of 3–4 places fits in daylight this way; never "Evening" by
/// position (that pushed later stops past dark and got them dropped).
String slotByCount(int index, int count) {
  if (count <= 1) return 'Morning';
  return index < (count + 1) ~/ 2 ? 'Morning' : 'Afternoon';
}

/// The last day when the journey [home] leaves in the morning: no places,
/// just the time to be at the stop.
TripDayPlan travelHomeDay(int dayNumber, TransitJourney home) {
  final first = home.first;
  final what = first.service.mode == TripLegMode.bus
      ? 'bus'
      : first.service.mode.label.toLowerCase();
  final at = formatClock(home.departs % 1440);
  final from = first.from.town;
  return TripDayPlan(
    dayNumber: dayNumber,
    title: 'Travel home',
    theme: 'Your $what home leaves $from at $at',
    stops: const [],
    foodSuggestions: const [
      'Eat an early breakfast, or pack something for the road.',
    ],
    dayTip:
        'Your ${first.service.operator} $what home leaves $from at $at. '
        'Pack the night before and be at the stop 30 minutes early.',
  );
}
