import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../../core/theme/ticket.dart';
import '../../explore/data/place_search_service.dart';
import '../../explore/domain/search_result.dart';
import '../data/route_modes_repository.dart';
import '../data/transit_repository.dart';
import 'nearby_hubs_section.dart';
import 'travel_modes_card.dart';
import 'ways_there_card.dart';

/// "Anywhere in India": type two places and see how to travel between them:
/// the trains, flights and buses the app knows, the stands, stations and
/// airports at the other end (and which are on the way back), and live times
/// for the rest.
class AnyPlaceTransport extends ConsumerStatefulWidget {
  const AnyPlaceTransport({super.key, this.initialTo});

  /// Looked up at once, from a page about that place.
  final String? initialTo;

  @override
  ConsumerState<AnyPlaceTransport> createState() => _AnyPlaceTransportState();
}

class _AnyPlaceTransportState extends ConsumerState<AnyPlaceTransport>
    with AutomaticKeepAliveClientMixin {
  final _from = TextEditingController();
  late final _to = TextEditingController(text: widget.initialTo);
  bool _searching = false;
  String? _problem;
  SearchResult? _start;
  SearchResult? _end;

  /// The day of travel; roads and flights change with it.
  DateTime _day = DateUtils.dateOnly(DateTime.now());

  Future<void> _pickDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Day of travel',
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialTo?.trim().isNotEmpty ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search();
      });
    }
  }

  /// Scrolling down to the timetables and back keeps the places typed.
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final from = _from.text.trim();
    final to = _to.text.trim();
    if (to.isEmpty || _searching) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _problem = null;
    });
    Future<SearchResult?> find(String name) =>
        ref.read(namedTownProvider(name).future);
    try {
      final end = await find(to);
      final start = from.isEmpty ? null : await find(from);
      if (!mounted) return;
      setState(() {
        _end = end;
        _start = start;
        _problem = end == null
            ? 'Couldn\'t find "$to". Check the spelling.'
            : from.isNotEmpty && start == null
            ? 'Couldn\'t find "$from". Check the spelling.'
            : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _problem = 'Couldn\'t search. Check your internet connection.',
      );
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// Whether the app has its own buses, trains and flights for the journey.
  bool _timetabled(String from, String to) =>
      ref
          .watch(
            travelModesProvider((from: from, to: to, day: _day, budget: null)),
          )
          .value !=
      null;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final text = Theme.of(context).textTheme;
    final start = _start;
    final end = _end;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'Anywhere in India',
          subtitle: 'What runs on your day, and where to catch it',
          padding: EdgeInsets.only(bottom: 12),
        ),
        TicketCard(
          children: [
            TicketField(
              key: const ValueKey('any-place-to'),
              controller: _to,
              label: 'Going to',
              hint: 'e.g. Munnar, Majuli, Auli',
              icon: Icons.location_on_rounded,
              textInputAction: TextInputAction.next,
            ),
            TicketField(
              key: const ValueKey('any-place-from'),
              controller: _from,
              label: 'From (optional)',
              hint: 'e.g. Bengaluru',
              icon: Icons.trip_origin,
              feature: FeatureTint.travel,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
            ),
            TicketRow(
              key: const ValueKey('any-place-day'),
              label: 'Day of travel',
              value: DateFormat('EEE d MMM').format(_day),
              icon: Icons.event_outlined,
              onTap: _pickDay,
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppButton(
          label: _searching ? 'Searching…' : 'Show ways to travel',
          icon: Icons.search_rounded,
          expand: true,
          onPressed: _searching ? null : _search,
        ),
        if (_problem case final problem?) ...[
          const SizedBox(height: 10),
          StatusBanner(kind: StatusKind.warning, title: problem),
        ],
        if (end == null && _problem == null) ...[
          const SizedBox(height: 18),
          for (final (icon, tint, line) in const [
            (
              Icons.commute_rounded,
              FeatureTint.travel,
              'Buses, trains, flights and shared taxis, with prices where '
                  'they are known',
            ),
            (
              Icons.ac_unit_rounded,
              FeatureTint.map,
              'Roads shut by snow or rain on that day, and how to go instead',
            ),
            (
              Icons.near_me_outlined,
              FeatureTint.plan,
              'The nearest stands, stations and airports, also on the way '
                  'back',
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  FeatureIcon(icon: icon, feature: tint, size: 40),
                  const SizedBox(width: 12),
                  Expanded(child: Text(line, style: text.bodyMedium)),
                ],
              ),
            ),
        ],
        if (end != null) ...[
          const SizedBox(height: 16),
          // Which one was found: several towns share a name.
          for (final r in [?start, end])
            Text(
              '${r.title} · ${r.subtitle}',
              style: text.bodySmall?.copyWith(
                color: AppColors.of(context).textSecondary,
              ),
            ),
          const SizedBox(height: 12),
          if (start != null) ...[
            SoftCard(
              radius: AppRadius.lg,
              margin: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WaysThereCard(
                    fromName: start.title,
                    from: start.location,
                    toName: end.title,
                    to: end.location,
                    toState: end.state ?? end.subtitle,
                    day: _day,
                    newsOnly: _timetabled(start.title, end.title),
                  ),
                  TravelModesSection(
                    from: start.title,
                    to: end.title,
                    day: _day,
                  ),
                ],
              ),
            ),
          ],
          SoftCard(
            radius: AppRadius.lg,
            child: NearbyHubsSection(
              key: ValueKey('${start?.title}-${end.title}'),
              place: end.title,
              at: end.location,
              home: start?.location,
              homeName: start?.title,
              day: _day,
              busStopKnown:
                  ref
                      .watch(transitIndexProvider)
                      .value
                      ?.nearestStop(end.location, maxKm: 5) !=
                  null,
            ),
          ),
        ],
      ],
    );
  }
}
