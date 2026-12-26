import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../notifications/domain/trip_alerts.dart' show departureDayFor;
import '../../transit/data/place_lookup.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/transit_index.dart';
import '../../transit/domain/ways_there.dart';
import '../domain/meet_up.dart';
import '../domain/trip_leg.dart' show formatClock;
import '../domain/trip_plan.dart';
import 'essentials_section.dart';
import 'meet_up_section.dart';

/// The trip's destination as a place, from the lists in the app or its first
/// stop on the map.
MeetPlace? destinationOf(TripPlan plan, TownAt? town) {
  final at =
      town?.at ??
      plan.days
          .expand((d) => d.stops)
          .where((s) => s.hasValidCoordinates)
          .map((s) => s.coordinates)
          .firstOrNull;
  return at == null
      ? null
      : MeetPlace(
          name: town?.name ?? plan.destination,
          latitude: at.latitude,
          longitude: at.longitude,
        );
}

/// [plan] with [starters] meeting at [meet]. The journey together starts at
/// the meeting place, or for a meeting at the destination, from the first
/// person's own city; the rides saved with the trip are worked out again.
TripPlan withMeetUp(
  TripPlan plan,
  List<TripStarter> starters,
  MeetPlace? meet,
  MeetPlace? destination,
  TransitIndex? index,
) {
  final together = starters.length > 1;
  final from =
      startOfJourney(starters, meet, destination) ?? plan.travelingFrom;
  var next = plan.copyWith(
    starters: together ? starters : const [],
    meetPlace: together ? meet : null,
    clearMeetPlace: !together || meet == null,
    travelingFrom: from,
    travellers: together && starters.length > plan.travellerCount
        ? starters.length
        : null,
  );
  if (index != null && from != plan.travelingFrom && plan.ownCar == null) {
    final legs = suggestedTravelLegs(index, next);
    next = next.copyWith(gettingThere: legs.there, returnJourney: legs.back);
  }
  return next;
}

/// Lets the people on [plan] and where they meet be changed; the changed trip
/// goes to [onEdit].
Future<void> showMeetUpSheet(
  BuildContext context,
  TripPlan plan,
  ValueChanged<TripPlan> onEdit,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _MeetUpSheet(plan: plan, onEdit: onEdit),
);

class _MeetUpSheet extends ConsumerStatefulWidget {
  const _MeetUpSheet({required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  @override
  ConsumerState<_MeetUpSheet> createState() => _MeetUpSheetState();
}

class _MeetUpSheetState extends ConsumerState<_MeetUpSheet> {
  late List<TripStarter> _starters = widget.plan.starters;
  late MeetPlace? _meet = widget.plan.meetPlace;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final own = plan.travelingFrom;
    final home = _starters.isNotEmpty || own == null
        ? null
        : ref.watch(townAtProvider(own)).value;
    final to = destinationOf(
      plan,
      ref.watch(townAtProvider(plan.destination)).value,
    );
    final starters = _starters.isNotEmpty
        ? _starters
        : [
            if (home != null)
              TripStarter(
                city: home.name,
                latitude: home.at.latitude,
                longitude: home.at.longitude,
              ),
          ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          Text(
            'Who comes from where',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (starters.isNotEmpty)
            Text('You start from ${starters.first.city}.'),
          const SizedBox(height: 8),
          MeetUpSection(
            starters: starters,
            meetPlace: _meet,
            destination: to,
            day: plan.startDate,
            onChanged: (s, m) => setState(() {
              _starters = s;
              _meet = m;
            }),
          ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('meet-save'),
            label: 'Save',
            onPressed: () {
              widget.onEdit(
                withMeetUp(
                  plan,
                  starters,
                  _meet,
                  to,
                  ref.read(transitIndexProvider).value,
                ),
              );
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}

/// On the trip: where everyone meets, by when, how each gets there, and how
/// each goes home.
class MeetingUpCard extends ConsumerWidget {
  const MeetingUpCard({super.key, required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (plan.starters.length < 2) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final areas = ref.watch(travelAreasProvider).value;
    final flights = ref.watch(flightNetworkProvider).value;
    final to = destinationOf(
      plan,
      ref.watch(townAtProvider(plan.destination)).value,
    );
    final meet = plan.meetPlace;
    final start = plan.startDate;
    final day = start ?? DateTime.now();
    final last = DateTime(day.year, day.month, day.day + plan.daysCount - 1);
    final fmt = DateFormat('EEE d MMM');

    final choice =
        meet == null || to == null || areas == null || flights == null
        ? null
        : meetAt(
            meet,
            plan.starters,
            to,
            day,
            areas: areas,
            flights: flights,
            anyDay: start == null,
          );

    return EssentialsSection(
      key: const ValueKey('meeting-up'),
      part: EssentialsPart.meeting,
      icon: Icons.handshake_outlined,
      feature: FeatureTint.passport,
      title: 'Meeting up',
      line: meet == null
          ? 'Pick where everyone meets'
          : 'Meet in ${meet.name}',
      children: [
        if (choice != null && meet != null) ...[
          Text(_byWhen(choice, start, fmt), style: text.bodyMedium),
          const SizedBox(height: 14),
          Text('Getting to ${meet.name}', style: text.titleSmall),
          for (final s in choice.starters)
            _person(context, s.who.label, [
              s.text,
              if (!s.alreadyThere && s.ways.flyFirst)
                s.ways.flight!.dayText(s.ways.day),
            ]),
          const SizedBox(height: 14),
          Text(
            start == null ? 'Going home' : 'Going home, ${fmt.format(last)}',
            style: text.titleSmall,
          ),
          for (final s in plan.starters)
            if (s.at case final home?)
              _person(context, s.label, [
                ..._home(
                  waysThere(
                    areas!,
                    flights!,
                    to!.at,
                    home,
                    last,
                    anyDay: start == null,
                  ),
                ),
              ]),
          const SizedBox(height: 10),
          MutedText(
            'Hours are rough. Each person books their own way to and from '
            '${meet.name}.',
            small: true,
          ),
          const SizedBox(height: 12),
        ],
        AppButton.secondary(
          label: meet == null ? 'Pick a meeting place' : 'Change who or where',
          icon: Icons.edit_outlined,
          expand: true,
          onPressed: () => showMeetUpSheet(context, plan, onEdit),
        ),
      ],
    );
  }

  List<String> _home(WaysThere ways) => [
    wayText(ways, there: ways.km < 25),
    if (ways.flyFirst) ways.flight!.dayText(ways.day),
  ];

  String _byWhen(MeetChoice choice, DateTime? start, DateFormat fmt) {
    if (choice.atDestination) {
      return start == null
          ? 'Everyone comes straight there on Day 1.'
          : 'Everyone comes straight there on ${fmt.format(start)}.';
    }
    final first = plan.gettingThere.firstOrNull;
    if (first?.departsMinutes case final at? when start != null) {
      final day = departureDayFor(plan.gettingThere, start);
      return 'The first ride together leaves ${first!.from} at '
          '${formatClock(at)} on ${fmt.format(day)}: be there an hour before.';
    }
    final before = start == null
        ? 'the evening before you set off'
        : '${fmt.format(DateTime(start.year, start.month, start.day - 1))}, '
              'in the evening';
    return 'Be there by $before: then one late train or flight can\'t break '
        'the trip.';
  }

  Widget _person(BuildContext context, String who, List<String> lines) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppAvatar(initial: who[0].toUpperCase(), size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(who, style: Theme.of(context).textTheme.titleSmall),
                  for (final line in lines) MutedText(line),
                ],
              ),
            ),
          ],
        ),
      );
}
