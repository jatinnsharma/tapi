import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/config/feature_flags.dart';
import '../../core/config/service_area.dart';
import '../../core/services/location_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/glass.dart';
import '../auth/application/display_name_provider.dart';
import '../explore/data/city_distance.dart';
import '../explore/data/city_repository.dart';
import '../explore/data/curated_places_repository.dart';
import '../explore/domain/curated_places.dart';
import '../explore/domain/town_near.dart';
import '../explore/presentation/widgets/explore_search_bar.dart';
import '../explore/presentation/widgets/nearby_cities_section.dart';
import '../locations/data/location_repository.dart';
import '../locations/data/nearby_places_service.dart';
import '../locations/domain/location.dart';
import '../weather/application/weather_service.dart';
import '../weather/domain/weather_model.dart';
import '../challenges/presentation/daily_challenge_card.dart';
import '../challenges/presentation/streak_flame_badge.dart';
import '../planner/presentation/trip_home_card.dart';
import '../transit/data/transit_repository.dart';
import '../transit/presentation/home_transport_card.dart';
import 'ai_recommendation_card.dart';
import 'around_you_section.dart';
import 'home_discover_sections.dart';
import '../../core/ui/friendly_error.dart';
import '../explore/presentation/widgets/city_picker_modal.dart';

const _pagePadding = EdgeInsets.symmetric(horizontal: 20);

/// Set by the "Find places nearby" button so the next load re-fetches from
/// OpenStreetMap even if the cached fetch is still fresh.
bool _forceNextFetch = false;

/// Places around you. Shows what's already saved on the phone straight
/// away, then looks for new ones online and updates the list when that
/// finishes (so a slow or offline connection never keeps the screen empty).
final _nearbyLocationsProvider = StreamProvider.autoDispose<_NearbyLocations>((
  ref,
) async* {
  final repository = ref.watch(locationRepositoryProvider);
  final locationService = ref.watch(locationServiceProvider);
  final placesService = ref.watch(nearbyPlacesServiceProvider);
  final selectedCity = ref.watch(selectedCityProvider);

  // A position from the last few minutes is plenty for "near me", and
  // instant; waiting for a fresh fix could take 10 seconds.
  final located = await locationService.getCurrentLocation(acceptRecent: true);
  final current =
      selectedCity?.location ?? located ?? ServiceArea.defaultCenter;
  final hasLocation = located != null || selectedCity != null;

  _NearbyLocations result(
    List<ExploreLocation> all, {
    bool failed = false,
    bool updating = false,
  }) => _NearbyLocations(
    current: current,
    hasLocation: hasLocation,
    sorted: repository.sortedByDistance(all, current),
    fetchFailed: failed,
    updating: updating,
  );

  final force = _forceNextFetch;
  _forceNextFetch = false;

  // Where you are and the saved places first; the rest of Home needs no more
  // than that. "Updating" keeps "no places" off the screen until it's known.
  yield result(await repository.getAll(), updating: true);

  var failed = false;
  try {
    await placesService.ensureFresh(current, force: force);
  } catch (_) {
    failed = true;
  }
  yield result(await repository.getAll(), failed: failed);
});

class _NearbyLocations {
  const _NearbyLocations({
    required this.current,
    required this.hasLocation,
    required this.sorted,
    required this.fetchFailed,
    this.updating = false,
  });

  final LatLng current;

  /// Still looking for new places online (the list is what's saved so far).
  final bool updating;

  /// True when looking up nearby places online failed (e.g. offline).
  final bool fetchFailed;

  /// False when location is off/denied and [current] is only a fallback.
  final bool hasLocation;

  /// Every place, nearest first.
  final List<ExploreLocation> sorted;
}

/// The places around you: those found online and the app's own checked ones,
/// which are there without internet too. Nearest first.
final _placesAroundProvider = Provider.autoDispose<List<ExploreLocation>>((
  ref,
) {
  final nearby = ref.watch(_nearbyLocationsProvider).value;
  if (nearby == null) return const [];
  if (!nearby.hasLocation) return nearby.sorted;
  const distance = Distance();
  return withCurated(
    nearby.sorted,
    [
      for (final c in ref.watch(curatedPlacesProvider).value ?? const [])
        if (distance(
              nearby.current,
              LatLng(c.place.latitude, c.place.longitude),
            ) <=
            AroundYouSection.furthestKm * 1000)
          c,
    ],
    centre: nearby.current,
    km: double.infinity,
  );
});

/// "Chitkul": the town you're in or near, for the line under the greeting.
final _townProvider = Provider.autoDispose<String?>((ref) {
  final nearby = ref.watch(_nearbyLocationsProvider).value;
  if (nearby == null || !nearby.hasLocation) return null;
  return townNear(
    nearby.current,
    index: ref.watch(transitIndexProvider).value,
    curated: ref.watch(curatedPlacesProvider).value ?? const [],
    cities: ref.watch(allCitiesProvider).value ?? const [],
  );
});

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  Future<void> _turnOnLocation() async {
    await ref.read(locationServiceProvider).requestPermission();
    ref.invalidate(_nearbyLocationsProvider);
    ref.invalidate(currentWeatherProvider);
  }

  /// Re-runs the nearby search against OpenStreetMap right now.
  void _findPlacesNearby() {
    _forceNextFetch = true;
    ref.invalidate(_nearbyLocationsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final nearbyAsync = ref.watch(_nearbyLocationsProvider);
    final weather = ref.watch(currentWeatherProvider).value;
    final name = ref.watch(displayNameProvider);
    final selectedCity = ref.watch(selectedCityProvider);

    // Where the browsing rows measure from: you, or the city you picked.
    final nearby = nearbyAsync.value;
    final browseFrom = nearby != null && nearby.hasLocation
        ? nearby.current
        : null;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppTheme.forest,
          // The spinner stays until the new places have arrived.
          onRefresh: () async {
            ref.invalidate(currentWeatherProvider);
            ref.invalidate(_nearbyLocationsProvider);
            if (browseFrom != null) {
              ref.invalidate(cityRoadKmProvider(roughSpot(browseFrom)));
            }
            try {
              await ref.read(_nearbyLocationsProvider.future);
            } catch (_) {
              // The error card below says what went wrong.
            }
          },
          // Ordered by "what am I doing now?": search, your trip (or
          // planning one), everything the app does, the next ride, then
          // browsing.
          child: ListView(
            // Bouncy like the rest of the phone, and always pullable to
            // refresh even when the content is short.
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.only(top: 12, bottom: 32),
            children: [
              FadeSlideIn(
                child: Padding(
                  padding: _pagePadding,
                  child: _Header(
                    onPickCity: () => showCityPickerModal(context),
                    name: name,
                    weather: weather,
                    locating: nearbyAsync.isLoading,
                    hasLocation: nearbyAsync.value?.hasLocation ?? true,
                    selectedCityName: selectedCity?.name,
                    town: ref.watch(_townProvider),
                  ),
                ),
              ),
              // A running trip is resumed from the bar above the tabs.
              const SizedBox(height: 16),
              const FadeSlideIn(
                delay: Duration(milliseconds: 60),
                child: Padding(
                  padding: _pagePadding,
                  child: ExploreSearchBar(),
                ),
              ),
              const SizedBox(height: 20),
              // "Now": the trip that's on or coming up, else plan one.
              const FadeSlideIn(
                delay: Duration(milliseconds: 100),
                child: Padding(padding: _pagePadding, child: TripHomeCard()),
              ),
              const SizedBox(height: 28),
              const FadeSlideIn(
                delay: Duration(milliseconds: 110),
                child: HomeQuickActions(),
              ),
              const SizedBox(height: 28),
              // The next ride, what leaves next, and stands near you.
              FadeSlideIn(
                delay: const Duration(milliseconds: 110),
                child: Padding(
                  padding: _pagePadding,
                  child: HomeTransportCard(
                    here: browseFrom,
                    locating: nearbyAsync.isLoading,
                  ),
                ),
              ),
              // Daily challenges pay XP, so they go with it.
              if (FeatureFlags.xp) ...[
                const SizedBox(height: 12),
                const FadeSlideIn(
                  delay: Duration(milliseconds: 120),
                  child: Padding(
                    padding: _pagePadding,
                    child: DailyChallengeCard(),
                  ),
                ),
              ],
              const SizedBox(height: 28),
              FadeSlideIn(
                delay: const Duration(milliseconds: 140),
                child: nearbyAsync.hasError && !nearbyAsync.hasValue
                    ? Padding(
                        padding: _pagePadding,
                        child: EmptyStateCard(
                          icon: Icons.cloud_off_rounded,
                          title: 'Could not load nearby places',
                          message: friendlyError(nearbyAsync.error!),
                          actionLabel: 'Try again',
                          onAction: () =>
                              ref.invalidate(_nearbyLocationsProvider),
                        ),
                      )
                    : AroundYouSection(
                        current: nearbyAsync.value?.current,
                        hasLocation: nearbyAsync.value?.hasLocation ?? true,
                        places: ref.watch(_placesAroundProvider),
                        loading: nearbyAsync.isLoading && !nearbyAsync.hasValue,
                        fetchFailed: nearbyAsync.value?.fetchFailed ?? false,
                        updating:
                            (nearbyAsync.value?.updating ?? false) ||
                            nearbyAsync.isLoading,
                        onFindNearby: _findPlacesNearby,
                        onTurnOnLocation: _turnOnLocation,
                        selectedCityName: selectedCity?.name,
                      ),
              ),
              const SizedBox(height: 16),
              FadeSlideIn(
                delay: const Duration(milliseconds: 160),
                child: NearbyCitiesSection(
                  userLocation: nearbyAsync.value?.hasLocation == true
                      ? nearbyAsync.value?.current
                      : null,
                ),
              ),
              const SizedBox(height: 14),
              // Browsing: all from bundled data, so it shows offline too.
              WeekendGetawaysSection(from: browseFrom),
              SeasonalPicksSection(from: browseFrom),
              ExploreByVibeSection(from: browseFrom),
              if (nearbyAsync.value?.current case final here?) ...[
                TasteNearbySection(from: here),
                SeasonHeadsUpSection(from: here),
              ],
              // Hidden unless a Gemini key is set up.
              if (nearbyAsync.hasValue)
                Padding(
                  padding: _pagePadding,
                  child: AiRecommendationCard(
                    nearbyLocations: ref
                        .watch(_placesAroundProvider)
                        .take(12)
                        .toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.onPickCity,
    required this.name,
    required this.weather,
    required this.locating,
    required this.hasLocation,
    this.selectedCityName,
    this.town,
  });

  final String? selectedCityName;

  /// The town you're in or near, when the app knows it.
  final String? town;

  /// Opens the city picker (the location line is a button).
  final VoidCallback onPickCity;

  final String? name;
  final WeatherData? weather;
  final bool locating;
  final bool hasLocation;

  String get _greeting {
    final hour = DateTime.now().hour;
    final part = hour < 12
        ? 'morning'
        : hour < 17
        ? 'afternoon'
        : 'evening';
    return name == null ? 'Good $part' : 'Good $part, $name';
  }

  String get _locationLine {
    if (locating) return 'Finding you…';
    if (selectedCityName != null) return selectedCityName!;
    if (!hasLocation) return 'Choose a city';
    final temp = weather == null ? '' : ' · ${weather!.temperature.round()}°C';
    return '${town == null ? 'Near you' : 'Near $town'}$temp';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // You: the Me tab, as people expect of their own picture.
        Semantics(
          button: true,
          label: 'Me',
          excludeSemantics: true,
          child: InkWell(
            onTap: () => context.go('/passport'),
            customBorder: const CircleBorder(),
            child: AppAvatar(initial: name ?? 'T', size: 48),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _greeting,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              // The location is a button: tap to explore another city.
              Semantics(
                button: true,
                label: 'Location: $_locationLine. Change city',
                excludeSemantics: true,
                child: InkWell(
                  onTap: onPickCity,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 32),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.location_on_rounded,
                          size: 16,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _locationLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: AppTheme.inkMuted),
                          ),
                        ),
                        const Icon(
                          Icons.expand_more_rounded,
                          size: 18,
                          color: AppTheme.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        const StreakFlameBadge(),
        const SizedBox(width: 4),
        // One button to everything the app does, each with a line on what
        // it's for (it was a menu of three things).
        RoundIconButton(
          icon: Icons.apps_rounded,
          tooltip: 'Everything in Tabi',
          onPressed: () => context.push('/features'),
        ),
      ],
    );
  }
}
