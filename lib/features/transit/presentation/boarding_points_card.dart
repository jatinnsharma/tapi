import 'package:flutter/material.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../planner/domain/trip_extras.dart' show formatRupees;
import '../../planner/domain/trip_leg.dart';
import '../domain/boarding_points.dart';
import '../domain/transit.dart';
import '../domain/transit_index.dart';

const _muted = TextStyle(color: AppTheme.inkMuted, height: 1.35);

/// "Going home: where to get on": every direct bus [home] from the town the
/// traveller picks, the nearest place to board each, the taxi to it, and the
/// other places the same bus stops. Says so when a big bus stand further on
/// isn't worth the taxi.
class BoardingPointsSection extends StatefulWidget {
  const BoardingPointsSection({
    super.key,
    required this.index,
    required this.towns,
    required this.start,
    required this.home,
    this.saved = const [],
    this.onChoose,
  });

  final TransitIndex index;

  /// Towns to choose the start from.
  final List<TransitStop> towns;

  /// Where the trip ends, to begin with.
  final TransitStop start;
  final TransitStop home;

  /// The way home saved on the trip.
  final List<TripLeg> saved;
  final ValueChanged<List<TripLeg>>? onChoose;

  @override
  State<BoardingPointsSection> createState() => _BoardingPointsSectionState();
}

class _BoardingPointsSectionState extends State<BoardingPointsSection> {
  /// Shown before "Show all".
  static const _few = 4;

  TransitStop? _picked;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final from = _picked ?? widget.start;
    final options = boardingOptions(widget.index, from, widget.home);
    final skip = skippableHub(widget.index, from, widget.home);
    final towns = [
      for (final t in {widget.start, ...widget.towns})
        if (t.id != widget.home.id) t,
    ];
    final shown = _all ? options : options.take(_few).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Going home: where to get on', style: text.titleSmall),
        const SizedBox(height: 2),
        const Text('Where will you be when you leave?', style: _muted),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final t in towns)
              ChoiceChip(
                label: Text(t.town),
                selected: t.id == from.id,
                onSelected: (_) => setState(() {
                  _picked = t;
                  _all = false;
                }),
              ),
          ],
        ),
        if (skip != null) ...[
          const SizedBox(height: 8),
          StatusBanner(
            kind: StatusKind.info,
            title: 'No need to go to ${skip.hub.town}',
            message: skipMessage(skip, from, widget.home),
          ),
        ],
        const SizedBox(height: 4),
        if (options.isEmpty)
          Text(
            'No direct bus to ${widget.home.town} on the timetable from '
            'around ${from.town}. Ask at the bus stand.',
            style: _muted,
          ),
        for (final o in shown)
          _OptionTile(
            option: o,
            index: widget.index,
            chosen: _isSaved(o),
            onTap: widget.onChoose == null
                ? null
                : () => widget.onChoose!(legsFor(o, from)),
          ),
        if (options.length > shown.length)
          AppButton.tertiary(
            label: 'Show all ${options.length} buses',
            onPressed: () => setState(() => _all = true),
          ),
      ],
    );
  }

  bool _isSaved(BoardingOption o) {
    final bus = widget.saved
        .where((l) => l.mode == o.trip.service.mode)
        .firstOrNull;
    return bus != null &&
        bus.departs == toClockString(o.trip.departs) &&
        bus.from == o.boardAt.town &&
        bus.to == o.trip.to.town &&
        bus.serviceName == o.trip.service.serviceClass;
  }
}

/// The legs to save on the trip for [option]: the shuttle or local bus to
/// it, else the taxi, if either is needed, then the bus.
List<TripLeg> legsFor(BoardingOption option, TransitStop from) => [
  if (option.localRide case final ride?)
    ride.toTripLeg()
  else if (option.taxi case final taxi?)
    TripLeg(
      mode: TripLegMode.cab,
      from: from.town,
      to: option.boardAt.town,
      note:
          'About ${taxi.km} km, roughly ${formatRupees(taxi.low)} to '
          '${formatRupees(taxi.high)} for the car. Agree the fare first.',
    ),
  option.trip.toTripLeg(),
];

/// "HRTC Ordinary (HRTC-194) to Chandigarh can be caught in Sangla around
/// 5:05 PM. Reckong Peo is ~42 km by road: that taxi, roughly ₹1,250 to
/// ₹1,900 a car, isn't needed."
String skipMessage(SkippableHub skip, TransitStop from, TransitStop home) {
  final o = skip.instead;
  final when =
      '${o.trip.departsEstimated ? 'around' : 'at'} '
      '${formatClock(o.trip.departs)}';
  final bus = '${o.trip.service.title} to ${home.town}';
  final where = o.isAway
      ? 'passes ${o.boardAt.town} $when, ~${o.roadKm} km from ${from.town}'
      : 'can be caught right here in ${from.town} $when';
  final saves = skip.saves;
  final money = saves == null
      ? ''
      : ' Skipping the ~${skip.hubKm} km taxi to ${skip.hub.town} saves '
            'roughly ${formatRupees(saves.$1)} to ${formatRupees(saves.$2)} '
            'a car.';
  return '$bus $where.$money';
}

/// "The road to Sangla turns off at Karcham, 24 km before Reckong Peo..."
String getOffMessage(GetOffEarly g) {
  final taxi = g.taxi;
  return 'The road to ${g.to.town} turns off at ${g.at.town}, '
      '~${g.beforeHubKm} km before ${g.hub.town}, so going on adds about '
      '${g.savesKm} km. Ask the conductor to stop there. ${g.to.town} is '
      '~${g.remainingKm} km from ${g.at.town}: the '
      '${formatClock(g.onward.departs % 1440)} bus from ${g.hub.town} comes '
      'back past it, or look for a shared taxi'
      '${taxi == null ? '' : ' (a whole one is roughly '
                '${formatRupees(taxi.low)} to ${formatRupees(taxi.high)})'}.'
      '${g.at.roadside ? ' It is only a roadside stop: in the dark or in '
                'snow, stay on to ${g.hub.town}.' : ''}';
}

/// Where to get off early on the way there; nothing when [journey] doesn't
/// double back.
class GetOffEarlyNote extends StatelessWidget {
  const GetOffEarlyNote({
    super.key,
    required this.index,
    required this.journey,
  });

  final TransitIndex index;
  final TransitJourney? journey;

  @override
  Widget build(BuildContext context) {
    final j = journey;
    final early = j == null ? null : getOffEarlier(index, j);
    if (early == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: StatusBanner(
        key: const ValueKey('get-off-early'),
        kind: StatusKind.info,
        title: 'You can get off at ${early.at.town}, before ${early.hub.town}',
        message: getOffMessage(early),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.index,
    required this.chosen,
    this.onTap,
  });

  final BoardingOption option;
  final TransitIndex index;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final trip = option.trip;
    final service = trip.service;
    final taxi = option.taxi;
    final ride = option.localRide;
    final taxiText = taxi == null
        ? null
        : 'taxi to ${option.boardAt.name}: ~${taxi.km} km, roughly '
              '${formatRupees(taxi.low)} to ${formatRupees(taxi.high)} a car.';
    final checked = [
      if (service.approximate) 'Time not confirmed',
      if (service.checkedOn case final day?) 'Checked $day',
    ].join(' · ');
    final upTo = trip.fareUpToInr;
    final fare = trip.fareInr != null
        ? formatRupees(trip.fareInr!)
        : upTo != null
        ? 'up to ${formatRupees(upTo)}'
        : 'fare not listed';
    String time(int minutes, bool estimated) =>
        '${estimated ? '≈ ' : ''}${formatClock(minutes)}';
    final others = alsoStopsAt(index, trip);

    return Semantics(
      button: onTap != null,
      selected: chosen,
      child: InkWell(
        key: ValueKey('board-${service.id}-${option.boardAt.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${time(trip.departs, trip.departsEstimated)} → '
                      '${time(trip.arrives, trip.arrivesEstimated)} · $fare',
                      style: text.titleSmall,
                    ),
                  ),
                  if (chosen)
                    Text(
                      'Your bus',
                      style: text.labelSmall?.copyWith(color: AppTheme.primary),
                    ),
                ],
              ),
              Text(service.title, style: _muted),
              Text(
                !option.isAway
                    ? 'Get on at ${trip.boardingPoint}. No taxi needed.'
                    : ride != null
                    ? '${ride.service.title} from ${ride.from.town} '
                          '${formatClock(ride.departs)} gets to '
                          '${option.boardAt.town} in time'
                          '${ride.service.approximate ? ' (check locally)' : ''}'
                          '${taxiText == null ? '.' : '. Or a $taxiText'}'
                    : taxiText == null
                    ? 'Get on at ${trip.boardingPoint}.'
                    : 'Get there by $taxiText',
                style: _muted,
              ),
              if (others.isNotEmpty)
                Text(
                  'Also stops at ${[for (final t in others) '${t.from.town} ${time(t.departs, t.departsEstimated)}'].join(', ')}.',
                  style: _muted,
                ),
              if (trip.departsEstimated)
                const Text(
                  '≈ is worked out from other listings: be there 30 minutes '
                  'early.',
                  style: _muted,
                ),
              if (service.notes case final notes?) Text(notes, style: _muted),
              if (checked.isNotEmpty) Text(checked, style: _muted),
            ],
          ),
        ),
      ),
    );
  }
}
