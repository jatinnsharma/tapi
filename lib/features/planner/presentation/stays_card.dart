import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../data/stays_service.dart';
import '../domain/trip_plan.dart';
import 'essentials_section.dart';

/// A town the traveller sleeps in, with the nights there (0 = the night
/// after day 1) and its height when the timetable knows it.
typedef StayTown = ({
  String name,
  LatLng point,
  int? altitudeM,
  List<int> nights,
});

/// Where the traveller sleeps on [plan]: each town from the nights' stays
/// (the trip's base, and any [TripDayPlan.sleepAt]), with its position.
/// Falls back to the first planned place when there's no timetable.
List<StayTown> stayTownsFor(TripPlan plan, WidgetRef ref) {
  final index = ref.watch(transitIndexProvider).value;
  final towns = <String, StayTown>{};
  // Nights are after every day but the last (a one-day trip still has
  // somewhere to stay).
  final nights = plan.days.length <= 1 ? plan.days.length : plan.days.length - 1;
  if (index != null) {
    for (var i = 0; i < nights; i++) {
      final stop = dayBasesFor(plan, i, index).sleepAt;
      if (stop == null) continue;
      final had = towns[stop.town];
      towns[stop.town] = (
        name: stop.town,
        point: had?.point ?? stop.location,
        altitudeM: stop.altitudeM,
        nights: [...?had?.nights, i],
      );
    }
  }
  if (towns.isEmpty) {
    for (final stop in plan.days.expand((d) => d.stops)) {
      if (stop.hasValidCoordinates) {
        towns[plan.destination] = (
          name: plan.destination,
          point: stop.coordinates,
          altitudeM: null,
          nights: [for (var i = 0; i < nights; i++) i],
        );
        break;
      }
    }
  }
  return towns.values.toList();
}

/// Hill towns in winter: ask about heaters and hot water when calling.
bool coldNights(TripPlan plan, List<StayTown> towns) {
  final month = plan.startDate?.month;
  if (month == null || !const {11, 12, 1, 2, 3}.contains(month)) return false;
  return towns.any((t) => (t.altitudeM ?? 0) >= 1500);
}

/// A hotel price search for [town] on the nights the traveller is there:
/// prices and availability live on booking sites, not in OpenStreetMap.
Uri priceSearchUrl(TripPlan plan, StayTown town) {
  final start = plan.startDate;
  final people = plan.travellerCount;
  final rooms = (people / plan.peoplePerRoom).ceil();
  String day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return Uri.https('www.booking.com', '/searchresults.html', <String, Object>{
    'ss': '${town.name}, India',
    if (start != null && town.nights.isNotEmpty) ...{
      'checkin': day(start.add(Duration(days: town.nights.first))),
      'checkout': day(start.add(Duration(days: town.nights.last + 1))),
    },
    'group_adults': '${plan.adults.clamp(1, 30)}',
    'group_children': '${plan.childAges.length}',
    // Booking.com wants one age= per child.
    if (plan.childAges.isNotEmpty) 'age': [for (final a in plan.childAges) '$a'],
    'no_rooms': '${rooms.clamp(1, 30)}',
  });
}

/// Real places to stay near each night's town, from OpenStreetMap, with a
/// call button where a phone number is listed. No prices: it's for knowing
/// what's there and calling ahead.
class StaysCard extends ConsumerWidget {
  const StaysCard({super.key, required this.plan});

  final TripPlan plan;

  Future<void> _launch(BuildContext context, Uri url) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open that.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final towns = stayTownsFor(plan, ref);
    if (towns.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final nights = {for (final t in towns) ...t.nights}.length;
    final ask = [
      if (coldNights(plan, towns))
        'Cold nights up here: ask whether the room has a heater and hot water '
            'all day, and if the heater costs extra.',
      if (plan.ownCar != null) 'Going by car: ask whether they have parking.',
    ];

    return EssentialsSection(
      part: EssentialsPart.stays,
      icon: Icons.hotel_outlined,
      feature: FeatureTint.memories,
      title: 'Places to stay',
      line: [
        if (nights > 0) '$nights ${nights == 1 ? 'night' : 'nights'}',
        towns.map((t) => t.name).join(', '),
      ].join(' in '),
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const MutedText(
                'Real places on the map, without prices or free rooms. Call '
                'ahead, above all in winter when many close.',
              ),
              // What to ask when calling, for this trip.
              if (ask.isNotEmpty) ...[
                const SizedBox(height: 12),
                StatusBanner(
                  key: const ValueKey('stays-ask'),
                  kind: StatusKind.info,
                  title: 'Ask when you call',
                  message: ask.join(' '),
                ),
              ],
            ],
          ),
        ),
        for (final town in towns) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 0),
            child: Row(
              children: [
                Expanded(child: Text(town.name, style: text.titleSmall)),
                TextButton.icon(
                  key: ValueKey('stay-prices-${town.name}'),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('See prices'),
                  onPressed: () => _launch(context, priceSearchUrl(plan, town)),
                ),
              ],
            ),
          ),
          Consumer(
            builder: (context, ref, _) {
              final stays = ref.watch(staysNearProvider(staysKey(town.point)));
              const sides = EdgeInsets.symmetric(horizontal: 16, vertical: 8);
              return stays.when(
                loading: () => const Padding(
                  padding: sides,
                  child: LinearProgressIndicator(),
                ),
                error: (_, _) => const Padding(
                  padding: sides,
                  child: MutedText('Could not load stays right now.'),
                ),
                data: (list) => list.isEmpty
                    ? const Padding(
                        padding: sides,
                        child: MutedText('None listed on the map here.'),
                      )
                    : Column(
                        children: [
                          for (final stay in staysForBudget(
                            list,
                            plan.budget,
                          ).take(6))
                            AppListTile(
                              title: stay.name,
                              subtitle: [
                                stay.kind,
                                if (stay.stars != null) '${stay.stars}★',
                                ?stay.wheelchair,
                                if (stay.phone != null) stay.phone!,
                              ].join(' · '),
                              trailing: stay.phone == null
                                  ? Icon(
                                      Icons.map_outlined,
                                      color: AppColors.of(
                                        context,
                                      ).textSecondary,
                                    )
                                  : AppIconButton(
                                      icon: Icons.call_outlined,
                                      tooltip: 'Call ${stay.name}',
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      onPressed: () => _launch(
                                        context,
                                        Uri(
                                          scheme: 'tel',
                                          path: stay.phone!
                                              .split(RegExp('[;,]'))
                                              .first
                                              .replaceAll(' ', ''),
                                        ),
                                      ),
                                    ),
                              onTap: () => _launch(
                                context,
                                Uri.https('www.google.com', '/maps/search/', {
                                  'api': '1',
                                  'query':
                                      '${stay.name} ${stay.latitude},${stay.longitude}',
                                }),
                              ),
                            ),
                        ],
                      ),
              );
            },
          ),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: MutedText('From OpenStreetMap.', small: true),
        ),
      ],
    );
  }
}
