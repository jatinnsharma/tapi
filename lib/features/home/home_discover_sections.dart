import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/theme/app_components.dart';
import '../../core/theme/app_theme.dart';
import '../explore/data/city_repository.dart';
import '../explore/domain/city.dart';
import '../explore/presentation/widgets/nearby_cities_section.dart';
import '../food/data/food_repository.dart';
import '../food/presentation/signature_dishes_section.dart';
import '../planner/data/travel_seasons_repository.dart';

// The browsing half of Home, below "Around you": shortcuts, trips a weekend
// away, what's good this month, cities by vibe, local food and seasonal
// heads-ups. All of it comes from data bundled with the app, so it shows
// offline and never waits on the network.

const _pagePadding = EdgeInsets.symmetric(horizontal: 20);

/// Every bundled city, loaded once.
final _allCitiesProvider = FutureProvider<List<City>>(
  (ref) => ref.watch(cityRepositoryProvider).getCities(),
);

const _distance = Distance();

double _km(LatLng from, City city) => _distance(from, city.location) / 1000;

/// [cities] nearest first when [from] is known, else in catalogue order.
List<City> _nearestFirst(List<City> cities, LatLng? from) {
  if (from == null) return cities;
  final sorted = [...cities];
  sorted.sort((a, b) => _km(from, a).compareTo(_km(from, b)));
  return sorted;
}

String? _kmBadge(LatLng? from, City city) =>
    from == null ? null : '${_km(from, city).round()} km away';

/// Section title with an optional line under it.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: _pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: text.titleLarge)),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: text.bodySmall?.copyWith(color: AppTheme.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A sideways row of city photo cards under a header.
class _CityRow extends StatelessWidget {
  const _CityRow({
    required this.title,
    required this.cities,
    required this.from,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<City> cities;
  final LatLng? from;

  @override
  Widget build(BuildContext context) {
    if (cities.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(title: title, subtitle: subtitle),
          const SizedBox(height: 10),
          SizedBox(
            height: 190,
            child: ListView.separated(
              padding: _pagePadding,
              scrollDirection: Axis.horizontal,
              itemCount: cities.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) => CityPhotoCard(
                city: cities[i],
                badge: _kmBadge(from, cities[i]),
                onTap: () => context.push('/city/${cities[i].id}'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Four one-tap shortcuts to the planning tools.
class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key});

  static const _actions = [
    (icon: Icons.route_rounded, label: 'Trip planner', route: '/trip-planner'),
    (
      icon: Icons.event_available_rounded,
      label: 'When can I go?',
      route: '/leave-planner',
    ),
    (
      icon: Icons.bookmark_outline_rounded,
      label: 'Wishlist',
      route: '/wishlist',
    ),
    (icon: Icons.health_and_safety_outlined, label: 'Safety', route: '/safety'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: _pagePadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final a in _actions)
            Expanded(
              child: Semantics(
                button: true,
                label: a.label,
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => context.push(a.route),
                  borderRadius: AppRadius.card,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: colors.successContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(a.icon, color: colors.success),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          a.label,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Cities 80 to 350 km away: far enough to feel like a trip, close enough
/// for two or three days. Hidden without a location.
class WeekendGetawaysSection extends ConsumerWidget {
  const WeekendGetawaysSection({super.key, required this.from});

  final LatLng? from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final origin = from;
    final all = ref.watch(_allCitiesProvider).value;
    if (origin == null || all == null) return const SizedBox.shrink();
    final picks = _nearestFirst([
      for (final c in all)
        if (_km(origin, c) >= 80 && _km(origin, c) <= 350) c,
    ], origin).take(10).toList();
    return _CityRow(
      title: 'Weekend getaways',
      subtitle: '80 to 350 km away, good for 2 or 3 days',
      cities: picks,
      from: origin,
    );
  }
}

const _monthNames = [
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

/// What kind of place suits a month in most of India, and why.
({Set<String> categories, String why}) seasonFor(int month) => switch (month) {
  11 || 12 || 1 || 2 => (
    categories: {'beach', 'coastal', 'heritage'},
    why: 'Cool, dry days: the season for beaches, forts and old towns',
  ),
  3 || 4 || 5 || 6 => (
    categories: {'hill_station', 'adventure'},
    why: 'Get away from the heat in the hills',
  ),
  7 || 8 || 9 => (
    categories: {'nature', 'spiritual'},
    why: 'Monsoon green. Check roads before you go',
  ),
  _ => (
    categories: {'heritage', 'spiritual', 'nature'},
    why: 'Clear skies after the rains, and the festival season',
  ),
};

/// "Good in December": cities whose kind suits this month, nearest first.
class SeasonalPicksSection extends ConsumerWidget {
  const SeasonalPicksSection({super.key, required this.from, this.now});

  final LatLng? from;

  /// For tests; today otherwise.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(_allCitiesProvider).value;
    if (all == null) return const SizedBox.shrink();
    final month = (now ?? DateTime.now()).month;
    final season = seasonFor(month);
    final picks = _nearestFirst([
      for (final c in all)
        if (season.categories.contains(c.category)) c,
    ], from).take(10).toList();
    return _CityRow(
      title: 'Good in ${_monthNames[month - 1]}',
      subtitle: season.why,
      cities: picks,
      from: from,
    );
  }
}

/// The vibes a user can browse by, and the city kinds behind each.
const homeVibes = [
  (label: 'Hills', icon: Icons.landscape_rounded, categories: {'hill_station'}),
  (
    label: 'Heritage',
    icon: Icons.account_balance_rounded,
    categories: {'heritage'},
  ),
  (label: 'Nature', icon: Icons.forest_rounded, categories: {'nature'}),
  (
    label: 'Spiritual',
    icon: Icons.temple_hindu_rounded,
    categories: {'spiritual'},
  ),
  (
    label: 'Beaches',
    icon: Icons.beach_access_rounded,
    categories: {'beach', 'coastal'},
  ),
  (label: 'Adventure', icon: Icons.hiking_rounded, categories: {'adventure'}),
  (
    label: 'Big cities',
    icon: Icons.location_city_rounded,
    categories: {'metropolis', 'urban'},
  ),
];

/// "Explore by vibe": chips that switch the row of cities under them.
class ExploreByVibeSection extends ConsumerStatefulWidget {
  const ExploreByVibeSection({super.key, required this.from});

  final LatLng? from;

  @override
  ConsumerState<ExploreByVibeSection> createState() =>
      _ExploreByVibeSectionState();
}

class _ExploreByVibeSectionState extends ConsumerState<ExploreByVibeSection> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(_allCitiesProvider).value;
    if (all == null || all.isEmpty) return const SizedBox.shrink();
    final vibe = homeVibes[_selected];
    final cities = _nearestFirst([
      for (final c in all)
        if (vibe.categories.contains(c.category)) c,
    ], widget.from).take(12).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            title: 'Explore by vibe',
            subtitle: 'Pick a mood, nearest places first',
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 48,
            child: ListView.separated(
              padding: _pagePadding,
              scrollDirection: Axis.horizontal,
              itemCount: homeVibes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => ChoiceChip(
                avatar: Icon(homeVibes[i].icon, size: 18),
                label: Text(homeVibes[i].label),
                selected: i == _selected,
                showCheckmark: false,
                onSelected: (_) => setState(() => _selected = i),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 190,
            child: ListView.separated(
              // A new list per vibe, so it starts at the first card.
              key: ValueKey(vibe.label),
              padding: _pagePadding,
              scrollDirection: Axis.horizontal,
              itemCount: cities.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) => CityPhotoCard(
                city: cities[i],
                badge: _kmBadge(widget.from, cities[i]),
                onTap: () => context.push('/city/${cities[i].id}'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The nearest city that has a signature-dish list (within the nearest 40).
final _tasteCityProvider = FutureProvider.autoDispose
    .family<City?, ({double lat, double lng})>((ref, at) async {
      final cities = await ref
          .watch(cityRepositoryProvider)
          .getNearbyCities(LatLng(at.lat, at.lng), limit: 40);
      final food = ref.watch(foodRepositoryProvider);
      for (final city in cities) {
        if ((await food.dishesFor(city.id)).isNotEmpty) return city;
      }
      return null;
    });

/// "What to eat in Jaipur" for the nearest city with a dish list.
class TasteNearbySection extends ConsumerWidget {
  const TasteNearbySection({super.key, required this.from});

  final LatLng from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rounded so small GPS changes don't redo the lookup.
    final key = (
      lat: double.parse(from.latitude.toStringAsFixed(1)),
      lng: double.parse(from.longitude.toStringAsFixed(1)),
    );
    final city = ref.watch(_tasteCityProvider(key)).value;
    if (city == null) return const SizedBox.shrink();
    return Padding(
      padding: _pagePadding,
      child: SignatureDishesSection(cityId: city.id, cityName: city.name),
    );
  }
}

/// Seasonal warnings (fog, monsoon roads, heat) for where you are today.
class SeasonHeadsUpSection extends ConsumerWidget {
  const SeasonHeadsUpSection({super.key, required this.from, this.now});

  final LatLng from;

  /// For tests; today otherwise.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(travelSeasonsProvider).value ?? const [];
    final today = now ?? DateTime.now();
    final here = [
      for (final a in alerts)
        if (a.covers(from) && a.on(today)) a,
    ].take(2).toList();
    if (here.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            title: 'Heads-up this season',
            subtitle: 'For travel around here right now',
          ),
          const SizedBox(height: 10),
          for (final a in here)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: StatusBanner(
                kind: StatusKind.warning,
                title: a.title,
                message: a.text,
              ),
            ),
        ],
      ),
    );
  }
}
