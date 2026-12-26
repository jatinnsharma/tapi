import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/folding.dart';
import '../../../core/theme/segments.dart';
import '../../explore/data/place_search_service.dart';
import '../../notifications/application/trip_alert_scheduler.dart';
import '../../notifications/domain/trip_alerts.dart';
import '../../transit/data/place_lookup.dart';
import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../transit/domain/boarding_points.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/ride_rules.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../../transit/domain/travel_areas.dart';
import '../../transit/domain/travel_weather.dart';
import '../../transit/presentation/boarding_points_card.dart';
import '../../transit/presentation/nearby_hubs_section.dart';
import '../../transit/presentation/travel_modes_card.dart';
import '../../transit/presentation/ways_there_card.dart';
import '../../weather/data/weather_repository.dart';
import '../../weather/domain/weather_model.dart';
import '../domain/day_feasibility.dart' show journeyArrival;
import '../domain/journey_legs.dart';
import '../domain/money_time_tips.dart' show localTowns;
import '../domain/trip_extras.dart';
import '../domain/trip_leg.dart';
import '../domain/trip_plan.dart';
import '../domain/trip_summary.dart';
import '../domain/trip_timing.dart';
import 'essentials_section.dart';
import 'meeting_up_card.dart' show showMeetUpSheet;

typedef _ForecastKey = ({double lat, double lng, DateTime start, int days});

/// The forecast over the trip's bus days, from the day the bus there leaves.
final _busDaysForecastProvider = FutureProvider.autoDispose
    .family<List<DailyForecast>?, _ForecastKey>((ref, key) {
      return ref
          .read(weatherRepositoryProvider)
          .getDailyForecast(key.lat, key.lng, start: key.start, days: key.days);
    });

/// "Getting there & back" on a trip's Essentials: what's saved on the trip,
/// and every way to go and to come back, with boarding points, times and
/// fares from the bundled timetable. What needs care (snow, a bus before the
/// traveller is free) shows on it even when it's closed.
class GettingThereCard extends ConsumerWidget {
  const GettingThereCard({super.key, required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(transitIndexProvider).value;
    final index = loaded == null ? null : indexForPlan(loaded, plan);
    final base = index == null ? null : transitBaseFor(plan, index);

    // Snow or storms forecast on a day with a bus.
    final start = plan.startDate;
    final weatherPoint =
        base?.location ??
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
    final weather = forecast == null
        ? const <TravelWeatherWarning>[]
        : travelWeatherWarnings(plan, forecast);
    final weatherTitle = weather.isEmpty
        ? null
        : weather.any((w) => w.snow)
        ? 'Snow on your bus days'
        : 'Bad weather on your bus days';
    final late = timingProblems(
      departs: plan.gettingThere.firstOrNull?.departsMinutes,
      home: switch (journeyArrival(plan.returnJourney)) {
        final at? => at + toStationMinutes,
        null => null,
      },
      leaveAfter: plan.rideAfter,
      homeBy: plan.rideHomeBy,
    );

    final from = plan.travelingFrom;
    final times = tripSummaryFor(plan).times();
    return EssentialsSection(
      part: EssentialsPart.travel,
      icon: plan.ownCar == null
          ? Icons.directions_bus_filled_outlined
          : Icons.directions_car_outlined,
      feature: FeatureTint.travel,
      title: 'Getting there & back',
      line: from == null
          ? 'Add where you start from'
          : plan.ownCar != null
          ? 'In your own car from $from'
          : times?.replaceAll(' · ', '\n') ??
                'From $from: see every way to go',
      warning: weatherTitle ?? (late.isEmpty ? null : 'Doesn\'t fit your times'),
      children: [
        if (weatherTitle != null) ...[
          StatusBanner(
            kind: StatusKind.warning,
            title: weatherTitle,
            message: [
              bulleted([for (final w in weather) w.message]),
              TravelWeatherWarning.advice,
            ].join('\n'),
          ),
          const SizedBox(height: 12),
        ],
        if (late.isNotEmpty) ...[
          StatusBanner(
            kind: StatusKind.warning,
            title: 'Doesn\'t fit your times',
            message: late.join('\n'),
          ),
          const SizedBox(height: 12),
        ],
        _GettingThere(plan: plan, index: index, base: base, onEdit: onEdit),
      ],
    );
  }
}

/// The inside of [GettingThereCard]: the way there and the way back, one at a
/// time.
class _GettingThere extends ConsumerStatefulWidget {
  const _GettingThere({
    required this.plan,
    required this.index,
    required this.base,
    required this.onEdit,
  });

  final TripPlan plan;

  /// The timetable for the month of the trip.
  final TransitIndex? index;

  /// The town on it that the trip is based in.
  final TransitStop? base;
  final ValueChanged<TripPlan> onEdit;

  @override
  ConsumerState<_GettingThere> createState() => _GettingThereState();
}

class _GettingThereState extends ConsumerState<_GettingThere> {
  bool _back = false;

  TripPlan get plan => widget.plan;
  ValueChanged<TripPlan> get onEdit => widget.onEdit;

  Future<void> _askStart() async {
    final index = widget.index;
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
  Future<void> _setAlerts() async {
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

  Future<void> _open(Uri url) async {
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
  Widget build(BuildContext context) {
    final from = plan.travelingFrom;
    if (from == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MutedText(
            'Say where you start from to see the buses, trains, flights and '
            'taxis there and back, with times and fares.',
          ),
          const SizedBox(height: 12),
          AppButton(
            label: 'Add starting city',
            icon: Icons.place_outlined,
            expand: true,
            onPressed: _askStart,
          ),
        ],
      );
    }

    final text = Theme.of(context).textTheme;
    final index = widget.index;
    final base = widget.base;
    final origin = index?.matchStop(from);
    final saved = [...plan.gettingThere, ...plan.returnJourney];
    final rules = rideRulesFor(saved);
    final tipTowns = index == null
        ? const <TransitStop>[]
        : [
            for (final town in tripTowns(plan, index))
              if (town.tips.isNotEmpty) town,
          ];
    final inHimachal =
        base?.region == 'Himachal Pradesh' ||
        origin?.region == 'Himachal Pradesh';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('From $from', style: text.titleSmall)),
            AppButton.tertiary(
              label: 'Change',
              onPressed: () => plan.starters.length > 1
                  ? showMeetUpSheet(context, plan, onEdit)
                  : _askStart(),
            ),
          ],
        ),
        if (plan.ownCar != null) ...[
          const MutedText(
            'You go in your own car: fuel, tolls and parking are under '
            'Budget. These are the buses and trains, just in case.',
          ),
          const SizedBox(height: 12),
        ],
        AppSegments<bool>(
          segments: const [
            (value: false, label: 'Going', icon: Icons.arrow_forward_rounded),
            (
              value: true,
              label: 'Coming back',
              icon: Icons.keyboard_return_rounded,
            ),
          ],
          selected: _back,
          onSelected: (back) => setState(() => _back = back),
        ),
        const SizedBox(height: 16),
        ...(_back ? _comingBack(from, origin) : _going(from, origin)),
        if (saved.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppButton.secondary(
            label: 'Remind me before each bus',
            icon: Icons.notifications_active_outlined,
            expand: true,
            onPressed: _setAlerts,
          ),
        ],
        if (inHimachal) ...[
          const SizedBox(height: 8),
          AppButton.secondary(
            label: 'Check & book on HRTC',
            icon: Icons.open_in_new_rounded,
            expand: true,
            onPressed: () => _open(hrtcUrl),
          ),
        ],
        // Luggage and cancelling, for the kinds of ride saved.
        if (rules.isNotEmpty)
          FoldingRow(
            icon: Icons.luggage_outlined,
            title: 'Luggage & cancelling',
            children: [
              for (final r in rules)
                Padding(
                  key: ValueKey('ride-rules-${r.title}'),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    ['${r.title}:', ?r.luggage, ?r.cancelling].join(' '),
                    style: text.bodyMedium,
                  ),
                ),
              MutedText(
                'From ${rules.map((r) => r.source).join('; ')}, checked '
                '$rideRulesCheckedOn. Fare rules can change: check your '
                'ticket.',
                small: true,
              ),
            ],
          ),
        if (tipTowns.isNotEmpty)
          FoldingRow(
            icon: Icons.payments_outlined,
            title: 'Cash & signal on the way',
            children: [
              for (final town in tipTowns)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${town.town}: ${town.tips.map((t) => t.text).join(' ')}',
                    style: text.bodyMedium,
                  ),
                ),
            ],
          ),
        if (plan.starters.length < 2)
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton.tertiary(
              key: const ValueKey('add-meet-up'),
              label: 'Someone comes from another city',
              icon: Icons.person_add_alt_rounded,
              onPressed: () => showMeetUpSheet(context, plan, onEdit),
            ),
          ),
        if (saved.isNotEmpty || (index != null && origin != null))
          MutedText(
            'Timings from public listings'
            '${index?.checkedOn == null ? '' : ', checked ${index!.checkedOn}'}. '
            'They change with the season, and winter snow can cancel buses: '
            'confirm at the counter or on HRTC before you go.',
            small: true,
          ),
      ],
    );
  }

  /// The day the journey there leaves, and the day of the journey home.
  DateTime? get _dayThere => switch (plan.startDate) {
    final start? => departureDayFor(plan.gettingThere, start),
    null => null,
  };
  DateTime? get _dayBack => switch (plan.startDate) {
    final start? => DateTime(
      start.year,
      start.month,
      start.day + plan.daysCount - 1,
    ),
    null => null,
  };

  /// The trip's last planned place on the map: where the way home starts.
  TripStop? get _lastStop => [
    for (final d in plan.days)
      for (final s in d.stops)
        if (s.hasValidCoordinates) s,
  ].lastOrNull;

  /// Both ends of the journey on the map, for what's open on the date.
  ({TownAt? from, TownAt? to, LatLng? toAt}) _ends(String from) {
    if (plan.ownCar != null) return (from: null, to: null, toAt: null);
    final to = ref.watch(townAtProvider(plan.destination)).value;
    return (
      from: ref.watch(townAtProvider(from)).value,
      to: to,
      toAt: widget.base?.location ?? to?.at ?? _lastStop?.coordinates,
    );
  }

  List<Widget> _going(String from, TransitStop? origin) {
    final index = widget.index;
    final base = widget.base;
    final ends = _ends(from);
    final toAt = ends.toAt;
    final known =
        index != null &&
        origin != null &&
        base != null &&
        origin.id != base.id;
    final buses = known
        ? index.journeys(origin.id, base.id, limit: 6)
        : const <TransitJourney>[];
    final suggested = known
        ? index.recommended(
            origin.id,
            base.id,
            budget: plan.budget,
            departsFrom: plan.rideAfter == null
                ? null
                : plan.rideAfter! + toStationMinutes,
          )
        : null;
    // The route table has this journey: every mode, side by side.
    final everyWay =
        ref
            .watch(
              travelModesProvider((
                from: from,
                to: base?.id ?? plan.destination,
                day: plan.startDate,
                budget: plan.budget,
              )),
            )
            .value !=
        null;
    final busesShut =
        ends.from != null &&
        toAt != null &&
        (ref
                    .watch(travelAreasProvider)
                    .value
                    ?.roadBetween(
                      ends.from!.at,
                      toAt,
                      plan.startDate ?? DateTime.now(),
                    )
                    .buses
                    .index ??
                0) >=
            WayState.shut.index;

    return [
      if (plan.gettingThere.isNotEmpty) ...[
        _Ticket(
          title: 'Your way there',
          day: _dayThere,
          legs: plan.gettingThere,
        ),
        const SizedBox(height: 16),
      ],
      if (ends.from case final town? when toAt != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: WaysThereCard(
            fromName: from,
            from: town.at,
            toName: plan.destination,
            to: toAt,
            toState: ends.to?.state,
            day: plan.startDate,
            newsOnly: everyWay,
          ),
        ),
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
      if (buses.isNotEmpty)
        FoldingRow(
          key: const ValueKey('all-buses'),
          icon: Icons.directions_bus_outlined,
          title: buses.length == 1 ? 'The bus' : 'All ${buses.length} buses',
          line: 'Tap a bus to plan around it',
          open: !everyWay,
          children: [
            for (final j in buses)
              _JourneyTile(
                journey: j,
                chosen: _matches(j, plan.gettingThere),
                suggested: plan.gettingThere.isEmpty && _same(j, suggested),
                onTap: () =>
                    onEdit(plan.copyWith(gettingThere: j.toTripLegs())),
              ),
          ],
        )
      else if (plan.gettingThere.isEmpty && !everyWay && !busesShut)
        MutedText(
          'No bus timetable for $from → ${plan.destination} yet. Search the '
          'booking sites under "Book tickets and stays".',
        ),
      if (index != null)
        GetOffEarlyNote(
          index: index,
          journey:
              buses.where((j) => _matches(j, plan.gettingThere)).firstOrNull ??
              suggested,
        ),
    ];
  }

  List<Widget> _comingBack(String from, TransitStop? origin) {
    final index = widget.index;
    final base = widget.base;
    final ends = _ends(from);
    final toAt = ends.toAt;
    // Direct buses home from around where the trip ends, and where to board.
    final start = index == null ? null : returnStartFor(plan, index);
    final canBoard =
        plan.ownCar == null &&
        index != null &&
        origin != null &&
        start != null &&
        start.id != origin.id &&
        boardingOptions(index, start, origin).isNotEmpty;
    final buses =
        canBoard ||
            index == null ||
            origin == null ||
            base == null ||
            origin.id == base.id
        ? const <TransitJourney>[]
        : index.journeys((start ?? base).id, origin.id, limit: 4);

    // Stands and stations around where the trip ends, anywhere in India, and
    // whether each is on the way home.
    final last = _lastStop;
    final endAt = last?.coordinates ?? base?.location;
    final endTown = endAt == null ? null : index?.nearestStop(endAt, maxKm: 5);
    final homeAt =
        origin?.location ??
        (plan.ownCar != null
            ? null
            : ref
                      .watch(routeModesCatalogProvider)
                      .value
                      ?.find(from)
                      ?.location ??
                  ref.watch(namedTownProvider(from)).value?.location);

    return [
      if (plan.returnJourney.isNotEmpty) ...[
        _Ticket(
          title: 'Your way back',
          day: _dayBack,
          legs: plan.returnJourney,
        ),
        const SizedBox(height: 16),
      ],
      if (ends.from case final town? when toAt != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: WaysThereCard(
            fromName: plan.destination,
            from: toAt,
            toName: from,
            to: town.at,
            day: _dayBack,
            newsOnly:
                canBoard || buses.isNotEmpty || plan.returnJourney.isNotEmpty,
            goingHome: true,
          ),
        ),
      if (canBoard) ...[
        BoardingPointsSection(
          index: index,
          towns: localTowns(plan, index),
          start: start,
          home: origin,
          saved: plan.returnJourney,
          onChoose: (legs) => onEdit(plan.copyWith(returnJourney: legs)),
        ),
        const SizedBox(height: 12),
      ],
      for (final j in buses)
        _JourneyTile(
          journey: j,
          chosen: _matches(j, plan.returnJourney),
          onTap: () => onEdit(plan.copyWith(returnJourney: j.toTripLegs())),
        ),
      if (endAt != null && plan.ownCar == null)
        NearbyHubsSection(
          place: endTown?.town ?? last?.placeName ?? plan.destination,
          at: endAt,
          home: homeAt,
          homeName: from,
          busStopKnown: endTown != null,
          day: _dayBack,
        ),
    ];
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

/// The journey saved on the trip, like a ticket: what leaves when, where to
/// get on, and the fare.
class _Ticket extends StatelessWidget {
  const _Ticket({required this.title, required this.legs, this.day});

  final String title;
  final DateTime? day;
  final List<TripLeg> legs;

  static IconData _icon(TripLegMode mode) => switch (mode) {
    TripLegMode.flight => Icons.flight_rounded,
    TripLegMode.train => Icons.train_rounded,
    TripLegMode.cab => Icons.local_taxi_rounded,
    TripLegMode.sharedJeep => Icons.airport_shuttle_rounded,
    TripLegMode.walk => Icons.directions_walk_rounded,
    _ => Icons.directions_bus_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tint = AppColors.of(context).tint(FeatureTint.travel);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: tint.bg, borderRadius: AppRadius.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              title,
              if (day != null) DateFormat('EEE d MMM').format(day!),
            ].join(' · '),
            style: text.labelMedium?.copyWith(color: tint.fg),
          ),
          for (final leg in legs)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_icon(leg.mode), size: 22, color: tint.fg),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [?leg.from, ?leg.to].join(' → '),
                          style: text.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(leg.summary, style: text.bodyMedium),
                        if (leg.boardingPoint case final point?)
                          Text('Get on at $point', style: text.bodyMedium),
                      ],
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

/// One way there: "5:50 PM → 7:30 AM (+1)", how long and how much, then each
/// ride with where to board and the fare.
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
    final text = Theme.of(context).textTheme;
    final fare = journey.fareInr;
    final badge = chosen
        ? 'Your bus'
        : suggested
        ? 'Suggested'
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: OptionCard(
        chosen: chosen,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (badge != null) ...[
              Tag(badge, tone: TagTone.brand),
              const SizedBox(height: 6),
            ],
            Text(
              '${formatClock(journey.departs)} → '
              '${formatClock(journey.arrives)}',
              style: text.titleMedium,
            ),
            MutedText(
              [
                formatDuration(journey.totalMinutes),
                if (fare != null) formatRupees(fare),
              ].join(' · '),
            ),
            for (final (i, trip) in journey.trips.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${i == 0 ? '' : 'Then '}${trip.service.title}: '
                  '${trip.from.town} → ${trip.to.town}'
                  '${trip.isShuttle ? ' (${trip.frequencyLabel})' : ''}. '
                  'Get on at ${trip.boardingPoint}'
                  '${trip.fareInr == null ? '' : ', ${formatRupees(trip.fareInr!)}'}'
                  '${trip.service.approximate ? ' · time approximate' : ''}',
                  style: text.bodyMedium,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
