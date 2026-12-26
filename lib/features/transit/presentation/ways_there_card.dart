import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../data/ways_there_repository.dart';
import '../domain/flights.dart';
import '../domain/travel_areas.dart';
import '../domain/ways_there.dart';

/// Flight search with the two cities filled in; the traveller picks the date
/// and books on the airline's own site.
Uri flightSearchUrl(String from, String to, DateTime? day) =>
    Uri.https('www.google.com', '/travel/flights', {
      'q':
          'Flights from $from to $to'
          '${day == null ? '' : ' on ${DateFormat('yyyy-MM-dd').format(day)}'}',
    });

/// How to get from one town to another on a date, anywhere in India: what's
/// shut that day and why, where flights go from, and rest, permits and spare
/// days. Buses are never offered when they don't run. With [newsOnly] the
/// open road is left to the timetable shown beside it.
class WaysThereCard extends ConsumerWidget {
  const WaysThereCard({
    super.key,
    required this.fromName,
    required this.from,
    required this.toName,
    required this.to,
    this.toState,
    this.day,
    this.goingHome = false,
    this.newsOnly = false,
    this.brief = false,
  });

  final String fromName;
  final LatLng from;
  final String toName;
  final LatLng to;
  final String? toState;

  /// The day of travel; null means no date yet, so today's season.
  final DateTime? day;

  /// The journey home, away from what may be shut.
  final bool goingHome;
  final bool newsOnly;

  /// Only what's shut and the first way, for the planner's form.
  final bool brief;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final areas = ref.watch(travelAreasProvider).value;
    final flights = ref.watch(flightNetworkProvider).value;
    if (areas == null || flights == null) return const SizedBox.shrink();
    final on = day ?? DateTime.now();
    final ways = waysThere(
      areas,
      flights,
      from,
      to,
      on,
      toName: toName,
      toState: toState,
      anyDay: day == null,
    );
    if (newsOnly && !ways.hasNews && ways.restDays == 0) {
      return const SizedBox.shrink();
    }
    return WaysThereView(
      ways: ways,
      goingHome: goingHome,
      network: flights,
      fromName: fromName,
      toName: toName,
      dateKnown: day != null,
      newsOnly: newsOnly,
      brief: brief,
    );
  }
}

class WaysThereView extends StatelessWidget {
  const WaysThereView({
    super.key,
    required this.ways,
    required this.network,
    required this.fromName,
    required this.toName,
    this.goingHome = false,
    this.dateKnown = true,
    this.newsOnly = false,
    this.brief = false,
  });

  final WaysThere ways;
  final bool goingHome;
  final FlightNetwork network;
  final String fromName;
  final String toName;
  final bool dateKnown;
  final bool newsOnly;
  final bool brief;

  String get _when => dateKnown
      ? 'on ${DateFormat('EEE d MMM').format(ways.day)}'
      : 'in ${DateFormat('MMMM').format(ways.day)}';

  /// What can't be used, as a heading; null when the road is fine.
  String? get _shutTitle {
    final area = goingHome
        ? 'from ${ways.road.blockedBy?.name ?? fromName}'
        : 'to ${ways.road.blockedBy?.name ?? toName}';
    return switch (ways.road.state) {
      WayState.none => 'No road $area: go by air or ship',
      WayState.shut => 'No buses or road $area $_when',
      WayState.maybe when ways.road.buses == WayState.shut =>
        'No buses $area $_when, and don\'t count on the road',
      WayState.maybe => 'The road $area may be shut $_when',
      WayState.slow => 'Snow or rain can shut the road $area',
      WayState.open when !ways.busesRun =>
        ways.road.buses == WayState.maybe
            ? 'Buses may not run $_when'
            : 'No buses $_when',
      WayState.open when ways.road.notes.isNotEmpty => 'One way is shut $_when',
      WayState.open => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final title = _shutTitle;
    // With a timetable beside it, flights only matter when the road doesn't
    // do.
    final showWays = !newsOnly || !ways.road.usable;
    final flights = !showWays
        ? const <FlightWay>[]
        : brief
        ? ways.flights.take(2)
        : ways.flights;
    final roadRow = showWays && ways.road.usable;
    return Column(
      key: const ValueKey('ways-there'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          StatusBanner(
            kind:
                ways.road.state.index >= WayState.maybe.index || !ways.busesRun
                ? StatusKind.warning
                : StatusKind.info,
            title: title,
            message: [
              for (final note in ways.road.notes) '• $note',
              if (!ways.busesRun && ways.road.blockedBy?.busNote != null)
                '• ${ways.road.blockedBy!.busNote}',
            ].join('\n'),
          ),
          const SizedBox(height: 8),
        ],
        for (final closed in ways.closed) ...[
          StatusBanner(
            kind: StatusKind.warning,
            title: 'Closed $_when',
            message: closed,
          ),
          const SizedBox(height: 8),
        ],
        if (ways.flyFirst || !ways.road.usable) ...[
          for (final f in flights) _flight(context, f),
          if (roadRow) _road(context),
        ] else ...[
          if (roadRow) _road(context),
          for (final f in flights) _flight(context, f),
        ],
        for (final ship in ways.road.other)
          _WayRow(
            icon: Icons.directions_boat_rounded,
            title: ship.split(': ').first,
            lines: [ship.split(': ').skip(1).join(': ')],
          ),
        if (showWays && ways.flights.isEmpty && !ways.road.usable)
          Text(
            'No flight on the list gets near $toName. Ask locally before you '
            'plan this trip.',
            style: text.bodyMedium,
          ),
        if (flights.isNotEmpty && !goingHome) ..._airportsLine(context),
        if (ways.restDays > 0)
          _Note(
            icon: Icons.airline_seat_flat_rounded,
            text:
                'Rest for the first ${ways.restDays} days: '
                '${ways.area?.restNote ?? 'the height needs getting used to.'}',
          ),
        if (!brief) ...[
          if (ways.spareDay case final spare?)
            _Note(icon: Icons.event_available_rounded, text: spare),
          for (final p in ways.permits)
            _Note(icon: Icons.badge_outlined, text: p),
        ],
        if (flights.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton.tertiary(
              key: const ValueKey('flight-search'),
              label: 'Flight times and fares',
              icon: Icons.open_in_new_rounded,
              onPressed: () {
                final f = ways.flight ?? ways.flights.first;
                launchUrl(
                  flightSearchUrl(
                    f.from.city.split(' (').first,
                    f.to.city.split(' (').first,
                    dateKnown ? ways.day : null,
                  ),
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
          ),
          MutedText(
            'Routes from the airports\' lists'
            '${network.asOf == null ? '' : ', read ${DateFormat('d MMM yyyy').format(network.asOf!)}'}. '
            'Hours are rough. Airlines change flights: check before you book.',
            small: true,
          ),
        ],
      ],
    );
  }

  Widget _flight(BuildContext context, FlightWay f) {
    final suggested = ways.flyFirst && f == ways.flight;
    String access(Airport a, double km, double hours, String place) => km < 25
        ? ''
        : '${a.city} airport is ${roughHoursText(hours)} from $place.';
    return _WayRow(
      key: ValueKey('fly-${f.from.id}-${f.via?.id ?? ''}-${f.to.id}'),
      icon: Icons.flight_rounded,
      title: f.route,
      tag: suggested ? 'Suggested' : null,
      lines: [
        f.stops(ways.day),
        f.dayText(ways.day),
        '${_capital(roughHoursText(f.hours))} door to door.',
        access(f.from, f.fromKm, f.fromHours, fromName),
        access(f.to, f.toKm, f.toHours, toName),
      ],
    );
  }

  Widget _road(BuildContext context) => _WayRow(
    key: const ValueKey('way-road'),
    icon: ways.busesRun
        ? Icons.directions_bus_rounded
        : Icons.local_taxi_rounded,
    title: ways.busesRun ? 'Train, bus or car' : 'Taxi or your own car',
    tag: ways.flyFirst ? null : 'Suggested',
    lines: ['${_capital(roughHoursText(ways.groundHours))}, roughly.'],
  );

  /// "Direct flights to Leh also go from Delhi, Jammu and Srinagar."
  List<Widget> _airportsLine(BuildContext context) {
    final to = ways.flights.first.to;
    final all = network.directFrom(to.id, ways.day.month);
    if (all.isEmpty) return const [];
    final cities = {for (final a in all) a.city.split(' (').first}.toList();
    const most = 12;
    final shown = cities.length <= most
        ? cities.join(', ')
        : [
            for (final a in all)
              if (network.isBig(a.id)) a.city.split(' (').first,
          ].take(most).join(', ');
    return [
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          key: const ValueKey('direct-from'),
          cities.length <= most
              ? 'Direct flights to ${to.city} go from: $shown.'
              : 'Direct flights to ${to.city} go from ${cities.length} '
                    'cities, among them $shown.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    ];
  }

  static String _capital(String s) => s[0].toUpperCase() + s.substring(1);
}

class _WayRow extends StatelessWidget {
  const _WayRow({
    super.key,
    required this.icon,
    required this.title,
    required this.lines,
    this.tag,
  });

  final IconData icon;
  final String title;
  final List<String> lines;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FeatureIcon(icon: icon, feature: FeatureTint.travel, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                if (tag case final tag?)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Tag(tag, tone: TagTone.brand),
                  ),
                for (final line in lines)
                  if (line.isNotEmpty) MutedText(line),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: AppColors.of(context).textSecondary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}
