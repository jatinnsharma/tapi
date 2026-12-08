import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../data/route_modes_repository.dart';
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
  });

  final String from;
  final String to;
  final DateTime? day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = (from: from, to: to, day: day);
    final modes = ref.watch(travelModesProvider(query));
    return switch (modes) {
      AsyncData(:final value?) => TravelModesCard(modes: value),
      _ => const SizedBox.shrink(),
    };
  }
}

IconData travelModeIcon(TravelMode mode) => switch (mode) {
  TravelMode.bus => Icons.directions_bus_rounded,
  TravelMode.train => Icons.train_rounded,
  TravelMode.flight => Icons.flight_rounded,
  TravelMode.taxi => Icons.local_taxi_rounded,
  TravelMode.jeep => Icons.airport_shuttle_rounded,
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
  const TravelModesCard({super.key, required this.modes});

  final TravelModes modes;

  @override
  State<TravelModesCard> createState() => _TravelModesCardState();
}

class _TravelModesCardState extends State<TravelModesCard> {
  TravelMode? _mode;
  JourneySort _sort = JourneySort.fastest;
  bool _whyOpen = false;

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
    final onlyTaxi = modes.modes.every((m) => m == TravelMode.taxi);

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
                avatar: Icon(travelModeIcon(mode), size: 18),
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
        if (suggested != null) _JourneyCard(option: suggested),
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
              child: _JourneyCard(option: option),
            ),
        ],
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
  const _JourneyCard({required this.option});

  final JourneyOption option;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final fare = journeyFare(option);

    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (option.suggested)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Suggested',
                  style: text.labelSmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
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
              if (option.transfers > 0)
                '${option.transfers} '
                    '${option.transfers == 1 ? 'change' : 'changes'}',
            ].join(' · '),
            style: text.bodyMedium?.copyWith(
              color: AppColors.of(context).textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final leg in option.legs) _LegRow(leg: leg),
        ],
      ),
    );
  }
}

class _LegRow extends StatelessWidget {
  const _LegRow({required this.leg});

  final JourneyLeg leg;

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
      if (leg.roadKm case final km? when leg.mode == TravelMode.taxi)
        '${km.round()} km',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(travelModeIcon(leg.mode), size: 20, color: muted),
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
                if (leg.snowRisk || leg.approximate)
                  Wrap(
                    spacing: 6,
                    children: [
                      if (leg.snowRisk)
                        const _Warning(
                          icon: Icons.ac_unit_rounded,
                          label: 'Snow often cancels this in winter',
                        ),
                      if (leg.approximate && leg.mode != TravelMode.taxi)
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
          else if (leg.mode == TravelMode.taxi)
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
