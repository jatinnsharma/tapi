import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../planner/data/saved_trips_repository.dart';
import '../../planner/domain/trip_extras.dart' show formatRupees;
import '../../planner/domain/trip_leg.dart';
import '../../planner/domain/trip_plan.dart';
import '../../planner/presentation/trip_home_card.dart';
import '../data/route_modes_repository.dart';
import '../data/transit_repository.dart';
import '../domain/day_transit_advice.dart';
import '../domain/next_departures.dart';
import '../domain/transit_index.dart';
import 'nearby_hubs_section.dart';
import 'travel_modes_card.dart' show transportModeIcon;

const _muted = TextStyle(color: AppTheme.inkMuted, height: 1.35);
const _townKey = 'home_transport_town';

/// The town picked for Home's departures, kept on the phone; null until one
/// is.
final homeTransportTownProvider =
    AsyncNotifierProvider<HomeTransportTown, String?>(HomeTransportTown.new);

class HomeTransportTown extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async =>
      (await SharedPreferences.getInstance()).getString(_townKey);

  Future<void> pick(String? town) async {
    state = AsyncData(town);
    final prefs = await SharedPreferences.getInstance();
    if (town == null) {
      await prefs.remove(_townKey);
    } else {
      await prefs.setString(_townKey, town);
    }
  }
}

/// Home's "Getting around": the trip's next ride with its time, boarding
/// point and fare, the last way back today, what leaves the traveller's town
/// next (buses, shared jeeps, trains, flights), and the stands and stations
/// around them anywhere in India.
class HomeTransportCard extends ConsumerStatefulWidget {
  const HomeTransportCard({
    super.key,
    this.here,
    this.locating = false,
    this.now,
  });

  /// Where the traveller is, when known.
  final LatLng? here;

  /// Whether the phone is still working out where that is.
  final bool locating;

  /// For tests; the present otherwise.
  final DateTime? now;

  @override
  ConsumerState<HomeTransportCard> createState() => _HomeTransportCardState();
}

class _HomeTransportCardState extends ConsumerState<HomeTransportCard> {
  bool _nearby = false;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(transitIndexProvider).value;
    final catalog = ref.watch(routeModesCatalogProvider).value;
    final picked = ref.watch(homeTransportTownProvider);
    if (loaded == null || catalog == null || picked.isLoading) {
      return const SizedBox.shrink();
    }
    final now = widget.now ?? DateTime.now();
    final index = loaded.forMonth(now.month);
    final trips = ref.watch(savedTripsListProvider).value ?? const [];
    final featured = pickHomeTrip(trips, now);
    final plan = featured?.plan;
    final ride = plan == null ? null : nextRideFor(plan, now);
    final towns = transportTowns(index, catalog);
    final town = homeTownFor(
      towns,
      picked: picked.value,
      here: widget.here,
      from: plan?.travelingFrom,
    );
    final departures = town == null
        ? const <Departure>[]
        : nextDepartures(index, catalog, town, now);
    final today = plan == null || featured?.kind != HomeTripKind.today
        ? null
        : _todayNote(plan, featured!.dayIndex, index);
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Getting around',
          subtitle: 'What leaves next, and from where',
          actionLabel: 'All ways',
          onAction: () => context.push('/getting-around'),
          padding: const EdgeInsets.only(bottom: 8),
        ),
        SoftCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ride != null) ...[
                _RideTile(ride: ride, now: now),
                const SizedBox(height: 12),
              ],
              if (today != null) ...[
                StatusBanner(
                  kind: today.warning ? StatusKind.warning : StatusKind.info,
                  title: 'Today on this trip',
                  message: today.text,
                ),
                const SizedBox(height: 12),
              ],
              InkWell(
                key: const ValueKey('home-transport-town'),
                onTap: () => _pick(context, towns),
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      const FeatureIcon(
                        icon: Icons.departure_board_outlined,
                        feature: FeatureTint.travel,
                        size: 40,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          town == null
                              ? 'Choose a town to see what leaves next'
                              : 'Leaving ${town.name} next',
                          style: text.titleMedium,
                        ),
                      ),
                      const Icon(
                        Icons.expand_more_rounded,
                        color: AppTheme.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
              if (town == null)
                Text(
                  widget.here == null
                      ? widget.locating
                            ? 'Finding where you are…'
                            : 'Turn on location to see the stands and '
                                  'stations near you.'
                      : 'The app has no timetable where you are yet. The '
                            'stands and stations near you are below.',
                  style: _muted,
                )
              else if (departures.isEmpty)
                Text(
                  'No times listed from ${town.name}. Ask at the stand or '
                  'station.',
                  style: _muted,
                )
              else ...[
                const SizedBox(height: 4),
                for (final d in departures) ...[
                  const Divider(),
                  _DepartureRow(departure: d, now: now),
                ],
                const SizedBox(height: 4),
                const Text(
                  'Times can change: confirm at the counter before you go.',
                  style: _muted,
                ),
              ],
              if (widget.here case final here?) ...[
                const SizedBox(height: 4),
                if (_nearby)
                  NearbyHubsSection(
                    place: 'you',
                    at: here,
                    busStopKnown: town?.stop != null && picked.value == null,
                  )
                else if (departures.isEmpty) ...[
                  // No times to show: where to catch something instead.
                  const SizedBox(height: 8),
                  NearbyHubsSection(
                    place: 'you',
                    at: here,
                    busStopKnown: town?.stop != null && picked.value == null,
                    brief: true,
                  ),
                ] else
                  AppButton.tertiary(
                    key: const ValueKey('home-nearby-hubs'),
                    label: 'Stands, stations and airports near me',
                    icon: Icons.near_me_outlined,
                    onPressed: () => setState(() => _nearby = true),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The last thing to know about moving around today: how to get back, or
  /// home.
  static DayTransitNote? _todayNote(
    TripPlan plan,
    int dayIndex,
    TransitIndex index,
  ) {
    if (plan.ownCar != null || dayIndex >= plan.days.length) return null;
    final bases = dayBasesFor(plan, dayIndex, index);
    return transitNotesForDay(
      plan.days[dayIndex],
      index,
      base: bases.sleepAt,
      startFrom: bases.startFrom,
      home: homeAfterDay(plan, dayIndex, index),
      wayHome: wayHomeOnDay(plan, dayIndex),
    ).lastOrNull;
  }

  Future<void> _pick(BuildContext context, List<TransportTown> towns) async {
    const nearMe = '';
    final name = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  'Leaving from',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (widget.here != null)
                ListTile(
                  leading: const Icon(Icons.my_location_rounded),
                  title: const Text('Where I am'),
                  onTap: () => Navigator.of(context).pop(nearMe),
                ),
              for (final t in towns)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(t.name),
                  onTap: () => Navigator.of(context).pop(t.name),
                ),
            ],
          ),
        ),
      ),
    );
    if (name == null || !mounted) return;
    await ref
        .read(homeTransportTownProvider.notifier)
        .pick(name == nearMe ? null : name);
  }
}

/// "₹953", or that no fare is listed: never a guess.
String fareText(int? fareInr) =>
    fareInr == null ? 'Fare not listed' : formatRupees(fareInr);

IconData _legIcon(TripLegMode mode) => switch (mode) {
  TripLegMode.flight => Icons.flight_outlined,
  TripLegMode.train => Icons.train_outlined,
  TripLegMode.cab || TripLegMode.sharedJeep => Icons.local_taxi_outlined,
  TripLegMode.walk => Icons.directions_walk_rounded,
  _ => Icons.directions_bus_outlined,
};

class _RideTile extends StatelessWidget {
  const _RideTile({required this.ride, required this.now});

  final NextRide ride;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final leg = ride.leg;
    final who = [?leg.operator, ?leg.serviceName].join(' ');
    final tint = AppColors.of(context).tint(FeatureTint.travel);
    // Like a ticket: what you must not miss, in the travel colour.
    return Container(
      key: const ValueKey('home-next-ride'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: tint.bg, borderRadius: AppRadius.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_legIcon(leg.mode), size: 20, color: tint.fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your next ${leg.mode.label.toLowerCase()} leaves '
                  '${leavesInText(ride.departs, now)}',
                  style: text.labelLarge?.copyWith(color: tint.fg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${DateFormat('EEE d MMM').format(ride.departs)}, '
            '${formatClock(ride.departs.hour * 60 + ride.departs.minute)}',
            style: text.titleLarge,
          ),
          Text([?leg.from, ?leg.to].join(' → '), style: text.titleSmall),
          const SizedBox(height: 4),
          if (who.isNotEmpty) Text(who, style: _muted),
          if (leg.boardingPoint case final point?)
            Text('Board at $point', style: _muted),
          Text(
            '${fareText(leg.fareInr)}'
            '${leg.approximate ? ' · Time not confirmed, ask there' : ''}',
            style: _muted,
          ),
        ],
      ),
    );
  }
}

class _DepartureRow extends StatelessWidget {
  const _DepartureRow({required this.departure, required this.now});

  final Departure departure;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final d = departure;
    final minute = d.departs.hour * 60 + d.departs.minute;
    return InkWell(
      key: ValueKey('home-departure-${d.id}'),
      onTap: d.fromStopId == null
          ? null
          : () => context.push(
              Uri(
                path: '/getting-around',
                queryParameters: {'from': d.fromStopId!, 'to': d.toStopId!},
              ).toString(),
            ),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 8, right: 18),
              child: Icon(
                transportModeIcon(d.mode),
                size: 22,
                color: AppColors.of(context).tint(FeatureTint.travel).fg,
                semanticLabel: d.mode.label,
              ),
            ),
            // Where to and from on the left, when on the right: a board at
            // a station.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.to, style: text.titleSmall),
                  Text('${d.name} · ${fareText(d.fareInr)}', style: _muted),
                  Text(
                    'From ${d.boardAt}'
                    '${d.stationKm == 0 ? '' : ', ${d.stationKm} km away'}',
                    style: _muted,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // Leaves the names their room with large text on a small phone.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${d.unsure ? '≈ ' : ''}${formatClock(minute)}',
                    textAlign: TextAlign.end,
                    style: text.titleSmall,
                  ),
                  Text(
                    leavesInText(d.departs, now),
                    textAlign: TextAlign.end,
                    style: _muted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
