import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../planner/domain/trip_extras.dart';
import '../../planner/domain/trip_leg.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';

/// Bus timetable search: pick where from and where to, see every bus with
/// its time, boarding point and fare, from the bundled timetable (so it
/// works offline in the hills).
class TransportScreen extends ConsumerStatefulWidget {
  const TransportScreen({super.key, this.initialFromId, this.initialToId});

  final String? initialFromId;
  final String? initialToId;

  @override
  ConsumerState<TransportScreen> createState() => _TransportScreenState();
}

class _TransportScreenState extends ConsumerState<TransportScreen> {
  // Chandigarh to Kalpa: the route the timetable starts with.
  late String? _fromId = widget.initialFromId ?? 'chandigarh-isbt-43';
  late String? _toId = widget.initialToId ?? 'kalpa';

  void _swap() => setState(() {
    final from = _fromId;
    _fromId = _toId;
    _toId = from;
  });

  Future<void> _openHrtc() async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(hrtcUrl, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the link.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final indexAsync = ref.watch(transitIndexProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Buses')),
      body: indexAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('Could not load the timetable.')),
        data: (index) => index.isEmpty
            ? const Center(child: Text('No timetable on this phone yet.'))
            : _body(context, index),
      ),
    );
  }

  Widget _body(BuildContext context, TransitIndex index) {
    final stops = index.stops.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final from = _fromId == null ? null : index.stop(_fromId!);
    final to = _toId == null ? null : index.stop(_toId!);
    final journeys = from == null || to == null
        ? const <TransitJourney>[]
        : index.journeys(from.id, to.id, limit: 12);
    final textTheme = Theme.of(context).textTheme;

    DropdownButtonFormField<String> picker(
      String label,
      String? value,
      ValueChanged<String?> onChanged,
    ) {
      return DropdownButtonFormField<String>(
        // A new key when the value changes from outside (swap), since the
        // field only reads its initial value once.
        key: ValueKey('$label-$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final s in stops)
            DropdownMenuItem(value: s.id, child: Text(s.name)),
        ],
        onChanged: onChanged,
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                children: [
                  picker('From', _fromId, (v) => setState(() => _fromId = v)),
                  const SizedBox(height: 8),
                  picker('To', _toId, (v) => setState(() => _toId = v)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Swap',
              icon: const Icon(Icons.swap_vert_rounded),
              onPressed: _swap,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (from != null && to != null && from.id == to.id)
          const Text('Pick two different places.')
        else if (journeys.isEmpty)
          Text(
            'No bus listed between these yet. Ask at the bus stand, or check HRTC.',
            style: textTheme.bodyMedium?.copyWith(color: AppTheme.inkMuted),
          )
        else
          for (final j in journeys) _JourneyCard(journey: j),
        if (from != null && from.boardingPoints.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Where to board in ${from.town}', style: textTheme.titleSmall),
          for (final point in from.boardingPoints)
            Text('• $point', style: textTheme.bodyMedium),
        ],
        const SizedBox(height: 16),
        Text(
          index.disclaimer ??
              'Timings from public listings; confirm before you travel.',
          style: textTheme.bodySmall?.copyWith(color: AppTheme.inkMuted),
        ),
        if (index.checkedOn != null)
          Text(
            'Last checked ${index.checkedOn}.',
            style: textTheme.bodySmall?.copyWith(color: AppTheme.inkMuted),
          ),
        const SizedBox(height: 12),
        AppButton.secondary(
          label: 'Check & book on HRTC',
          icon: Icons.open_in_new,
          onPressed: _openHrtc,
        ),
      ],
    );
  }
}

class _JourneyCard extends StatelessWidget {
  const _JourneyCard({required this.journey});

  final TransitJourney journey;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fare = journey.fareInr;
    return SoftCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.directions_bus_rounded, color: AppTheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${formatClock(journey.departs)} → ${formatClock(journey.arrives)}',
                  style: textTheme.titleMedium,
                ),
              ),
              Text(
                fare == null ? formatDuration(journey.totalMinutes) : formatRupees(fare),
                style: textTheme.titleMedium?.copyWith(color: AppTheme.primary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${formatDuration(journey.totalMinutes)}'
            '${journey.changes == 0 ? ' · direct' : ' · ${journey.changes} change${journey.changes == 1 ? '' : 's'}'}',
            style: textTheme.labelMedium?.copyWith(color: AppTheme.inkMuted),
          ),
          for (final (i, trip) in journey.trips.indexed) ...[
            const SizedBox(height: 6),
            Text(
              '${i == 0 ? '' : 'Then '}${trip.service.title}',
              style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text(
              '${trip.from.town} ${formatClock(trip.departs)} → '
              '${trip.to.town} ${formatClock(trip.arrives)}'
              '${trip.isShuttle && trip.frequencyLabel != null ? ' · ${trip.frequencyLabel}' : ''}',
              style: textTheme.bodySmall,
            ),
            Text(
              'Board at ${trip.boardingPoint}'
              '${trip.fareInr == null ? '' : ' · ${formatRupees(trip.fareInr!)}'}'
              '${trip.service.approximate ? ' · time approximate' : ''}',
              style: textTheme.bodySmall?.copyWith(color: AppTheme.inkMuted),
            ),
            if (trip.service.notes != null)
              Text(
                trip.service.notes!,
                style: textTheme.bodySmall?.copyWith(color: AppTheme.inkMuted),
              ),
          ],
        ],
      ),
    );
  }
}
