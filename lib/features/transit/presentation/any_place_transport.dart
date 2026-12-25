import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../explore/data/place_search_service.dart';
import '../../explore/domain/search_result.dart';
import '../data/transit_repository.dart';
import 'nearby_hubs_section.dart';
import 'travel_modes_card.dart';

/// "Anywhere in India": type two places and see how to travel between them:
/// the trains, flights and buses the app knows, the stands, stations and
/// airports at the other end (and which are on the way back), and live times
/// for the rest.
class AnyPlaceTransport extends ConsumerStatefulWidget {
  const AnyPlaceTransport({super.key});

  @override
  ConsumerState<AnyPlaceTransport> createState() => _AnyPlaceTransportState();
}

class _AnyPlaceTransportState extends ConsumerState<AnyPlaceTransport>
    with AutomaticKeepAliveClientMixin {
  final _from = TextEditingController();
  final _to = TextEditingController();
  bool _searching = false;
  String? _problem;
  SearchResult? _start;
  SearchResult? _end;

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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final text = Theme.of(context).textTheme;
    final start = _start;
    final end = _end;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Anywhere in India', style: text.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Bus stands, stations, airports, shared taxis, ferries and ropeways '
          'near any place.',
          style: text.bodyMedium?.copyWith(color: AppTheme.inkMuted),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('any-place-to'),
          controller: _to,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Going to',
            hintText: 'e.g. Munnar, Majuli, Auli',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('any-place-from'),
          controller: _from,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: const InputDecoration(
            labelText: 'From (optional)',
            hintText: 'e.g. Bengaluru',
          ),
        ),
        const SizedBox(height: 12),
        AppButton(
          label: _searching ? 'Searching…' : 'Show ways to travel',
          icon: Icons.search_rounded,
          onPressed: _searching ? null : _search,
        ),
        if (_problem case final problem?) ...[
          const SizedBox(height: 8),
          Text(problem, style: text.bodyMedium),
        ],
        if (end != null) ...[
          const SizedBox(height: 16),
          // Which one was found: several towns share a name.
          for (final r in [?start, end])
            Text(
              '${r.title} · ${r.subtitle}',
              style: text.bodySmall?.copyWith(color: AppTheme.inkMuted),
            ),
          const SizedBox(height: 12),
          if (start != null) ...[
            TravelModesSection(from: start.title, to: end.title),
            const SizedBox(height: 16),
          ],
          NearbyHubsSection(
            key: ValueKey('${start?.title}-${end.title}'),
            place: end.title,
            at: end.location,
            home: start?.location,
            homeName: start?.title,
            busStopKnown:
                ref
                    .watch(transitIndexProvider)
                    .value
                    ?.nearestStop(end.location, maxKm: 5) !=
                null,
          ),
        ],
      ],
    );
  }
}
