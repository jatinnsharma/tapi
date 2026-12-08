import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../domain/trip_extras.dart';
import '../domain/trip_leg.dart';
import '../domain/trip_plan.dart';

const _muted = TextStyle(color: AppTheme.inkMuted, height: 1.35);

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
    final index = ref.watch(transitIndexProvider).value;
    final textTheme = Theme.of(context).textTheme;

    final origin = index?.matchStop(plan.travelingFrom);
    final base = index == null ? null : transitBaseFor(plan, index);
    var there = const <TransitJourney>[];
    var back = const <TransitJourney>[];
    TransitJourney? suggested;
    if (index != null && origin != null && base != null && origin.id != base.id) {
      there = index.journeys(origin.id, base.id, limit: 6);
      back = index.journeys(base.id, origin.id, limit: 4);
      suggested = index.recommended(origin.id, base.id);
    }
    final inHimachal =
        base?.region == 'Himachal Pradesh' || origin?.region == 'Himachal Pradesh';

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
            for (final j in there)
              _JourneyTile(journey: j, suggested: _same(j, suggested)),
            if (back.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Coming back', style: textTheme.titleSmall),
              for (final j in back) _JourneyTile(journey: j),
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
  const _JourneyTile({required this.journey, this.suggested = false});

  final TransitJourney journey;
  final bool suggested;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fare = journey.fareInr;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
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
              if (suggested)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Suggested',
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
