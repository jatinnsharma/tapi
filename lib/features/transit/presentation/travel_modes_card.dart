import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../data/route_modes_repository.dart';
import '../../planner/domain/planner_input.dart' show TripBudget;
import '../domain/route_modes.dart';

/// Getting there, by every mode that exists: loads [from] → [to] for [day]
/// and shows [TravelModesCard]. Shows nothing for places the route table
/// doesn't know.
class TravelModesSection extends ConsumerWidget {
  const TravelModesSection({
    super.key,
    required this.from,
    required this.to,
    this.day,
    this.onChoose,
    this.isChosen,
    this.budget,
    this.travellers = 1,
  });

  final String from;
  final String to;
  final DateTime? day;

  /// The trip's comfort level: picks the train class to suggest.
  final TripBudget? budget;

  /// For fares per person (a taxi is shared).
  final int travellers;

  /// Plan the trip around a journey (save it on the trip).
  final ValueChanged<JourneyOption>? onChoose;

  /// Whether a journey is the one saved on the trip.
  final bool Function(JourneyOption option)? isChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = (from: from, to: to, day: day, budget: budget);
    final modes = ref.watch(travelModesProvider(query));
    final catalog = ref.watch(routeModesCatalogProvider).value;
    final nearby = catalog == null
        ? const <NearbyStation>[]
        : nearbyStations(catalog, from, to, day: day);
    return switch (modes) {
      AsyncData(:final value?) => TravelModesCard(
        modes: value,
        onChoose: onChoose,
        isChosen: isChosen,
        budget: budget,
        travellers: travellers,
        nearby: nearby,
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

IconData transportModeIcon(TransportMode mode) => switch (mode) {
  TransportMode.bus => Icons.directions_bus_rounded,
  TransportMode.train => Icons.train_rounded,
  TransportMode.flight => Icons.flight_rounded,
  TransportMode.taxi => Icons.local_taxi_rounded,
  TransportMode.jeep => Icons.airport_shuttle_rounded,
};

final _rupees = NumberFormat.decimalPattern('en_IN');

/// "₹1,200", "₹7,350–11,025", or null.
String? journeyFare(JourneyOption option) {
  final low = option.totalFareInr;
  if (low == null) return null;
  final high = option.totalFareMaxInr ?? low;
  final text = high > low
      ? '₹${_rupees.format(low)}–${_rupees.format(high)}'
      : '₹${_rupees.format(low)}';
  return option.fareIncomplete ? '$text + other legs' : text;
}

/// Mode chips (only modes that exist), one collapsed line on why others are
/// missing, the Suggested journey, then the rest sortable by Fastest /
/// Cheapest / Most comfortable. Each leg books on its own site or says
/// "Pay on board".
class TravelModesCard extends StatefulWidget {
  const TravelModesCard({
    super.key,
    required this.modes,
    this.onChoose,
    this.isChosen,
    this.budget,
    this.travellers = 1,
    this.nearby = const [],
  });

  final TravelModes modes;
  final TripBudget? budget;

  /// Stations and airports near the start with what leaves them for the
  /// destination (Ambala Cantt when starting in Chandigarh).
  final List<NearbyStation> nearby;

  /// For fares per person (a taxi is shared).
  final int travellers;
  final ValueChanged<JourneyOption>? onChoose;
  final bool Function(JourneyOption option)? isChosen;

  @override
  State<TravelModesCard> createState() => _TravelModesCardState();
}

class _TravelModesCardState extends State<TravelModesCard> {
  TransportMode? _mode;
  JourneySort _sort = JourneySort.fastest;
  bool _whyOpen = false;

  Widget _card(JourneyOption option, Set<JourneyLabel> labels) {
    final choose = widget.onChoose;
    return _JourneyCard(
      option: option,
      labels: labels,
      travellers: widget.travellers,
      budget: widget.budget,
      chosen: widget.isChosen?.call(option) ?? false,
      onTap: choose == null ? null : () => choose(option),
    );
  }

  @override
  Widget build(BuildContext context) {
    final modes = widget.modes;
    final text = Theme.of(context).textTheme;
    final muted = AppColors.of(context).textSecondary;
    final shown = modes.optionsFor(mode: _mode);
    final suggested = shown.where((o) => o.suggested).firstOrNull;
    final others = [
      for (final option in modes.optionsFor(mode: _mode, sort: _sort))
        if (!option.suggested) option,
    ];
    final onlyTaxi = modes.modes.every((m) => m == TransportMode.taxi);
    final labels = journeyLabels(
      modes.optionsFor(mode: _mode),
      travellers: widget.travellers,
      hotelNightPerPerson: widget.budget?.hotelNightPerPersonInr.$1 ?? 0,
    );
    Widget card(JourneyOption option) =>
        _card(option, labels[option] ?? const <JourneyLabel>{});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('All'),
              selected: _mode == null,
              onSelected: (_) => setState(() => _mode = null),
            ),
            for (final mode in modes.modes)
              ChoiceChip(
                avatar: Icon(transportModeIcon(mode), size: 18),
                label: Text(mode.label),
                selected: _mode == mode,
                onSelected: (_) => setState(() => _mode = mode),
              ),
          ],
        ),
        if (modes.why case final why?)
          InkWell(
            onTap: () => setState(() => _whyOpen = !_whyOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      why,
                      maxLines: _whyOpen ? null : 1,
                      overflow: _whyOpen ? null : TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (onlyTaxi)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'No public transport serves this route. A taxi or your own '
              'car is the way in.',
              style: text.bodyMedium,
            ),
          ),
        if (suggested != null) card(suggested),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Other ways',
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              DropdownButton<JourneySort>(
                value: _sort,
                underline: const SizedBox.shrink(),
                onChanged: (sort) {
                  if (sort != null) setState(() => _sort = sort);
                },
                items: const [
                  DropdownMenuItem(
                    value: JourneySort.fastest,
                    child: Text('Fastest'),
                  ),
                  DropdownMenuItem(
                    value: JourneySort.cheapest,
                    child: Text('Cheapest'),
                  ),
                  DropdownMenuItem(
                    value: JourneySort.comfort,
                    child: Text('Most comfortable'),
                  ),
                ],
              ),
            ],
          ),
          for (final option in others)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: card(option),
            ),
        ],
        // Worth a section when a station isn't in town, or there's a choice.
        if (widget.nearby.length > 1 ||
            widget.nearby.any((n) => n.access.roadKm > 0))
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: NearbyStationsList(
              from: modes.from,
              stations: widget.nearby,
            ),
          ),
        if (modes.tip case final tip?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline_rounded, size: 16, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tip,
                    style: text.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One journey: total time and fare on top, then its legs.
class _JourneyCard extends StatelessWidget {
  const _JourneyCard({
    required this.option,
    this.labels = const {},
    this.travellers = 1,
    this.chosen = false,
    this.onTap,
    this.budget,
  });

  final JourneyOption option;
  final Set<JourneyLabel> labels;
  final int travellers;
  final TripBudget? budget;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final fare = journeyFare(option);
    final perPerson = travellers > 1 ? option.farePerPerson(travellers) : null;
    final saving = option.overnight ? overnightSaving(budget) : null;

    return SoftCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (chosen)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Your journey',
                    style: text.labelMedium?.copyWith(color: scheme.primary),
                  ),
                ],
              ),
            ),
          if (option.suggested || labels.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (option.suggested)
                    _Pill('Suggested', strong: true, scheme: scheme),
                  for (final label in JourneyLabel.values)
                    if (labels.contains(label))
                      _Pill(label.text, scheme: scheme),
                ],
              ),
            ),
          Text(
            option.title,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            [
              formatJourneyMinutes(option.totalMinutes),
              ?fare,
              if (perPerson case (final low, final high))
                '${formatPerPerson(low, high)} per person',
              if (option.transfers > 0)
                '${option.transfers} '
                    '${option.transfers == 1 ? 'change' : 'changes'}',
            ].join(' · '),
            style: text.bodyMedium?.copyWith(
              color: AppColors.of(context).textSecondary,
            ),
          ),
          if (saving != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.nights_stay_outlined, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      saving,
                      key: const ValueKey('overnight-saving'),
                      style: text.bodySmall?.copyWith(color: scheme.primary),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          for (final leg in option.legs) _LegRow(leg: leg, budget: budget),
        ],
      ),
    );
  }
}

/// "Overnight: saves a hotel night (about ₹400–900 per person) and a
/// day", from the trip's budget level; without one, no amount.
String overnightSaving(TripBudget? budget) {
  if (budget == null) return 'Overnight: saves a hotel night and a day';
  final (low, high) = budget.hotelNightPerPersonInr;
  return 'Overnight: saves a hotel night (about '
      '${formatPerPerson(low, high)} per person) and a day';
}

/// "₹400–900" or "₹650".
String formatPerPerson(int low, int high) => high > low
    ? '₹${_rupees.format(low)}–${_rupees.format(high)}'
    : '₹${_rupees.format(low)}';

class _Pill extends StatelessWidget {
  const _Pill(this.label, {required this.scheme, this.strong = false});

  final String label;
  final ColorScheme scheme;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: strong ? scheme.primaryContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: text.labelSmall?.copyWith(
          color: strong
              ? scheme.onPrimaryContainer
              : scheme.onSecondaryContainer,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _LegRow extends StatelessWidget {
  const _LegRow({required this.leg, this.budget});

  final JourneyLeg leg;
  final TripBudget? budget;

  static String _site(String url) => switch (Uri.tryParse(url)?.host ?? '') {
    final host when host.contains('irctc') => 'IRCTC',
    final host when host.contains('hrtc') => 'HRTC',
    _ => 'Book',
  };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = AppColors.of(context).textSecondary;
    final details = [
      ?leg.name,
      if (leg.departs case final departs?) 'leaves $departs',
      formatJourneyMinutes(leg.minutes),
      if (leg.roadKm case final km? when leg.mode == TransportMode.taxi)
        '${km.round()} km',
      if (leg.classes.isNotEmpty)
        switch (budget) {
          final b? => '${trainClassFor(leg.classes, b)} class',
          null => leg.classes.join(' / '),
        },
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(transportModeIcon(leg.mode), size: 20, color: muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${leg.from} → ${leg.to}',
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(details, style: text.bodySmall?.copyWith(color: muted)),
                if (leg.bookingTip case final tip?)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      tip,
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                if (leg.snowRisk ||
                    leg.approximate ||
                    (leg.waitMinutes ?? 0) >= 60)
                  Wrap(
                    spacing: 6,
                    children: [
                      if (leg.waitMinutes case final wait? when wait >= 60)
                        _Warning(
                          icon: Icons.hourglass_bottom_rounded,
                          label:
                              'Wait about ${formatJourneyMinutes(wait)} '
                              'at ${leg.from}',
                        ),
                      if (leg.snowRisk)
                        const _Warning(
                          icon: Icons.ac_unit_rounded,
                          label: 'Snow often cancels this in winter',
                        ),
                      if (leg.approximate && leg.mode != TransportMode.taxi)
                        const _Warning(
                          icon: Icons.schedule_rounded,
                          label: 'Check time locally',
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (leg.bookingUrl case final url?)
            OutlinedButton(
              onPressed: () => launchUrl(
                Uri.parse(url),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(_site(url)),
            )
          else if (leg.payOnBoard)
            Text('Pay on board', style: text.labelMedium)
          else if (leg.mode == TransportMode.taxi)
            Text('Arrange locally', style: text.labelMedium),
        ],
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).textSecondary;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Leave from a station near Chandigarh": each station or airport near the
/// start, how far it is, what leaves it for the destination and when, when
/// to leave home for it, and what the station has.
class NearbyStationsList extends StatelessWidget {
  const NearbyStationsList({
    super.key,
    required this.from,
    required this.stations,
  });

  final String from;
  final List<NearbyStation> stations;

  /// Be at a station this long before a train leaves.
  static const earlyMinutes = 30;

  static String _clock(int minutes) {
    final m = minutes % 1440;
    return formatClock12(
      '${(m ~/ 60).toString().padLeft(2, '0')}:'
      '${(m % 60).toString().padLeft(2, '0')}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = AppColors.of(context).textSecondary;
    return Column(
      key: const ValueKey('nearby-stations'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Leave from a station near $from',
          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          'Trains and flights that leave from places near you, not only from '
          '$from itself.',
          style: text.bodySmall?.copyWith(color: muted),
        ),
        for (final station in stations) ...[
          const SizedBox(height: 10),
          Row(
            key: ValueKey('nearby-${station.hub.id}'),
            children: [
              Icon(
                station.hub.kind == HubKind.air
                    ? Icons.flight_takeoff_rounded
                    : Icons.train_rounded,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  station.hub.name,
                  style: text.titleSmall,
                ),
              ),
              Text(
                station.access.roadKm == 0
                    ? 'In $from'
                    : '${station.access.roadKm.round()} km · '
                          '${formatJourneyMinutes(station.access.roadMinutes)} '
                          'by bus or cab',
                style: text.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
          for (final d in station.departures)
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (d.route.departs case final t?) formatClock12(t),
                      d.route.name,
                      if (d.via == null && d.arrives != null)
                        'to ${d.arrives!.name}',
                      if (d.totalMinutes case final m?)
                        formatJourneyMinutes(m),
                    ].join(' · '),
                    style: text.bodyMedium,
                  ),
                  if (d.via case final via?)
                    Text(
                      'Change at ${via.name}: ${d.then!.name}'
                      '${d.then!.departs == null ? '' : ' at ${formatClock12(d.then!.departs!)}'}'
                      '${d.arrives == null ? '' : ' to ${d.arrives!.name}'}',
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                  // When to leave home for a station out of town.
                  if (station.access.roadKm > 0)
                    if (clockMinutes(d.route.departs) case final dep?)
                      Text(
                        'Leave $from by '
                        '${_clock(dep - station.access.roadMinutes - earlyMinutes)}'
                        ' to be there $earlyMinutes min early',
                        style: text.bodySmall?.copyWith(color: muted),
                      ),
                ],
              ),
            ),
          if (station.hub.facilities.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 6),
              child: Text(
                'At the station: ${station.hub.facilities.join('. ')}.'
                '${station.hub.facilitiesSource == null ? '' : ' (${station.hub.facilitiesSource})'}',
                style: text.bodySmall?.copyWith(color: muted),
              ),
            ),
        ],
        const SizedBox(height: 6),
        Text(
          'Train times from the bundled timetable; check them on IRCTC before '
          'you go.',
          style: text.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}

