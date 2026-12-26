import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../locations/data/location_repository.dart';
import '../../locations/data/nearby_places_service.dart';
import '../../locations/data/place_photos_service.dart';
import '../../locations/domain/location.dart';
import '../../locations/presentation/place_sheet.dart';
import '../../locations/presentation/place_style.dart';
import '../../locations/presentation/place_thumb.dart';
import '../../food/presentation/signature_dishes_section.dart';
import '../../map/map_focus.dart';
import '../../offline/presentation/offline_pack_card.dart';
import '../../tours/presentation/city_tours_section.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../weather/application/weather_service.dart';
import '../../weather/presentation/weather_advisory_banner.dart';
import '../data/city_repository.dart';
import '../data/curated_places_repository.dart';
import '../domain/city.dart';
import '../domain/curated_places.dart';
import '../domain/place_order.dart';
import '../../planner/domain/left_out_places.dart';
import '../../planner/domain/safety_tips.dart';
import 'city_vibes.dart';

/// A city's page, or an area's: the same page for a village, town, valley
/// or district found by search ([CityDetailScreen.area]). Lists the places
/// within [radiusKm], the app's hand-checked ones included, each with a
/// photo where one can be found, and a strip of their photos.
class CityDetailScreen extends ConsumerStatefulWidget {
  const CityDetailScreen({super.key, required this.cityId})
    : area = null,
      radiusKm = 35;

  /// An area that isn't in the city catalog. Null when its link was broken.
  const CityDetailScreen.area({
    super.key,
    required this.area,
    required this.radiusKm,
  }) : cityId = '';

  final String cityId;
  final City? area;

  /// How far from the centre the page lists places.
  final double radiusKm;

  bool get isArea => cityId.isEmpty;

  @override
  ConsumerState<CityDetailScreen> createState() => _CityDetailScreenState();
}

class _CityDetailScreenState extends ConsumerState<CityDetailScreen> {
  LocationCategory? _selectedCategory;

  /// The user chose to see places the weather advisory hides.
  bool _showAllWeather = false;

  /// Reading the city itself (a moment, from the phone).
  bool _isLoading = true;

  /// Still looking for new places online. The page is already showing the
  /// city and whatever places are saved.
  bool _updating = false;

  /// The online lookup failed (offline): saved places are all there is.
  bool _fetchFailed = false;

  /// Why the city couldn't be shown, with whether trying again can help.
  ({String message, bool canRetry})? _error;
  City? _city;
  List<ExploreLocation> _cityPlaces = [];

  @override
  void initState() {
    super.initState();
    _loadCity();
  }

  /// Shows the city and its saved places straight away, then looks for new
  /// places online and adds them when that finishes.
  Future<void> _loadCity({bool force = false}) async {
    setState(() {
      _isLoading = _city == null;
      _error = null;
    });
    try {
      final city =
          _city ??
          (widget.isArea
              ? widget.area
              : await ref
                    .read(cityRepositoryProvider)
                    .getCityById(widget.cityId));
      if (!mounted) return;
      if (city == null) {
        setState(() {
          _isLoading = false;
          _error = (
            message: widget.isArea
                ? 'We couldn\'t find that place.'
                : 'We couldn\'t find that city. It may have been removed.',
            canRetry: false,
          );
        });
        return;
      }
      setState(() {
        _city = city;
        _isLoading = false;
        _updating = true;
        _fetchFailed = false;
      });
      await _filterPlaces(); // saved places first

      var failed = false;
      try {
        await ref
            .read(nearbyPlacesServiceProvider)
            .ensureFresh(city.location, force: force);
      } catch (_) {
        failed = true; // fall back to what's saved
      }
      await _filterPlaces();
      if (mounted) {
        setState(() {
          _updating = false;
          _fetchFailed = failed;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _updating = false;
        if (_city == null) {
          _error = (
            message: 'Couldn\'t open this city. Please try again.',
            canRetry: true,
          );
        }
      });
    }
  }

  /// Places within [CityDetailScreen.radiusKm] of the centre, the saved ones
  /// and the app's hand-checked ones, the best known first.
  Future<void> _filterPlaces() async {
    final city = _city;
    if (city == null) return;
    final all = await ref.read(locationRepositoryProvider).getAll();
    var curated = const <CuratedPlace>[];
    try {
      curated = await ref.read(curatedPlacesProvider.future);
    } catch (_) {}
    final nearby = withCurated(
      all,
      curated,
      centre: city.location,
      km: widget.radiusKm,
    );
    if (!mounted) return;
    setState(() => _cityPlaces = bestFirst(nearby));
  }

  /// The page's big photo: the city's own, else the first place with one,
  /// else a photo taken near the centre.
  String? _headerPhoto(City city) {
    if (city.imageUrl.isNotEmpty) return city.imageUrl;
    for (final p in _cityPlaces) {
      final url = p.imageUrl;
      if (url != null && url.isNotEmpty) return url;
    }
    return ref
        .watch(
          placePhotosProvider((
            id: city.id,
            name: city.name,
            // Photos named after the place itself ("Kalpa ... .jpg").
            city: city.name,
            lat: city.latitude,
            lng: city.longitude,
          )),
        )
        .value
        ?.firstOrNull
        ?.thumbUrl;
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _city == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final error = _error;
    if (error != null || _city == null) {
      return Scaffold(
        appBar: AppBar(),
        body: GateCard(
          icon: Icons.location_city_outlined,
          title: error?.canRetry == true
              ? 'Couldn\'t open this ${widget.isArea ? 'place' : 'city'}'
              : '${widget.isArea ? 'Place' : 'City'} not found',
          message:
              error?.message ??
              'We couldn\'t find that ${widget.isArea ? 'place' : 'city'}.',
          actionLabel: error?.canRetry == true
              ? 'Try again'
              : 'Back to Explore',
          onAction: error?.canRetry == true
              ? _loadCity
              : () => context.canPop() ? context.pop() : context.go('/explore'),
        ),
      );
    }

    final city = _city!;
    final headerPhoto = _headerPhoto(city);
    final seasonNote = ref
        .watch(travelAreasProvider)
        .value
        ?.seasonNote(city.location, DateTime.now());
    // The city's own weather, not the user's: they may be far away.
    final advisory = ref
        .watch(
          weatherAdvisoryProvider(weatherKey(city.latitude, city.longitude)),
        )
        .value;
    final ofCategory = _selectedCategory == null
        ? _cityPlaces
        : _cityPlaces.where((p) => p.category == _selectedCategory).toList();
    final filtered = advisory == null || _showAllWeather
        ? ofCategory
        : ofCategory.where((p) => advisory.suits(p.category)).toList();

    return Scaffold(
      body: RefreshIndicator(
        // Pull down to look for places again.
        onRefresh: () => _loadCity(force: true),
        edgeOffset: 80,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            PhotoSliverBar(
              title: city.name,
              line: [
                if (city.state.isNotEmpty) city.state,
                prettyCityCategory(city.category),
              ].join(' · '),
              photoUrl: headerPhoto,
              credit: headerPhoto == city.imageUrl ? city.photoBy : null,
              label: seasonNote == null
                  ? null
                  : PhotoLabel(
                      seasonNote,
                      icon: Icons.warning_amber_rounded,
                      warning: true,
                    ),
              leading: PhotoIconButton(
                icon: Icons.arrow_back,
                tooltip: 'Back',
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/explore'),
              ),
              actions: [
                PhotoIconButton(
                  icon: Icons.map_outlined,
                  tooltip: 'Explore on Map',
                  onPressed: () => _openMap(city),
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      city.blurb.isNotEmpty
                          ? city.blurb
                          : 'Places to see within '
                                '${widget.radiusKm.round()} km of '
                                '${city.name}, with photos.',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 18),
                    AppButton(
                      icon: Icons.auto_awesome,
                      label: 'Plan a trip to ${city.name}',
                      expand: true,
                      onPressed: () {
                        // The planner gets the city from the link.
                        context.push(
                          Uri(
                            path: '/trip-planner',
                            queryParameters: {
                              'destination': city.name,
                              if (!widget.isArea) 'cityId': city.id,
                            },
                          ).toString(),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    FeatureActions(
                      actions: [
                        (
                          icon: Icons.directions_bus_outlined,
                          label: 'How to get there',
                          feature: FeatureTint.travel,
                          onTap: () => context.push(
                            Uri(
                              path: '/getting-around',
                              queryParameters: {'place': city.name},
                            ).toString(),
                          ),
                        ),
                        (
                          icon: Icons.map_outlined,
                          label: 'See on the map',
                          feature: FeatureTint.map,
                          onTap: () => _openMap(city),
                        ),
                        (
                          icon: Icons.shield_outlined,
                          label: 'Safety and customs',
                          feature: FeatureTint.safety,
                          onTap: () => showSafetyTipsModal(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _SubPlacePhotos(places: _cityPlaces),
                    // Dishes and tours are kept per catalog city.
                    if (!widget.isArea) ...[
                      SignatureDishesSection(
                        cityId: city.id,
                        cityName: city.name,
                      ),
                      CityToursSection(cityId: city.id),
                    ],
                    OfflinePackCard(
                      cityId: city.id,
                      cityName: city.name,
                      center: LatLng(city.latitude, city.longitude),
                    ),
                    SectionHeader(
                      title: 'Places to explore (${filtered.length})',
                      padding: EdgeInsets.zero,
                    ),
                    if (fitLine(_cityPlaces) case final line?) ...[
                      const SizedBox(height: 4),
                      Text(
                        line,
                        key: const ValueKey('places-fit'),
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(
                              color: AppColors.of(context).textSecondary,
                            ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _buildCategoryChips(),
                    if (advisory != null) ...[
                      const SizedBox(height: 12),
                      WeatherAdvisoryBanner(
                        advisory: advisory,
                        hiddenCount: ofCategory.length - filtered.length,
                        showingAll: _showAllWeather,
                        onToggle: () =>
                            setState(() => _showAllWeather = !_showAllWeather),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (filtered.isEmpty && _updating)
              // Still looking: not "nothing here" yet.
              const SliverToBoxAdapter(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(),
                  ),
                ),
              )
            else if (filtered.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  child: _emptyState(
                    nothingSaved: _cityPlaces.isEmpty,
                    hiddenByWeather:
                        advisory != null &&
                        !_showAllWeather &&
                        ofCategory.isNotEmpty,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final place = filtered[index];
                    return _buildPlaceCard(place);
                  }, childCount: filtered.length),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 48)),
          ],
        ),
      ),
    );
  }

  void _openMap(City city) {
    ref.read(mapFocusProvider.notifier).focus(MapFocus(city.location));
    context.push('/map');
  }

  Widget _buildCategoryChips() {
    final categories = [
      null,
      LocationCategory.heritage,
      LocationCategory.nature,
      LocationCategory.viewpoint,
      LocationCategory.lake,
      LocationCategory.hiddenGem,
      LocationCategory.photography,
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: categories.map((cat) {
          final isSelected = _selectedCategory == cat;
          final label = cat == null ? 'All places' : cat.label;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: Text(label),
              selected: isSelected,
              onSelected: (_) {
                setState(() => _selectedCategory = isSelected ? null : cat);
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPlaceCard(ExploreLocation place) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SoftCard(
        padding: const EdgeInsets.all(12),
        onTap: () => showPlaceSheet(context, place: place),
        child: Row(
          children: [
            PlaceThumb(place: place, size: 84),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    place.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.of(context).textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (isCuratedId(place.id))
                        const MetaPill.onLight(label: '✓ Verified'),
                      MetaPill.onLight(label: place.kindLabel),
                      if (FeatureFlags.xp)
                        Tag(
                          '+${place.xpReward} XP',
                          icon: Icons.bolt_rounded,
                          tone: TagTone.reward,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState({
    required bool nothingSaved,
    required bool hiddenByWeather,
  }) {
    final String message;
    String? actionLabel;
    VoidCallback? onAction;
    if (hiddenByWeather) {
      message = 'The weather hides these places. Show all to see them.';
      actionLabel = 'Show all';
      onAction = () => setState(() => _showAllWeather = true);
    } else if (nothingSaved) {
      message = _fetchFailed
          ? 'Couldn\'t look up places here. Check your connection and try '
                'again.'
          : 'No places found around ${_city!.name} yet.';
      actionLabel = 'Try again';
      onAction = () => _loadCity(force: true);
    } else {
      message =
          'No ${_selectedCategory?.label.toLowerCase() ?? ''} places '
          'here yet. Try another kind.';
      actionLabel = 'Show all places';
      onAction = () => setState(() => _selectedCategory = null);
    }
    return EmptyStateCard(
      icon: hiddenByWeather
          ? Icons.umbrella_outlined
          : Icons.explore_off_outlined,
      feature: FeatureTint.explore,
      title: hiddenByWeather ? 'Better on another day' : 'Nothing here yet',
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }
}

/// A strip of the sub-places' photos, each opening its place. Places whose
/// photo is still being looked up or can't be found don't show, and with no
/// photo at all the strip doesn't either.
class _SubPlacePhotos extends ConsumerWidget {
  const _SubPlacePhotos({required this.places});

  final List<ExploreLocation> places;

  /// How many places the strip asks photos for.
  static const _max = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Places that already have a photo first.
    final picked = [
      ...places.where((p) => p.imageUrl?.isNotEmpty ?? false),
      ...places.where((p) => !(p.imageUrl?.isNotEmpty ?? false)),
    ].take(_max);
    // Neighbours can be found the same photo: once is enough.
    final urls = <String>{};
    final shown = [
      for (final p in picked)
        if (placeThumbUrl(ref, p) case final url? when urls.add(url))
          (place: p, url: url),
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Photos',
            subtitle: 'Tap one to see the place',
            padding: EdgeInsets.only(bottom: 10),
          ),
          SizedBox(
            height: 168,
            child: ListView(
              scrollDirection: Axis.horizontal,
              // Cards slide off the edge of the screen, not of the page.
              clipBehavior: Clip.none,
              children: [
                for (final s in shown)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: PhotoCard(
                      title: s.place.name,
                      photoUrl: s.url,
                      width: 140,
                      onTap: () => showPlaceSheet(context, place: s.place),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "21 places here · about 6–9 fit in 3 days · all of them need about 7
/// days", for a plan of [days] (the planner's default). Null with fewer
/// than 4 places (they all fit).
String? fitLine(List<ExploreLocation> places, {int days = 3}) {
  if (places.length < 4) return null;
  final fit = placesThatFit(places, days);
  final range = fit.low == fit.high ? '${fit.low}' : '${fit.low}–${fit.high}';
  final line = '${places.length} places here · about $range fit in $days days';
  return fit.allDays <= days
      ? line
      : '$line · all of them need about ${fit.allDays} days';
}
