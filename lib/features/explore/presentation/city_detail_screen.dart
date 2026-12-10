import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/media_shell.dart'
    show mediaOnColor, mediaOnColorMuted, mediaScrim, mediaScrimClear;
import '../../../core/theme/components.dart';
import '../../locations/data/location_repository.dart';
import '../../locations/data/nearby_places_service.dart';
import '../../locations/data/place_photos_service.dart';
import '../../locations/domain/location.dart';
import '../../locations/presentation/place_sheet.dart';
import '../../locations/presentation/place_style.dart';
import '../../food/presentation/signature_dishes_section.dart';
import '../../map/map_focus.dart';
import '../../offline/presentation/offline_pack_card.dart';
import '../../tours/presentation/city_tours_section.dart';
import '../../weather/application/weather_service.dart';
import '../../weather/presentation/weather_advisory_banner.dart';
import '../data/city_repository.dart';
import '../data/curated_places_repository.dart';
import '../domain/city.dart';
import '../domain/curated_places.dart';
import '../../planner/domain/left_out_places.dart';
import '../../places/domain/verified_place.dart';
import '../../places/data/place_catalog_repository.dart';
import '../../planner/domain/safety_tips.dart';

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

  /// Places within [CityDetailScreen.radiusKm] of the centre, nearest
  /// first: the saved ones and the app's hand-checked ones.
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
    setState(() => _cityPlaces = nearby);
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
            SliverAppBar(
              expandedHeight: 240,
              pinned: true,
              leading: _OverPhotoButton(
                icon: Icons.arrow_back,
                tooltip: 'Back',
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/explore'),
              ),
              actions: [
                _OverPhotoButton(
                  icon: Icons.map_outlined,
                  tooltip: 'Explore on Map',
                  onPressed: () {
                    ref
                        .read(mapFocusProvider.notifier)
                        .focus(MapFocus(LatLng(city.latitude, city.longitude)));
                    context.go('/map');
                  },
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  city.name,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: mediaOnColor,
                    shadows: const [Shadow(color: mediaScrim, blurRadius: 6)],
                  ),
                ),
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (headerPhoto != null)
                      Image.network(
                        headerPhoto,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            const _HeaderPlaceholder(),
                      )
                    else
                      const _HeaderPlaceholder(),
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [mediaScrimClear, mediaScrim],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Wraps on small phones with large text.
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (city.state.isNotEmpty)
                          MetaPill.onLight(label: city.state),
                        MetaPill.onLight(
                          label: prettyCityCategory(city.category),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      city.blurb.isNotEmpty
                          ? city.blurb
                          : 'Places to see within '
                                '${widget.radiusKm.round()} km of '
                                '${city.name}, with photos.',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 18),
                    // Plan a Trip Button (Task 9)
                    Row(
                      children: [
                        Expanded(
                          child: AppButton(
                            icon: Icons.auto_awesome,
                            label: 'Plan a trip to ${city.name}',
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
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const Icon(Icons.shield_outlined),
                          tooltip: 'Safety & local etiquette',
                          onPressed: () => showSafetyTipsModal(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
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
                    Semantics(
                      header: true,
                      child: Text(
                        'Places to explore (${filtered.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (fitLine(
                          _cityPlaces,
                          catalog: ref.watch(placeCatalogProvider).value,
                        )
                        case final line?) ...[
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
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 72,
                height: 72,
                child: _PlaceThumb(
                  place: place,
                  placeholder: _gradientPlaceholder(place),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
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
                      MetaPill.onLight(label: place.category.shortLabel),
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
    return Column(
      children: [
        Icon(
          Icons.explore_off_outlined,
          size: 48,
          color: AppColors.of(context).textSecondary,
        ),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.of(context).textSecondary),
        ),
        const SizedBox(height: 8),
        AppButton.secondary(label: actionLabel, onPressed: onAction),
      ],
    );
  }

  Widget _gradientPlaceholder(ExploreLocation place) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: place.category.gradient,
        ),
      ),
      child: Center(
        child: Text(
          place.category.shortLabel,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onPrimary),
        ),
      ),
    );
  }
}

/// "hill_station" -> "Hill station", for the city's kind.
String prettyCityCategory(String raw) {
  final words = raw.replaceAll('_', ' ').trim().toLowerCase();
  if (words.isEmpty) return words;
  return words[0].toUpperCase() + words.substring(1);
}

/// A round button over the city photo: a dark disc so the icon reads on any
/// picture, a 48 px target and a label for screen readers.
class _OverPhotoButton extends StatelessWidget {
  const _OverPhotoButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: const BoxDecoration(
          color: mediaScrim,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: mediaOnColor, size: 20),
      ),
    );
  }
}

/// The big photo's stand-in when there is none.
class _HeaderPlaceholder extends StatelessWidget {
  const _HeaderPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.sage,
      child: const Center(
        child: Icon(Icons.location_city, size: 48, color: mediaOnColorMuted),
      ),
    );
  }
}

/// A place's photo for its card: its own, else one found on Wikimedia (and
/// kept on the saved place, so it's there next time), else [placeholder].
class _PlaceThumb extends ConsumerWidget {
  const _PlaceThumb({required this.place, required this.placeholder});

  final ExploreLocation place;
  final Widget placeholder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = placeThumbUrl(ref, place);
    if (url == null) return placeholder;
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => placeholder,
    );
  }
}

/// [place]'s own photo, or one looked up for it (null while looking or when
/// there is none). A photo found for a saved place is stored with it.
String? placeThumbUrl(WidgetRef ref, ExploreLocation place) {
  final own = place.imageUrl;
  if (own != null && own.isNotEmpty) return own;
  final key = place.photosKey;
  ref.listen(placeThumbProvider(key), (_, next) {
    final found = next.value;
    if (found != null && !isCuratedId(place.id)) {
      ref
          .read(locationRepositoryProvider)
          .setImageUrlIfMissing(place.id, found)
          .catchError((Object _) {});
    }
  });
  return ref.watch(placeThumbProvider(key)).value;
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
    final shown = [
      for (final p in picked)
        if (placeThumbUrl(ref, p) case final url?) (place: p, url: url),
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Photos',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 132,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final s in shown) _SubPlacePhoto(place: s.place, url: s.url),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubPlacePhoto extends StatelessWidget {
  const _SubPlacePhoto({required this.place, required this.url});

  final ExploreLocation place;
  final String url;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        button: true,
        label: 'Photo of ${place.name}',
        child: GestureDetector(
          onTap: () => showPlaceSheet(context, place: place),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 112,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    url,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        Container(color: AppTheme.sage),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.center,
                        end: Alignment.bottomCenter,
                        colors: [mediaScrimClear, mediaScrim],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 6,
                    child: Text(
                      place.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: mediaOnColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "21 places here · about 9–12 fit comfortably in 3 days · all of them
/// need about 6 days", for a plan of [days] (the planner's default). Null
/// with fewer than 4 places (they all fit).
String? fitLine(
  List<ExploreLocation> places, {
  int days = 3,
  PlaceCatalog? catalog,
}) {
  if (places.length < 4) return null;
  final fit = placesThatFit(places, days, catalog: catalog);
  if (fit.allDays <= days) {
    return '${places.length} places here · all of them fit in about '
        '${fit.allDays} ${fit.allDays == 1 ? 'day' : 'days'}';
  }
  final range = fit.low == fit.high ? '${fit.low}' : '${fit.low}–${fit.high}';
  return '${places.length} places here · about $range fit comfortably in '
      '$days days · all of them need about ${fit.allDays} days';
}
