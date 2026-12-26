import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../locations/data/place_photos_service.dart';
import '../../locations/domain/location.dart';
import '../../locations/presentation/place_style.dart';
import '../../weather/data/weather_repository.dart';
import '../../weather/domain/weather_model.dart';
import '../../weather/presentation/weather_icon.dart';
import '../data/opening_hours_service.dart';
import '../data/saved_trips_repository.dart';
import '../data/trip_cover.dart';
import '../domain/opening_hours.dart';
import '../domain/trip_plan.dart';
import 'stop_actions.dart';
import 'stop_hours.dart';
import 'trip_cover_card.dart';
import 'trip_packing.dart';

enum HomeTripKind {
  /// The trip is on today.
  today,

  /// The next trip with dates still to come.
  upcoming,

  /// A recent trip with no dates yet.
  planning,
}

typedef HomeTrip = ({
  TripPlan plan,
  HomeTripKind kind,

  /// Today's day of the trip (0 = Day 1), for [HomeTripKind.today].
  int dayIndex,

  /// Days until it starts, for [HomeTripKind.upcoming].
  int daysAway,
});

/// Which trip Home features: one on today, else the soonest coming up, else
/// one being planned (no dates, made in the last [planningWindow]). Null when
/// there's none of these.
HomeTrip? pickHomeTrip(
  List<TripPlan> trips,
  DateTime now, {
  Duration planningWindow = const Duration(days: 45),
}) {
  final today = DateUtils.dateOnly(now);
  HomeTrip? upcoming;
  HomeTrip? planning;
  for (final trip in trips) {
    final start = trip.startDate == null
        ? null
        : DateUtils.dateOnly(trip.startDate!);
    if (start == null) {
      final recent = now.difference(trip.createdAt) <= planningWindow;
      if (recent &&
          (planning == null ||
              trip.createdAt.isAfter(planning.plan.createdAt))) {
        planning = (
          plan: trip,
          kind: HomeTripKind.planning,
          dayIndex: 0,
          daysAway: 0,
        );
      }
      continue;
    }
    final dayIndex = today.difference(start).inDays;
    if (dayIndex >= 0 && dayIndex < trip.daysCount) {
      return (
        plan: trip,
        kind: HomeTripKind.today,
        dayIndex: dayIndex.clamp(0, trip.days.length - 1),
        daysAway: 0,
      );
    }
    if (dayIndex < 0 && (upcoming == null || -dayIndex < upcoming.daysAway)) {
      upcoming = (
        plan: trip,
        kind: HomeTripKind.upcoming,
        dayIndex: 0,
        daysAway: -dayIndex,
      );
    }
  }
  return upcoming ?? planning;
}

typedef _ForecastKey = ({double lat, double lng, DateTime day});

final _firstDayForecastProvider = FutureProvider.autoDispose
    .family<DailyForecast?, _ForecastKey>((ref, key) async {
      final days = await ref
          .read(weatherRepositoryProvider)
          .getDailyForecast(key.lat, key.lng, start: key.day, days: 1);
      return days == null || days.isEmpty ? null : days.first;
    });

/// Home's "Your trip": today's next stop with a Go button while a trip is on,
/// a countdown with weather and packing before it, or an invitation to plan
/// one.
class TripHomeCard extends ConsumerWidget {
  const TripHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(savedTripsListProvider).value;
    if (trips == null) return const SizedBox.shrink(); // Loading: no flash.
    final featured = pickHomeTrip(trips, DateTime.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (trips.isNotEmpty)
          SectionHeader(
            title: featured?.kind == HomeTripKind.today
                ? 'Your trip today'
                : 'Your trip',
            actionLabel: 'All trips',
            onAction: () => context.go('/trips'),
            padding: const EdgeInsets.only(bottom: 8),
          ),
        switch (featured) {
          null => const _PlanTripInvite(),
          (
            kind: HomeTripKind.today,
            :final plan,
            :final dayIndex,
            daysAway: _,
          ) =>
            _TodayCard(plan: plan, dayIndex: dayIndex),
          (
            kind: HomeTripKind.upcoming,
            :final plan,
            dayIndex: _,
            :final daysAway,
          ) =>
            _UpcomingCard(plan: plan, daysAway: daysAway),
          (
            kind: HomeTripKind.planning,
            :final plan,
            dayIndex: _,
            daysAway: _,
          ) =>
            _PlanningCard(plan: plan),
        },
      ],
    );
  }
}

void _openTrip(BuildContext context, TripPlan plan, {int day = 0}) {
  context.push('/trips/${plan.id}?day=$day');
}

// ---------------------------------------------------------------------------
// Today
// ---------------------------------------------------------------------------

class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.plan, required this.dayIndex});

  final TripPlan plan;
  final int dayIndex;

  Future<void> _go(BuildContext context, WidgetRef ref, int stopIndex) async {
    final stop = plan.days[dayIndex].stops[stopIndex];
    final reached = await goToStop(context, ref, plan, dayIndex, stopIndex);
    if (!reached) return;
    // Use the latest copy: it may have changed during the trip.
    final latest = ref
        .read(savedTripsListProvider)
        .value
        ?.firstWhere((t) => t.id == plan.id, orElse: () => plan);
    await ref
        .read(savedTripsListProvider.notifier)
        .save(withStopCompleted(latest ?? plan, stop.id, true));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = plan.days[dayIndex];
    final next = day.stops.indexWhere((s) => !s.isCompleted);
    final done = day.stops.where((s) => s.isCompleted).length;

    final text = Theme.of(context).textTheme;

    return TripCoverCard(
      plan: plan,
      onTap: () => _openTrip(context, plan, day: dayIndex),
      header: TripCoverTitle(
        label: 'Day ${day.dayNumber} of ${plan.daysCount} · ${plan.destination}',
        title: day.title,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (day.stops.isNotEmpty) ...[
              _Progress(
                value: done / day.stops.length,
                label: '$done of ${day.stops.length} stops done',
              ),
              const SizedBox(height: 16),
            ],
            if (next < 0)
              Row(
                children: [
                  const FeatureIcon(
                    icon: Icons.celebration_rounded,
                    feature: FeatureTint.explore,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      dayIndex + 1 < plan.days.length
                          ? 'Day done! Tomorrow: ${plan.days[dayIndex + 1].title}'
                          : 'Last day done. What a trip!',
                      style: text.titleSmall,
                    ),
                  ),
                ],
              )
            else
              _NextStop(
                plan: plan,
                stop: day.stops[next],
                day: DateUtils.dateOnly(DateTime.now()),
              ),
            const SizedBox(height: 16),
            _TwoButtons(
              stacked: true,
              main: next < 0
                  ? null
                  : FilledButton.icon(
                      onPressed: () => _go(context, ref, next),
                      icon: const Icon(Icons.navigation_rounded, size: 18),
                      label: Text(
                        done == 0
                            ? "Start today's plan"
                            : "Continue today's plan",
                      ),
                    ),
              other: OutlinedButton(
                onPressed: () => _openTrip(context, plan, day: dayIndex),
                child: const Text('View day'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Two buttons side by side, or one above the other ([stacked]) where the
/// words need the width: always on a small phone or with large text.
class _TwoButtons extends StatelessWidget {
  const _TwoButtons({
    required this.main,
    required this.other,
    this.stacked = false,
  });

  final Widget? main;
  final Widget other;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final first = main;
    if (first == null) return SizedBox(width: double.infinity, child: other);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (stacked || box.maxWidth / scale < 270) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 8), other],
          );
        }
        return Row(
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            other,
          ],
        );
      },
    );
  }
}

/// A bar with what it counts under it.
class _Progress extends StatelessWidget {
  const _Progress({required this.value, required this.label});

  final double value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 8,
            backgroundColor: colors.surfaceMuted,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

class _NextStop extends ConsumerWidget {
  const _NextStop({required this.plan, required this.stop, required this.day});

  final TripPlan plan;
  final TripStop stop;
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = stopAsPlace(stop, plan.destination);
    final photo = ref
        .watch(placePhotosProvider(place.photosKey))
        .value
        ?.firstOrNull;
    final hoursAsync = ref.watch(
      dayOpeningHoursProvider(
        encodeHoursQueries([
          (
            key: stop.id,
            placeId: stop.placeId,
            name: stop.placeName,
            lat: stop.latitude,
            lng: stop.longitude,
          ),
        ]),
      ),
    );
    final mapHours = OpeningHours.parse(hoursAsync.value?[stop.id]);
    final aiHours = OpeningHours.parse(stop.openingHours);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 72,
            height: 72,
            child: photo != null
                ? AppPhoto(photo.thumbUrl, gradient: place.category.gradient)
                : _Artwork(place.category),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Next · ${stop.timeSlot}',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColors.of(context).success,
                ),
              ),
              Text(
                stop.placeName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              StopHours(
                hours: mapHours ?? aiHours,
                source: mapHours != null
                    ? HoursSource.map
                    : (aiHours != null ? HoursSource.ai : null),
                loading: hoursAsync.isLoading,
                plannedDay: day,
                timeSlot: stop.timeSlot,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork(this.category);
  final LocationCategory category;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: category.gradient,
      ),
    ),
    child: Icon(category.icon, color: Colors.white),
  );
}

// ---------------------------------------------------------------------------
// Coming up
// ---------------------------------------------------------------------------

class _UpcomingCard extends ConsumerWidget {
  const _UpcomingCard({required this.plan, required this.daysAway});

  final TripPlan plan;
  final int daysAway;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final start = DateUtils.dateOnly(plan.startDate!);
    final end = start.add(Duration(days: plan.daysCount - 1));
    final fmt = DateFormat('EEE d MMM');
    final when = daysAway == 1 ? 'tomorrow' : 'in $daysAway days';

    final firstStop = plan.days.expand((d) => d.stops).firstOrNull;
    final forecast = firstStop == null || daysAway > 15
        ? null
        : ref
              .watch(
                _firstDayForecastProvider((
                  lat: firstStop.latitude,
                  lng: firstStop.longitude,
                  day: start,
                )),
              )
              .value;

    final items = watchPackingList(ref, plan).expand((s) => s.items).toList();
    final packed = items.where(plan.packingChecked.contains).length;

    return TripCoverCard(
      plan: plan,
      topSpace: 92,
      onTap: () => _openTrip(context, plan),
      header: TripCoverTitle(
        title: '${plan.destination} $when',
        line:
            '${fmt.format(start)} – ${fmt.format(end)} · ${plan.daysCount} '
            '${plan.daysCount == 1 ? 'day' : 'days'}',
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (forecast != null) ...[
              _Fact(
                icon: weatherIcon(forecast.weatherCode),
                text:
                    'First day: ${forecast.maxTemp.round()}° by day, '
                    '${forecast.minTemp.round()}° at night. '
                    '${forecast.conditionDescription}.',
              ),
              const SizedBox(height: 14),
            ],
            _Progress(
              value: items.isEmpty ? 0 : packed / items.length,
              label: '$packed of ${items.length} things packed',
            ),
            const SizedBox(height: 16),
            _TwoButtons(
              main: FilledButton(
                onPressed: () => _openTrip(context, plan),
                child: const Text('Open plan'),
              ),
              other: OutlinedButton(
                // The Essentials tab, after the days.
                onPressed: () =>
                    _openTrip(context, plan, day: plan.days.length),
                child: const Text('Packing & budget'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Being planned
// ---------------------------------------------------------------------------

class _PlanningCard extends StatelessWidget {
  const _PlanningCard({required this.plan});
  final TripPlan plan;

  @override
  Widget build(BuildContext context) => TripCoverCard(
    plan: plan,
    topSpace: 84,
    onTap: () => _openTrip(context, plan),
    header: TripCoverTitle(
      label: 'Keep planning',
      title: '${plan.destination} · ${plan.daysCount} days',
    ),
    body: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Add dates to get a countdown, weather and opening hours for '
              'each day.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.of(context).textSecondary,
              ),
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: AppColors.of(context).textSecondary,
          ),
        ],
      ),
    ),
  );
}

/// An icon and a line of text.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20, color: AppColors.of(context).info),
      const SizedBox(width: 10),
      Expanded(
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// No trip yet
// ---------------------------------------------------------------------------

/// "Plan a trip" on a photo of a place at its best this month.
class _PlanTripInvite extends ConsumerWidget {
  const _PlanTripInvite();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final city = ref.watch(seasonCityProvider(DateTime.now().month)).value;
    return PhotoHero(
      photoUrl: city?.imageUrl,
      credit: city?.photoBy,
      topSpace: 96,
      onTap: () => context.push('/trip-planner'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Plan a trip anywhere in India',
            style: text.headlineSmall?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            'Say where and when. You get a plan for every day: how to reach, '
            'what to see, the weather and the cost.',
            style: text.bodyMedium?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: () => context.push('/trip-planner'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppTheme.forest,
                ),
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('Plan a trip'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/tracking'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white70),
                ),
                icon: const Icon(Icons.directions_walk_rounded, size: 18),
                label: const Text('Start exploring'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
