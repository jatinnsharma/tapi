import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../explore/data/place_search_service.dart';
import '../../notifications/application/trip_alert_scheduler.dart';
import '../../notifications/domain/trip_alerts.dart';
import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/boarding_points.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/ride_rules.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../../transit/domain/travel_weather.dart';
import '../../transit/presentation/boarding_points_card.dart';
import '../../transit/presentation/nearby_hubs_section.dart';
import '../../transit/presentation/travel_modes_card.dart';
import '../../weather/data/weather_repository.dart';
import '../../weather/domain/weather_model.dart';
import '../domain/day_feasibility.dart' show journeyArrival;
import '../domain/journey_legs.dart';
import '../domain/money_time_tips.dart' show localTowns;
import '../domain/trip_extras.dart';
import '../domain/trip_leg.dart';
import '../domain/trip_plan.dart';
import '../domain/trip_timing.dart';

const _muted = TextStyle(color: AppTheme.inkMuted, height: 1.35);

typedef _ForecastKey = ({double lat, double lng, DateTime start, int days});

/// The forecast over the trip's bus days, from the day the bus there leaves.
final _busDaysForecastProvider = FutureProvider.autoDispose
    .family<List<DailyForecast>?, _ForecastKey>((ref, key) {
      return ref
          .read(weatherRepositoryProvider)
          .getDailyForecast(key.lat, key.lng, start: key.start, days: key.days);
    });

/// "Getting there" on a trip's Essentials: the buses from where the
/// traveller starts to the destination and back, with the exact boarding
/// point, times and fares, from the bundled timetable. Falls back to the
/// journey saved on the trip when the timetable isn't available.
class GettingThereCard extends ConsumerWidget {
  const GettingThereCard({super.key, required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  Future<void> _askStart(BuildContext context, TransitIndex? index) async {
    final controller = TextEditingController(text: plan.travelingFrom ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Where are you starting from?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'e.g. Chandigarh'),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    final from = value?.trim();
    if (from == null || from.isEmpty) return;
    var next = plan.copyWith(travelingFrom: from);
    if (index != null) {
      // Save the suggested journeys too, so they're there offline.
      final legs = suggestedTravelLegs(index, next);
      next = next.copyWith(gettingThere: legs.there, returnJourney: legs.back);
    }
    onEdit(next);
  }

  /// Alerts before each timed bus of the trip (replacing another trip's).
  Future<void> _setAlerts(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    if (plan.startDate == null) {
      say('Add your trip dates first, so the alerts know which day.');
      return;
    }
    final alerts = tripAlertsFor(plan, DateTime.now());
    if (alerts.isEmpty) {
      say('No upcoming buses with times on this trip.');
      return;
    }
    final scheduler = ref.read(tripAlertSchedulerProvider);
    if (!await scheduler.requestPermission()) {
      say('Allow notifications to get bus alerts.');
      return;
    }
    await scheduler.replace(alerts);
    final first = DateFormat('EEE d MMM, h:mm a').format(alerts.first.at);
    say(
      '${alerts.length} bus alert${alerts.length == 1 ? '' : 's'} set. '
      'First: $first.',
    );
  }

  Future<void> _open(BuildContext context, Uri url) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the link.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(transitIndexProvider).value;
    final index = loaded == null ? null : indexForPlan(loaded, plan);
    final textTheme = Theme.of(context).textTheme;

    final origin = index?.matchStop(plan.travelingFrom);
    final base = index == null ? null : transitBaseFor(plan, index);
    var there = const <TransitJourney>[];
    var back = const <TransitJourney>[];
    TransitJourney? suggested;
    if (index != null && origin != null && base != null && origin.id != base.id) {
      there = index.journeys(origin.id, base.id, limit: 6);
      back = index.journeys(
        (returnStartFor(plan, index) ?? base).id,
        origin.id,
        limit: 4,
      );
      suggested = index.recommended(
        origin.id,
        base.id,
        budget: plan.budget,
        departsFrom: plan.leaveAfter == null
            ? null
            : plan.leaveAfter! + toStationMinutes,
      );
    }
    // Direct buses home from around where the trip ends, and where to board.
    final homeStart = index == null ? null : returnStartFor(plan, index);
    final canBoard =
        plan.ownCar == null &&
        index != null &&
        origin != null &&
        homeStart != null &&
        homeStart.id != origin.id &&
        boardingOptions(index, homeStart, origin).isNotEmpty;
    // Stands and stations around where the trip ends, anywhere in India, and
    // whether each is on the way home.
    final endStop = [
      for (final d in plan.days)
        for (final s in d.stops)
          if (s.hasValidCoordinates) s,
    ].lastOrNull;
    final endAt = endStop?.coordinates ?? base?.location;
    final homeAt =
        origin?.location ??
        switch (plan.travelingFrom) {
          final from? when plan.ownCar == null =>
            ref
                    .watch(routeModesCatalogProvider)
                    .value
                    ?.find(from)
                    ?.location ??
                ref.watch(namedTownProvider(from)).value?.location,
          _ => null,
        };
    final endTown = endAt == null ? null : index?.nearestStop(endAt, maxKm: 5);
    final late = timingProblems(
      departs: plan.gettingThere.firstOrNull?.departsMinutes,
      home: switch (journeyArrival(plan.returnJourney)) {
        final at? => at + toStationMinutes,
        null => null,
      },
      leaveAfter: plan.leaveAfter,
      homeBy: plan.homeBy,
    );
    final inHimachal =
        base?.region == 'Himachal Pradesh' || origin?.region == 'Himachal Pradesh';

    // Snow or storms forecast on a day with a bus.
    final start = plan.startDate;
    final weatherPoint = base?.location ??
        plan.days
            .expand((d) => d.stops)
            .where((s) => s.hasValidCoordinates)
            .map((s) => s.coordinates)
            .firstOrNull;
    final forecast = start == null || weatherPoint == null
        ? null
        : ref
              .watch(
                _busDaysForecastProvider((
                  lat: weatherPoint.latitude,
                  lng: weatherPoint.longitude,
                  start: departureDayFor(plan.gettingThere, start),
                  days: plan.daysCount + 2,
                )),
              )
              .value;
    final tipTowns = index == null
        ? const <TransitStop>[]
        : [
            for (final town in tripTowns(plan, index))
              if (town.tips.isNotEmpty) town,
          ];
    final weatherWarnings = forecast == null
        ? const <TravelWeatherWarning>[]
        : travelWeatherWarnings(plan, forecast);

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.directions_bus_outlined, color: AppTheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  plan.travelingFrom == null
                      ? 'Getting there'
                      : 'Getting there from ${plan.travelingFrom}',
                  style: textTheme.titleMedium,
                ),
              ),
              if (plan.travelingFrom != null)
                AppButton.tertiary(
                  label: 'Change',
                  onPressed: () => _askStart(context, index),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (weatherWarnings.isNotEmpty) ...[
            StatusBanner(
              kind: StatusKind.warning,
              title: weatherWarnings.any((w) => w.snow)
                  ? 'Snow on your bus days'
                  : 'Bad weather on your bus days',
              message: weatherWarnings.map((w) => '• ${w.message}').join('\n'),
            ),
            const SizedBox(height: 10),
          ],
          if (late.isNotEmpty) ...[
            StatusBanner(
              kind: StatusKind.warning,
              title: 'Doesn\'t fit your times',
              message: late.join('\n'),
            ),
            const SizedBox(height: 10),
          ],
          // Every way there that exists (bus, train, flight, taxi), with
          // combined journeys through the nearest hub.
          if (plan.travelingFrom case final from?) ...[
            TravelModesSection(
              from: from,
              to: base?.id ?? plan.destination,
              day: plan.startDate,
              budget: plan.budget,
              travellers: plan.travellerCount,
              isChosen: (option) => isSavedJourney(option, plan.gettingThere),
              onChoose: (option) =>
                  onEdit(plan.copyWith(gettingThere: tripLegsFor(option))),
            ),
            const SizedBox(height: 12),
          ],
          if (plan.travelingFrom == null) ...[
            const Text(
              'Add where you start from to see the buses there and back, '
              'with times, boarding points and fares.',
              style: _muted,
            ),
            const SizedBox(height: 12),
            AppButton(
              label: 'Add starting city',
              icon: Icons.place_outlined,
              onPressed: () => _askStart(context, index),
            ),
          ] else if (there.isNotEmpty) ...[
            Text('All buses', style: textTheme.titleSmall),
            const Text('Tap a bus to plan around it.', style: _muted),
            for (final j in there)
              _JourneyTile(
                journey: j,
                chosen: _matches(j, plan.gettingThere),
                suggested:
                    plan.gettingThere.isEmpty && _same(j, suggested),
                onTap: () => onEdit(
                  plan.copyWith(gettingThere: j.toTripLegs()),
                ),
              ),
            if (index != null)
              GetOffEarlyNote(
                index: index,
                journey:
                    there
                        .where((j) => _matches(j, plan.gettingThere))
                        .firstOrNull ??
                    suggested,
              ),
            if (canBoard) ...[
              const SizedBox(height: 12),
              BoardingPointsSection(
                index: index,
                towns: localTowns(plan, index),
                start: homeStart,
                home: origin,
                saved: plan.returnJourney,
                onChoose: (legs) => onEdit(plan.copyWith(returnJourney: legs)),
              ),
            ] else if (back.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Coming back', style: textTheme.titleSmall),
              for (final j in back)
                _JourneyTile(
                  journey: j,
                  chosen: _matches(j, plan.returnJourney),
                  onTap: () => onEdit(
                    plan.copyWith(returnJourney: j.toTripLegs()),
                  ),
                ),
            ],
          ] else if (plan.gettingThere.isNotEmpty) ...[
            // No timetable on this phone (or it no longer covers the trip):
            // show what was saved with the trip.
            for (final leg in plan.gettingThere) _LegTile(leg: leg),
            if (plan.returnJourney.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Coming back', style: textTheme.titleSmall),
              for (final leg in plan.returnJourney) _LegTile(leg: leg),
            ],
          ] else
            Text(
              'No bus timetable for ${plan.travelingFrom} → ${plan.destination} yet. '
              'Search the booking sites below.',
              style: _muted,
            ),
          if (endAt != null && plan.ownCar == null) ...[
            const SizedBox(height: 16),
            NearbyHubsSection(
              place: endTown?.town ?? endStop?.placeName ?? plan.destination,
              at: endAt,
              home: homeAt,
              homeName: plan.travelingFrom,
              busStopKnown: endTown != null,
            ),
          ],
          if (there.isNotEmpty || plan.gettingThere.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Timings from public listings'
              '${index?.checkedOn == null ? '' : ', checked ${index!.checkedOn}'}. '
              'They change with the season and winter snow can cancel buses: '
              'confirm at the counter or on HRTC before you go.',
              style: _muted,
            ),
          ],
          // Luggage and cancelling, for the kinds of ride saved.
          if (rideRulesFor([
            ...plan.gettingThere,
            ...plan.returnJourney,
          ]) case final rules when rules.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Luggage & cancelling', style: textTheme.titleSmall),
            for (final r in rules)
              Padding(
                key: ValueKey('ride-rules-${r.title}'),
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  [
                    '${r.title}:',
                    ?r.luggage,
                    ?r.cancelling,
                  ].join(' '),
                  style: textTheme.bodyMedium,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'From ${rules.map((r) => r.source).join('; ')}, checked '
                '$rideRulesCheckedOn. Fare rules can change: check your ticket.',
                style: _muted,
              ),
            ),
          ],
          if (tipTowns.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Cash & signal on the way', style: textTheme.titleSmall),
            for (final town in tipTowns)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${town.town}: ${town.tips.map((t) => t.text).join(' ')}',
                  style: _muted,
                ),
              ),
          ],
          if (plan.gettingThere.isNotEmpty ||
              plan.returnJourney.isNotEmpty) ...[
            const SizedBox(height: 8),
            AppButton.secondary(
              label: 'Remind me before each bus',
              icon: Icons.notifications_active_outlined,
              onPressed: () => _setAlerts(context, ref),
            ),
          ],
          if (inHimachal) ...[
            const SizedBox(height: 8),
            AppButton.secondary(
              label: 'Check & book on HRTC',
              icon: Icons.open_in_new,
              onPressed: () => _open(context, hrtcUrl),
            ),
          ],
        ],
      ),
    );
  }

  /// Whether [journey] is the one saved as [legs].
  static bool _matches(TransitJourney journey, List<TripLeg> legs) {
    if (legs.length != journey.trips.length) return false;
    for (var i = 0; i < legs.length; i++) {
      final trip = journey.trips[i];
      if (legs[i].departs != toClockString(trip.departs) ||
          legs[i].operator != trip.service.operator ||
          legs[i].to != trip.to.town) {
        return false;
      }
    }
    return true;
  }

  static bool _same(TransitJourney a, TransitJourney? b) {
    if (b == null || a.trips.length != b.trips.length) return false;
    for (var i = 0; i < a.trips.length; i++) {
      if (a.trips[i].service.id != b.trips[i].service.id ||
          a.trips[i].departs != b.trips[i].departs) {
        return false;
      }
    }
    return true;
  }
}

/// One way there: "5:50 PM → 7:30 AM (+1) · 13h 40m", then each ride with
/// where to board and the fare.
class _JourneyTile extends StatelessWidget {
  const _JourneyTile({
    required this.journey,
    this.suggested = false,
    this.chosen = false,
    this.onTap,
  });

  final TransitJourney journey;
  final bool suggested;

  /// The journey saved on the trip.
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fare = journey.fareInr;
    final badge = chosen ? 'Your bus' : suggested ? 'Suggested' : null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatClock(journey.departs)} → ${formatClock(journey.arrives)}'
                  ' · ${formatDuration(journey.totalMinutes)}'
                  '${fare == null ? '' : ' · ${formatRupees(fare)}'}',
                  style: textTheme.titleSmall,
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge,
                    style: textTheme.labelSmall?.copyWith(color: AppTheme.primary),
                  ),
                ),
            ],
          ),
          for (final (i, trip) in journey.trips.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${i == 0 ? '' : 'then '}${trip.service.title}: '
                '${trip.from.town} → ${trip.to.town}'
                '${trip.isShuttle ? ' (${trip.frequencyLabel})' : ''}. '
                'Board at ${trip.boardingPoint}'
                '${trip.fareInr == null ? '' : ', ${formatRupees(trip.fareInr!)}'}'
                '${trip.service.approximate ? ' · time approximate' : ''}',
                style: _muted,
              ),
            ),
        ],
      ),
      ),
    );
  }
}

/// A saved leg, when there's no timetable to search.
class _LegTile extends StatelessWidget {
  const _LegTile({required this.leg});

  final TripLeg leg;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [?leg.from, ?leg.to].join(' → '),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(leg.summary, style: _muted),
          if (leg.boardingPoint != null)
            Text('Board at ${leg.boardingPoint}', style: _muted),
        ],
      ),
    );
  }
}
