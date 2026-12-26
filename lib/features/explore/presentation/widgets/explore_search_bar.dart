import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_components.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/components.dart';
import '../../../../core/theme/scenery.dart';
import '../../../../core/ui/cached_photo.dart';
import '../../../../core/utils/distance_text.dart';
import '../../../locations/domain/location.dart';
import '../../../locations/presentation/place_sheet.dart';
import '../../application/search_session.dart';
import '../../data/city_repository.dart';
import '../../data/place_search_service.dart';
import '../../data/recent_searches.dart';
import '../../domain/area.dart';
import '../../domain/city.dart';
import '../../domain/curated_places.dart';
import '../../domain/search_ranking.dart';
import '../../domain/search_result.dart';
import 'nearby_cities_section.dart';

class ExploreSearchBar extends ConsumerWidget {
  const ExploreSearchBar({super.key});

  /// Search is a page of its own: a place, city or plan opened from it sits
  /// on top, so Back comes back to the same search.
  void _openSearch(BuildContext context) => context.push('/search');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: 'Search places and cities in India',
      excludeSemantics: true,
      onTap: () => _openSearch(context),
      child: SoftCard(
        radius: AppRadius.xl,
        padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
        onTap: () => _openSearch(context),
        child: Row(
          children: [
            const Icon(Icons.search_rounded, color: AppTheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Where do you want to go?',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyLarge?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Search page: the search box and results, full screen. Results open
/// on top of it (pushed), so Back from a place, a city page, the planner or
/// a new plan lands here again with the same query and results.
class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: SafeArea(
        top: false,
        child: SearchSheet(
          fullPage: true,
          onSelectResult: (result) => openSearchResult(context, result),
          onPlanTrip: (result) => openPlannerFor(context, result),
        ),
      ),
    );
  }
}

/// The planner for [result], on top of the page it was opened from.
void openPlannerFor(BuildContext context, SearchResult result) {
  context.push(
    Uri(
      path: '/trip-planner',
      queryParameters: {
        'destination': result.title,
        if (result.city != null) 'cityId': result.city!.id,
      },
    ).toString(),
  );
}

/// A city opens its page, and so does any other area (a village, town,
/// valley or district): its places, with photos. A single place opens its
/// details (photos, how far, Start a trip), rather than starting a trip
/// straight away.
void openSearchResult(BuildContext context, SearchResult result) {
  if (result.isCity && result.city != null) {
    context.push('/city/${result.city!.id}');
  } else if (result.isArea) {
    context.push(
      areaLocation(
        name: result.title,
        at: result.location,
        radiusKm: result.areaKm!,
        state: result.state,
        kind: result.kind,
      ),
    );
  } else {
    showPlaceSheet(
      context,
      place: result.toExploreLocation(),
      distanceKm: result.distanceKm,
    );
  }
}

/// Kinds of place to search for with one tap.
const _kinds = [
  ('Temple', Icons.temple_hindu_outlined),
  ('Fort', Icons.fort_outlined),
  ('Lake', Icons.water_outlined),
  ('Waterfall', Icons.water_drop_outlined),
  ('Viewpoint', Icons.landscape_outlined),
  ('Beach', Icons.beach_access_outlined),
  ('Museum', Icons.museum_outlined),
];

/// Destinations suggested before the user types, by catalog name.
const _popularDestinations = [
  'Varanasi',
  'North Goa',
  'Jaipur',
  'Manali',
  'Rishikesh',
  'Udaipur',
  'Leh',
  'Munnar',
  'Agra',
  'Darjeeling & Kalimpong',
  'Amritsar',
  'Hampi',
];

class SearchSheet extends ConsumerStatefulWidget {
  const SearchSheet({
    super.key,
    required this.onSelectResult,
    required this.onPlanTrip,
    this.fullPage = false,
  });

  final ValueChanged<SearchResult> onSelectResult;
  final ValueChanged<SearchResult> onPlanTrip;

  /// On the Search page (no sheet handle or rounded top).
  final bool fullPage;

  @override
  ConsumerState<SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends ConsumerState<SearchSheet> {
  final TextEditingController _ctrl = TextEditingController();
  Timer? _debounce;

  /// Bumped on every new query, so a slow answer for an older query can't
  /// replace the results for what's typed now.
  int _generation = 0;

  List<SearchResult> _local = const [];
  List<SearchResult> _online = const [];
  bool _onlineLoading = false;
  bool _onlineUnavailable = false;
  bool _searchedEverywhere = false;

  List<SearchResult> _recent = const [];
  List<City> _popular = const [];
  LatLng? _near;

  /// Pause after typing before searching online.
  static const _onlineDelay = Duration(milliseconds: 350);

  late final SearchSessionNotifier _session;

  @override
  void initState() {
    super.initState();
    // The last search comes back as it was: query, results and notes.
    _session = ref.read(searchSessionProvider.notifier);
    final last = ref.read(searchSessionProvider);
    if (last.query.isNotEmpty) {
      _ctrl.text = last.query;
      _local = last.local;
      _online = last.online;
      _onlineUnavailable = last.onlineUnavailable;
      _searchedEverywhere = last.searchedEverywhere;
    }
    _ctrl.addListener(_onChanged);
    _loadStart();
  }

  /// Keeps what's shown, for when Search is opened again.
  void _remember() => _session.remember(
    SearchSession(
      query: _query,
      local: _local,
      online: _online,
      onlineUnavailable: _onlineUnavailable,
      searchedEverywhere: _searchedEverywhere,
    ),
  );

  Future<void> _loadStart() async {
    final recent = await ref.read(recentSearchesProvider).load();
    final cities = await ref.read(cityRepositoryProvider).getCities();
    final byName = {for (final c in cities) c.name: c};
    if (!mounted) return;
    setState(() {
      _recent = recent;
      _popular = [for (final n in _popularDestinations) ?byName[n]];
    });
    // Best effort and never blocking: results get distances once known.
    try {
      final here = await ref
          .read(locationServiceProvider)
          .getCurrentLocation(acceptRecent: true)
          .timeout(const Duration(seconds: 5));
      if (!mounted || here == null) return;
      setState(() {
        _near = here;
        _local = [for (final r in _local) r.withDistanceFrom(here)];
        _online = [for (final r in _online) r.withDistanceFrom(here)];
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  String get _query => _ctrl.text.trim();

  void _onChanged() {
    _debounce?.cancel();
    final q = _query;
    final generation = ++_generation;
    if (q.isEmpty) {
      setState(() {
        _local = const [];
        _online = const [];
        _onlineLoading = false;
        _onlineUnavailable = false;
        _searchedEverywhere = false;
      });
      _session.clear();
      return;
    }
    setState(() => _searchedEverywhere = false);

    // On the phone: instant.
    ref.read(placeSearchServiceProvider).searchLocal(q, near: _near).then((r) {
      if (mounted && generation == _generation) {
        setState(() => _local = r);
        _remember();
      }
    });

    // Online: after a short pause in typing.
    if (q.length < 2) {
      setState(() {
        _online = const [];
        _onlineLoading = false;
      });
      return;
    }
    setState(() => _onlineLoading = true);
    _debounce = Timer(_onlineDelay, () => _searchOnline(q, generation));
  }

  Future<void> _searchOnline(String q, int generation) async {
    final service = ref.read(placeSearchServiceProvider);
    try {
      final results = await service.searchOnline(q, near: _near);
      if (!mounted || generation != _generation) return;
      setState(() {
        _online = results;
        _onlineLoading = false;
        _onlineUnavailable = false;
      });
    } on SearchUnavailableException {
      if (!mounted || generation != _generation) return;
      setState(() {
        _online = const [];
        _onlineLoading = false;
        _onlineUnavailable = true;
      });
    }
    _remember();
  }

  /// The keyboard's search key: search online now, and if that finds
  /// nothing, try the other search service too.
  Future<void> _submit() async {
    final q = _query;
    if (q.isEmpty) return;
    _debounce?.cancel();
    final generation = _generation;
    setState(() => _onlineLoading = true);
    await _searchOnline(q, generation);
    if (!mounted || generation != _generation) return;
    if (_merged.isEmpty || _online.isEmpty) await _searchEverywhere();
  }

  Future<void> _searchEverywhere() async {
    final q = _query;
    final generation = _generation;
    setState(() {
      _onlineLoading = true;
      _searchedEverywhere = true;
    });
    try {
      final more = await ref
          .read(placeSearchServiceProvider)
          .searchNominatim(q, near: _near);
      if (!mounted || generation != _generation) return;
      setState(() {
        _online = PlaceSearchService.mergeResults(_online, more);
        _onlineLoading = false;
        _onlineUnavailable = false;
      });
    } on SearchUnavailableException {
      if (!mounted || generation != _generation) return;
      setState(() {
        _onlineLoading = false;
        _onlineUnavailable = true;
      });
    }
    _remember();
  }

  List<SearchResult> get _merged =>
      PlaceSearchService.mergeResults(_local, _online);

  Future<void> _select(SearchResult result) async {
    unawaited(ref.read(recentSearchesProvider).add(result));
    _remember();
    widget.onSelectResult(result);
  }

  Future<void> _removeRecent(SearchResult result) async {
    final updated = await ref.read(recentSearchesProvider).remove(result);
    if (mounted) setState(() => _recent = updated);
  }

  Future<void> _clearRecent() async {
    await ref.read(recentSearchesProvider).clear();
    if (mounted) setState(() => _recent = const []);
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.fullPage;
    // Material (not a decorated box), so result rows show their tap ripple.
    return SizedBox(
      height: page ? null : MediaQuery.of(context).size.height * 0.88,
      child: Material(
        color: page
            ? Theme.of(context).scaffoldBackgroundColor
            : AppColors.of(context).surface,
        borderRadius: page
            ? null
            : const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        clipBehavior: page ? Clip.none : Clip.antiAlias,
        child: Column(
          children: [
            if (!page) ...[
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.of(context).border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
            Padding(
              padding: EdgeInsets.fromLTRB(20, page ? 8 : 16, 20, 8),
              child: TextField(
                controller: _ctrl,
                // Coming back to a search keeps the keyboard down.
                autofocus: _ctrl.text.isEmpty,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  hintText: 'City, temple, fort, lake, address…',
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  suffixIcon: _ctrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          tooltip: 'Clear',
                          onPressed: _ctrl.clear,
                        )
                      : null,
                ),
              ),
            ),
            // A thin bar while online results are coming.
            SizedBox(
              height: 2,
              child: _onlineLoading && _query.isNotEmpty
                  ? const LinearProgressIndicator(minHeight: 2)
                  : null,
            ),
            Expanded(child: _query.isEmpty ? _buildStart() : _buildResults()),
          ],
        ),
      ),
    );
  }

  /// Before typing: what was searched last, ideas to tap, and well-known
  /// places by their pictures.
  Widget _buildStart() {
    final near = _near != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (_recent.isNotEmpty) ...[
          SectionHeader(
            title: 'Recent',
            actionLabel: 'Clear all',
            onAction: _clearRecent,
            padding: const EdgeInsets.only(top: 4, bottom: 8),
          ),
          AppListGroup(
            children: [
              for (final r in _recent)
                AppListTile(
                  leading: _ResultPicture(result: r, recent: true),
                  title: r.title,
                  subtitle: r.subtitle,
                  subtitleLines: 1,
                  trailing: IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    tooltip: 'Remove from recent',
                    onPressed: () => _removeRecent(r),
                  ),
                  onTap: () => _select(r.withDistanceFrom(_near)),
                ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        SectionHeader(
          title: near ? 'Find near you' : 'Find by kind',
          padding: const EdgeInsets.only(top: 4, bottom: 10),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (word, icon) in _kinds)
              ActionChip(
                avatar: Icon(icon, size: 18),
                label: Text(word),
                onPressed: () {
                  _ctrl.text = word.toLowerCase();
                  FocusScope.of(context).unfocus();
                },
              ),
          ],
        ),
        if (_popular.isNotEmpty) ...[
          const SectionHeader(
            title: 'Popular destinations',
            padding: EdgeInsets.only(top: 24, bottom: 12),
          ),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisExtent: 128,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemCount: _popular.length,
            itemBuilder: (context, i) => CityPhotoCard(
              city: _popular[i],
              onTap: () => _select(_cityResult(_popular[i])),
            ),
          ),
        ],
      ],
    );
  }

  SearchResult _cityResult(City c) => SearchResult(
    title: c.name,
    subtitle: c.state,
    location: c.location,
    type: SearchResultType.city,
    city: c,
    kind: 'City',
    state: c.state,
  );

  Widget _buildResults() {
    final results = _merged;
    final waiting = _onlineLoading && results.isEmpty;

    if (results.isEmpty && !waiting) {
      final canLookFurther = !_searchedEverywhere && _query.length >= 3;
      return ListView(
        padding: AppSpacing.page,
        children: [
          EmptyStateCard(
            icon: Icons.travel_explore_rounded,
            feature: FeatureTint.explore,
            title: 'No matches for "$_query"',
            message: _onlineUnavailable
                ? 'You seem to be offline, so only cities and places saved on '
                      'this phone were searched.'
                : 'Check the spelling, or try a nearby city or a shorter name.',
            actionLabel: canLookFurther ? 'Search everywhere' : null,
            onAction: canLookFurther ? _searchEverywhere : null,
          ),
        ],
      );
    }

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (_onlineUnavailable)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: StatusBanner(
              kind: StatusKind.offline,
              title: 'Offline: only what is saved on this phone',
            ),
          ),
        for (final r in results)
          _ResultTile(
            result: r,
            query: _query,
            onTap: () => _select(r),
            onPlan: r.isCity ? () => widget.onPlanTrip(r) : null,
          ),
        if (_onlineLoading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                MutedText('Searching more places…'),
              ],
            ),
          ),
      ],
    );
  }
}

/// A city's photo, or the kind of place as an icon in its own colour.
class _ResultPicture extends StatelessWidget {
  const _ResultPicture({required this.result, this.recent = false});

  final SearchResult result;

  /// An earlier search: a clock, unless it's a city with a photo.
  final bool recent;

  static const _side = 48.0;

  @override
  Widget build(BuildContext context) {
    final photo = result.city?.imageUrl;
    if (photo != null) {
      return SizedBox.square(
        dimension: _side,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: AppPhoto(photoAtWidth(photo, 330)),
        ),
      );
    }
    if (recent) {
      return const FeatureIcon(
        icon: Icons.history_rounded,
        feature: FeatureTint.time,
        size: _side,
      );
    }
    final (icon, color) = result.isCity
        ? (
            Icons.location_city_rounded,
            Theme.of(context).colorScheme.primary,
          )
        : (result.category.icon, result.category.color);
    return Container(
      width: _side,
      height: _side,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Icon(icon, color: color, size: 24),
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.result,
    required this.query,
    required this.onTap,
    this.onPlan,
  });

  final SearchResult result;
  final String query;
  final VoidCallback onTap;
  final VoidCallback? onPlan;

  String? get _distance {
    final km = result.distanceKm;
    return km == null ? null : distanceText(km);
  }

  @override
  Widget build(BuildContext context) {
    final saved =
        result.savedPlace != null && !isCuratedId(result.savedPlace!.id);
    final canPlan = onPlan != null;

    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      onTap: onTap,
      leading: _ResultPicture(result: result),
      title: _Highlighted(text: result.title, query: query),
      subtitle: Text(
        [
          if (saved) 'Saved place',
          result.subtitle,
          if (canPlan) ?_distance,
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: canPlan
          ? AppButton.tertiary(
              label: 'Plan',
              icon: Icons.auto_awesome_rounded,
              onPressed: onPlan,
            )
          : _distance == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(right: 8),
              child: MutedText(_distance!),
            ),
    );
  }
}

/// The title with the typed part in bold.
class _Highlighted extends StatelessWidget {
  const _Highlighted({required this.text, required this.query});
  final String text;
  final String query;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyLarge;
    final strong = base?.copyWith(fontWeight: FontWeight.w800);
    final range = matchRange(query, text);
    return Text.rich(
      range == null
          ? TextSpan(text: text, style: strong)
          : TextSpan(
              style: base,
              children: [
                TextSpan(text: text.substring(0, range.start)),
                TextSpan(
                  text: text.substring(range.start, range.end),
                  style: strong,
                ),
                TextSpan(text: text.substring(range.end)),
              ],
            ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
