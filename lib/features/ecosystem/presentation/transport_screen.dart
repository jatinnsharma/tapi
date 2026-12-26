import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../../core/theme/ticket.dart';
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
  const TransportScreen({
    super.key,
    this.initialFromId,
    this.initialToId,
    this.initialPlace,
  });

  final String? initialFromId;
  final String? initialToId;

  /// A place to show the ways to at once ("How to get there" on its page).
  final String? initialPlace;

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
        error: (e, _) => ErrorState(
          error: e,
          onRetry: () => ref.invalidate(transitIndexProvider),
        ),
        data: (index) => index.isEmpty
            ? ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [AnyPlaceTransport(initialTo: widget.initialPlace)],
              )
            : _body(context, index),
      ),
    );
  }

  Widget _body(BuildContext context, TransitIndex index) {
    final stops = index.stops.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    // A link may name a stop the timetable doesn't have (any more).
    TransitStop? stopAt(String? key) =>
        key == null ? null : index.stop(key) ?? index.matchStop(key);
    final from = stopAt(_fromId);
    final to = stopAt(_toId);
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
    final muted = textTheme.bodySmall?.copyWith(
      color: AppColors.of(context).textSecondary,
    );
    final regions = {for (final s in stops) s.region}.join(', ');
    final note = from == null || to == null
        ? 'Pick where from and where to.'
        : from.id == to.id
        ? 'Pick two different places.'
        : journeys.isEmpty
        ? 'No bus listed between these yet. Ask at the bus stand, or check '
              'HRTC.'
        : null;

    DropdownButtonFormField<String> picker(
      String label,
      IconData icon,
      FeatureTint tint,
      String? value,
      ValueChanged<String?> onChanged,
    ) {
      return DropdownButtonFormField<String>(
        // A new key when the value changes from outside (swap), since the
        // field only reads its initial value once.
        key: ValueKey('$label-$value'),
        initialValue: value,
        isExpanded: true,
        hint: Text(
          'Choose a stop',
          style: textTheme.titleMedium?.copyWith(color: muted?.color),
        ),
        style: textTheme.titleMedium,
        decoration: ticketDecoration(
          context,
          label: label,
          icon: icon,
          feature: tint,
        ),
        items: [
          for (final s in stops)
            DropdownMenuItem(value: s.id, child: Text(s.name)),
        ],
        onChanged: onChanged,
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        // Any place first; unless a bus was tapped, whose times come first.
        if (!cameForRoute) ...[
          AnyPlaceTransport(initialTo: widget.initialPlace),
          const SizedBox(height: 28),
        ],
        SectionHeader(
          title: 'Bus timetables',
          subtitle: 'On your phone, so they work with no signal: $regions',
          padding: const EdgeInsets.only(bottom: 12),
        ),
        TicketCard(
          side: IconButton(
            tooltip: 'Swap',
            icon: const Icon(Icons.swap_vert_rounded),
            onPressed: _swap,
          ),
          children: [
            picker(
              'From',
              Icons.trip_origin,
              FeatureTint.travel,
              from?.id,
              (v) => setState(() => _fromId = v),
            ),
            picker(
              'To',
              Icons.location_on_rounded,
              FeatureTint.plan,
              to?.id,
              (v) => setState(() => _toId = v),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(note, style: textTheme.bodyMedium),
          )
        else
          for (final j in journeys)
            _JourneyCard(
              key: ValueKey(
                '${j.departs}-${j.trips.map((t) => t.service.id).join('-')}',
              ),
              journey: j,
            ),
        if (from != null && from.boardingPoints.isNotEmpty)
          SoftCard(
            radius: AppRadius.lg,
            margin: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FeatureIcon(
                  icon: Icons.signpost_outlined,
                  feature: FeatureTint.explore,
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Where to board in ${from.town}',
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      for (final point in from.boardingPoints)
                        Text('• $point', style: textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
        AppButton.secondary(
          label: 'Check & book on HRTC',
          icon: Icons.open_in_new,
          expand: true,
          onPressed: _openHrtc,
        ),
        const SizedBox(height: 12),
        Text(
          index.disclaimer ??
              'Timings from public listings; confirm before you travel.',
          style: muted,
        ),
        if (index.checkedOn != null)
          Text('Last checked ${index.checkedOn}.', style: muted),
        if (cameForRoute) ...[
          const SizedBox(height: 28),
          const AnyPlaceTransport(),
        ],
      ],
    );
  }
}

/// One way to go: when, how long and what it costs, then each bus with where
/// to board. Notes and other travellers' reports are a tap away.
class _JourneyCard extends StatefulWidget {
  const _JourneyCard({super.key, required this.journey});

  final TransitJourney journey;

  @override
  State<_JourneyCard> createState() => _JourneyCardState();
}

class _JourneyCardState extends State<_JourneyCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final journey = widget.journey;
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final fare = journey.fareInr;
    final changes = journey.changes;
    return SoftCard(
      radius: AppRadius.lg,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      onTap: () => setState(() => _open = !_open),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${formatClock(journey.departs)} → '
                  '${formatClock(journey.arrives)}',
                  style: text.titleLarge,
                ),
              ),
              if (fare != null)
                Text(
                  formatRupees(fare),
                  style: text.titleLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            [
              formatDuration(journey.totalMinutes),
              if (changes == 0)
                'direct'
              else
                '$changes change${changes == 1 ? '' : 's'}',
              if (fare == null) 'fare not known',
            ].join(' · '),
            style: text.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 12),
          for (final (i, trip) in journey.trips.indexed)
            _leg(context, trip, last: i == journey.trips.length - 1),
          Center(
            child: Semantics(
              button: true,
              expanded: _open,
              child: AppButton.tertiary(
                label: _open ? 'Less' : 'Notes and reports',
                icon: _open
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                onPressed: () => setState(() => _open = !_open),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _leg(BuildContext context, TransitTrip trip, {required bool last}) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final muted = text.bodySmall?.copyWith(color: colors.textSecondary);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              FeatureIcon(
                icon: trip.isShuttle
                    ? Icons.airport_shuttle_rounded
                    : Icons.directions_bus_rounded,
                feature: FeatureTint.travel,
                size: 32,
              ),
              // On to the next bus.
              if (!last)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: colors.border,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 4 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trip.service.title, style: text.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    '${trip.from.town} ${formatClock(trip.departs)} → '
                    '${trip.to.town} ${formatClock(trip.arrives)}'
                    '${trip.isShuttle && trip.frequencyLabel != null ? ' · ${trip.frequencyLabel}' : ''}',
                    style: text.bodyMedium,
                  ),
                  Text(
                    'Board at ${trip.boardingPoint}'
                    '${trip.fareInr == null ? '' : ' · ${formatRupees(trip.fareInr!)}'}'
                    '${trip.service.approximate ? ' · time approximate' : ''}',
                    style: muted,
                  ),
                  if (_open) ...[
                    if (trip.service.notes case final notes?) ...[
                      const SizedBox(height: 4),
                      Text(notes, style: muted),
                    ],
                    if (!trip.isShuttle) _ReportLine(trip: trip),
                  ],
                ],
              ),
            ),
          ),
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
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.of(context).textSecondary,
            ),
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
