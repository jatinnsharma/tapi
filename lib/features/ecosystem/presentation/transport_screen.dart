import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../planner/domain/trip_extras.dart';
import '../../planner/domain/trip_leg.dart';
import '../../auth/application/auth_service.dart';
import '../../transit/data/transit_reports_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/transit_report.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../../transit/presentation/any_place_transport.dart';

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
      appBar: AppBar(title: const Text('Getting around')),
      body: indexAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('Could not load the timetable.')),
        data: (index) => index.isEmpty
            ? ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: const [AnyPlaceTransport()],
              )
            : _body(context, index),
      ),
    );
  }

  Widget _body(BuildContext context, TransitIndex index) {
    final stops = index.stops.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final from = _fromId == null ? null : index.stop(_fromId!);
    final to = _toId == null ? null : index.stop(_toId!);
    final cameForRoute =
        widget.initialFromId != null || widget.initialToId != null;
    var journeys = from == null || to == null
        ? const <TransitJourney>[]
        : index.journeys(from.id, to.id, limit: cameForRoute ? 60 : 12);
    if (cameForRoute) {
      // They tapped a direct bus: those first, not one with changes that
      // happens to leave earlier.
      journeys = [
        ...journeys.where((j) => j.changes == 0),
        ...journeys.where((j) => j.changes > 0),
      ].take(12).toList();
    }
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
        // Any place first; unless a bus was tapped, whose times come first.
        if (!cameForRoute) ...[
          const AnyPlaceTransport(),
          const Divider(height: 40),
        ],
        Text('Bus timetables', style: textTheme.titleMedium),
        const SizedBox(height: 8),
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
        if (cameForRoute) ...[
          const Divider(height: 40),
          const AnyPlaceTransport(),
        ],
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
            if (!trip.isShuttle) _ReportLine(trip: trip),
          ],
        ],
      ),
    );
  }
}

/// What travellers said about this bus lately, and "Did it run?" to add a
/// report. Hidden without Firebase.
class _ReportLine extends ConsumerWidget {
  const _ReportLine({required this.trip});

  final TransitTrip trip;

  String get _key =>
      '${trip.service.id}|${trip.from.id}|${toClockString(trip.departs)}';

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(transitReportsRepositoryProvider);
    final uid = ref.read(authStateProvider).value?.uid;
    if (repo == null) return;
    if (uid == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Sign in to report on a bus.')),
      );
      return;
    }
    final status = await showModalBottomSheet<TransitReportStatus>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                '${formatClock(trip.departs)} from ${trip.from.town} today',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final s in TransitReportStatus.values)
              ListTile(
                title: Text(s.label),
                onTap: () => Navigator.of(context).pop(s),
              ),
          ],
        ),
      ),
    );
    if (status == null || !context.mounted) return;
    String? actual;
    if (status == TransitReportStatus.late ||
        status == TransitReportStatus.changed) {
      final picked = await showTimePicker(
        context: context,
        helpText: 'When did it leave?',
        initialTime: TimeOfDay(
          hour: (trip.departs % 1440) ~/ 60,
          minute: trip.departs % 60,
        ),
      );
      if (picked == null) return;
      actual = toClockString(picked.hour * 60 + picked.minute);
    }
    try {
      await repo.submit(
        TransitReport(
          serviceId: trip.service.id,
          stopId: trip.from.id,
          date: reportDate(DateTime.now()),
          scheduled: toClockString(trip.departs),
          status: status,
          actual: actual,
          uid: uid,
        ),
      );
      ref.invalidate(transitReportsProvider(_key));
      messenger.showSnackBar(
        const SnackBar(content: Text('Thanks! Other travellers will see it.')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not send the report. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(transitReportsRepositoryProvider) == null) {
      return const SizedBox.shrink();
    }
    final reports = ref.watch(transitReportsProvider(_key)).value ?? const [];
    final summary = summarizeReports(reports, today: DateTime.now());
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            summary ?? 'No reports yet',
            style: textTheme.bodySmall?.copyWith(color: AppTheme.inkMuted),
          ),
        ),
        TextButton(
          onPressed: () => _report(context, ref),
          child: const Text('Did it run?'),
        ),
      ],
    );
  }
}
