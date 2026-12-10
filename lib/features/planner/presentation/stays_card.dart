import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../data/stays_service.dart';
import '../domain/trip_plan.dart';

const _muted = TextStyle(color: AppTheme.inkMuted, height: 1.35);

/// Where the traveller sleeps on [plan]: each town from the nights' stays
/// (the trip's base, and any [TripDayPlan.sleepAt]), with its position.
/// Falls back to the first planned place when there's no timetable.
List<({String name, LatLng point})> stayTownsFor(TripPlan plan, WidgetRef ref) {
  final index = ref.watch(transitIndexProvider).value;
  final towns = <String, LatLng>{};
  if (index != null) {
    // Nights are after every day but the last (a one-day trip still has
    // somewhere to stay).
    final nights = plan.days.length <= 1 ? plan.days.length : plan.days.length - 1;
    for (var i = 0; i < nights; i++) {
      final stop = dayBasesFor(plan, i, index).sleepAt;
      if (stop != null) towns.putIfAbsent(stop.town, () => stop.location);
    }
  }
  if (towns.isEmpty) {
    for (final stop in plan.days.expand((d) => d.stops)) {
      if (stop.hasValidCoordinates) {
        towns[plan.destination] = stop.coordinates;
        break;
      }
    }
  }
  return [for (final e in towns.entries) (name: e.key, point: e.value)];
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
    final textTheme = Theme.of(context).textTheme;

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hotel_outlined, color: AppTheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Places to stay', style: textTheme.titleMedium),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'From OpenStreetMap: no prices or availability. Call ahead, '
              'especially in winter when many places close.',
              style: _muted,
            ),
          ),
          for (final town in towns) ...[
            const SizedBox(height: 10),
            Text(town.name, style: textTheme.titleSmall),
            Consumer(
              builder: (context, ref, _) {
                final stays = ref.watch(staysNearProvider(staysKey(town.point)));
                return stays.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  ),
                  error: (_, _) => const Text(
                    'Could not load stays right now.',
                    style: _muted,
                  ),
                  data: (list) => list.isEmpty
                      ? const Text('None listed on the map here.', style: _muted)
                      : Column(
                          children: [
                            for (final stay in staysForBudget(
                              list,
                              plan.budget,
                            ).take(6))
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(stay.name),
                                subtitle: Text(
                                  [
                                    stay.kind,
                                    if (stay.stars != null) '${stay.stars}★',
                                    if (stay.phone != null) stay.phone!,
                                  ].join(' · '),
                                ),
                                trailing: stay.phone == null
                                    ? const Icon(Icons.map_outlined)
                                    : IconButton(
                                        tooltip: 'Call ${stay.name}',
                                        icon: const Icon(Icons.call_outlined),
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
        ],
      ),
    );
  }
}
