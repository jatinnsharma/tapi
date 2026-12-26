import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/theme/app_components.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/scenery.dart';
import '../explore/data/city_distance.dart';
import '../explore/data/city_repository.dart';
import '../explore/domain/city.dart';
import '../explore/domain/season_picks.dart';
import '../explore/presentation/city_vibes.dart';
import '../explore/presentation/widgets/nearby_cities_section.dart';
import '../food/data/food_repository.dart';
import '../food/presentation/signature_dishes_section.dart';
import '../planner/data/travel_seasons_repository.dart';
import '../transit/data/ways_there_repository.dart';
import '../transit/domain/travel_areas.dart';
import 'app_features.dart';

// The browsing half of Home, below "Around you": shortcuts, trips a weekend
// away, what's good this month, cities by vibe, local food and seasonal
// heads-ups. All of it comes from data bundled with the app, so it shows
// offline and never waits on the network.

const _pagePadding = EdgeInsets.symmetric(horizontal: 20);
const _headerPadding = EdgeInsets.fromLTRB(20, 0, 20, 12);

/// Km by road to the cities around [from], as far as known.
Map<String, int> _roadKm(WidgetRef ref, LatLng? from) => from == null
    ? const {}
    : ref.watch(cityRoadKmProvider(roughSpot(from))).value ?? const {};

/// A sideways row of city photo cards under a header.
class _CityRow extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    if (cities.isEmpty) return const SizedBox.shrink();
    final start = from;
    final road = _roadKm(ref, start);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title, subtitle: subtitle, padding: _headerPadding),
          SizedBox(
            height: CityPhotoCard.rowHeight,
            child: ListView.separated(
              padding: CityPhotoCard.rowPadding,
              scrollDirection: Axis.horizontal,
              itemCount: cities.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) => CityPhotoCard(
                city: cities[i],
                badge: start == null
                    ? null
                    : kmAwayLabel(start, cities[i], road),
                onTap: () => context.push('/city/${cities[i].id}'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "What do you want to do?": the things people open most as tiles, each in
/// its own colour, and a way to all the others.
class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key});

  static const _perRow = 4;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _pagePadding,
      child: Column(
        children: [
          SectionHeader(
            title: 'What do you want to do?',
            actionLabel: 'See all',
            onAction: () => context.push('/features'),
            padding: const EdgeInsets.only(bottom: 8),
          ),
          SoftCard(
            radius: AppRadius.lg,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              children: [
                for (var i = 0; i < homeFeatures.length; i += _perRow)
                  FeatureActions(
                    actions: [
                      for (final f in homeFeatures.skip(i).take(_perRow))
                        (
                          icon: f.icon,
                          label: f.name,
                          feature: f.tint,
                          onTap: () => f.open(context),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cities far enough to feel like a trip, close enough for two or three
/// days. Hidden without a location.
class WeekendGetawaysSection extends ConsumerWidget {
  const WeekendGetawaysSection({super.key, required this.from});

  final LatLng? from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final origin = from;
    final all = ref.watch(allCitiesProvider).value;
    if (origin == null || all == null) return const SizedBox.shrink();
    final areas = ref.watch(travelAreasProvider).value ?? TravelAreas.empty;
    final road = _roadKm(ref, origin);
    final today = DateTime.now();
    final picks = nearestFirst(
      [
        for (final c in all)
          if (isWeekendAway(origin, c, road) &&
              // Nobody spends a weekend at a temple that's shut.
              areas.seasonNote(c.location, today) == null)
            c,
      ],
      origin,
      road,
    ).take(10).toList();
    return _CityRow(
      title: 'Weekend getaways',
      subtitle: 'Close enough for 2 or 3 days',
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

/// "Good in December": cities whose kind suits this month, nearest first.
class SeasonalPicksSection extends ConsumerWidget {
  const SeasonalPicksSection({super.key, required this.from, this.now});

  final LatLng? from;

  /// For tests; today otherwise.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(allCitiesProvider).value;
    if (all == null) return const SizedBox.shrink();
    final day = now ?? DateTime.now();
    final start = from;
    final good = seasonPicks(
      all,
      day,
      areas: ref.watch(travelAreasProvider).value ?? TravelAreas.empty,
    );
    final picks =
        (start == null
                ? good
                : nearestFirst(good, start, _roadKm(ref, start)))
            .take(10)
            .toList();
    return _CityRow(
      title: 'Good in ${_monthNames[day.month - 1]}',
      subtitle: seasonFor(day.month).why,
      cities: picks,
      from: from,
    );
  }
}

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
    final all = ref.watch(allCitiesProvider).value;
    if (all == null || all.isEmpty) return const SizedBox.shrink();
    final from = widget.from;
    final road = _roadKm(ref, from);
    final vibe = cityVibes[_selected];
    final suiting = [
      for (final c in all)
        if (vibe.categories.contains(c.category)) c,
    ];
    final cities =
        (from == null ? suiting : nearestFirst(suiting, from, road))
            .take(12)
            .toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Explore by vibe',
            subtitle: 'Pick a mood, nearest places first',
            padding: _headerPadding,
          ),
          SizedBox(
            height: 48,
            child: ListView.separated(
              padding: _pagePadding,
              scrollDirection: Axis.horizontal,
              itemCount: cityVibes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => ChoiceChip(
                avatar: Icon(cityVibes[i].icon, size: 18),
                label: Text(cityVibes[i].label),
                selected: i == _selected,
                showCheckmark: false,
                onSelected: (_) => setState(() => _selected = i),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: CityPhotoCard.rowHeight,
            child: ListView.separated(
              // A new list per vibe, so it starts at the first card.
              key: ValueKey(vibe.label),
              padding: CityPhotoCard.rowPadding,
              scrollDirection: Axis.horizontal,
              itemCount: cities.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) => CityPhotoCard(
                city: cities[i],
                badge: from == null
                    ? null
                    : kmAwayLabel(from, cities[i], road),
                onTap: () => context.push('/city/${cities[i].id}'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The nearest city with a signature-dish list, near enough to eat there.
final _tasteCityProvider = FutureProvider.autoDispose
    .family<City?, ({double lat, double lng})>((ref, at) async {
      final cities = await ref
          .watch(cityRepositoryProvider)
          .getNearbyCities(LatLng(at.lat, at.lng), maxDistanceKm: 80);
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
          const SectionHeader(
            title: 'Heads-up this season',
            subtitle: 'For travel around here right now',
            padding: _headerPadding,
          ),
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
