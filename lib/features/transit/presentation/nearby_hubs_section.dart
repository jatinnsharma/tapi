import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../data/nearby_hubs_service.dart';
import '../data/ways_there_repository.dart';
import '../domain/nearby_hubs.dart';
import '../domain/travel_areas.dart';

IconData hubIcon(HubType type) => switch (type) {
  HubType.bus => Icons.directions_bus_rounded,
  HubType.taxi => Icons.airport_shuttle_rounded,
  HubType.train => Icons.train_rounded,
  HubType.flight => Icons.flight_rounded,
  HubType.metro => Icons.subway_rounded,
  HubType.ferry => Icons.directions_boat_rounded,
  HubType.ropeway => Icons.cable_rounded,
};

/// Live buses, trains and flights from [from] to [to] on Google Maps: for
/// the times and fares the app doesn't have.
Uri liveTransitUrl(String from, String to) => Uri.https(
  'www.google.com',
  '/maps/dir/',
  {'api': '1', 'origin': from, 'destination': to, 'travelmode': 'transit'},
);

/// "Where to catch transport near Munnar": the nearest bus stand, railway
/// station and airport, and taxi stands, ferries or ropeways where buses
/// don't go, for any place in India. With [home], each says whether it's on
/// the way home, and a stand the wrong way is pointed out.
class NearbyHubsSection extends ConsumerWidget {
  const NearbyHubsSection({
    super.key,
    required this.place,
    required this.at,
    this.home,
    this.homeName,
    this.busStopKnown = false,
    this.brief = false,
    this.day,
  });

  final String place;
  final LatLng at;
  final LatLng? home;
  final String? homeName;

  /// The app's own timetable has a stop here, so the map lacking a bus stand
  /// doesn't mean buses don't come.
  final bool busStopKnown;

  /// Only the nearest of each kind, for Home.
  final bool brief;

  /// The day of travel, for leaving out what doesn't run then; today when
  /// not given.
  final DateTime? day;

  /// [hubs] without the ones no use on the day: stations and airports past a
  /// shut road, bus stands when no bus goes home, boats stopped for the
  /// season.
  List<NearbyHub> _usable(List<NearbyHub> hubs, TravelAreas areas) {
    final on = day ?? DateTime.now();
    final noBus =
        home != null &&
        areas.roadBetween(at, home!, on).buses.index >= WayState.shut.index;
    final noBoat = areas.areas.any(
      (a) =>
          a.contains(at) &&
          a.gates.any(
            (g) => g.by == 'ferry' && g.stateOn(on) == WayState.shut,
          ),
    );
    return [
      for (final h in hubs)
        if (!(h.type == HubType.bus && noBus) &&
            !(h.type == HubType.ferry && noBoat) &&
            !areas.roadBetween(at, h.location, on).cutOff)
          h,
    ];
  }

  /// Whether the way home is by road or rail that day. If not, "on your way
  /// home" means nothing for a taxi stand.
  bool _byRoad(TravelAreas areas) =>
      home == null ||
      areas.roadBetween(at, home!, day ?? DateTime.now()).usable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final areas = ref.watch(travelAreasProvider).value ?? TravelAreas.empty;
    final query = hubsQuery(at, home: home);
    final hubs = ref.watch(nearbyHubsProvider(query));
    final text = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('nearby-hubs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Where to catch transport near $place', style: text.titleSmall),
        const SizedBox(height: 6),
        ...switch (hubs) {
          AsyncData(:final value) => _found(
            context,
            _usable(value, areas),
            ref.watch(hubCatalogProvider).value?.asOf,
            byRoad: _byRoad(areas),
            // Left out above, so "no bus stand is on the map" would be wrong.
            stopKnown:
                busStopKnown ||
                value.any((h) => h.type == HubType.bus) &&
                    !_usable(value, areas).any((h) => h.type == HubType.bus),
          ),
          AsyncError() => const [
            MutedText('Could not read the stands and stations.'),
          ],
          _ => [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: MutedText(
                'Looking for bus stands, stations and airports…',
              ),
            ),
          ],
        },
        if (homeName case final to?)
          AppButton.tertiary(
            key: const ValueKey('live-times'),
            label: 'Live times: $place to $to',
            icon: Icons.open_in_new_rounded,
            onPressed: () => launchUrl(
              liveTransitUrl(place, to),
              mode: LaunchMode.externalApplication,
            ),
          ),
      ],
    );
  }

  List<Widget> _found(
    BuildContext context,
    List<NearbyHub> hubs,
    DateTime? asOf, {
    required bool byRoad,
    required bool stopKnown,
  }) {
    if (hubs.isEmpty) {
      return [
        MutedText(
          'No bus stand, station or airport is on the map near $place. Ask '
          'your stay how people reach it.',
        ),
      ];
    }
    final wrong = byRoad ? wrongWayHub(hubs) : null;
    final stretch = stopKnown ? null : lastStretchAdvice(place, hubs);
    // Going home, one further off may still be the one on the way.
    final ordered = usefulFirst(hubs, trim: home == null);
    return [
      if (wrong != null) ...[
        StatusBanner(
          kind: StatusKind.info,
          title: '${wrong.skip.name} is the wrong way',
          message: wrongWayText(wrong.skip, wrong.use, homeName ?? 'home'),
        ),
        const SizedBox(height: 8),
      ],
      if (stretch != null) ...[
        Text(stretch, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 4),
      ],
      for (final h in brief
          ? {for (final h in ordered.reversed) h.type: h}.values.toList().reversed
          : ordered)
        _HubRow(hub: h, byRoad: byRoad),
      const SizedBox(height: 4),
      MutedText(
        'From OpenStreetMap'
        '${asOf == null ? '' : ' (${DateFormat('MMMM yyyy').format(asOf)})'}, '
        'which can miss small stands. It has no times or fares: check them '
        'live, or ask there.',
        small: true,
      ),
    ];
  }
}

/// "Going to Chandigarh, Reckong Peo adds about 48 km. Tapri is on your
/// road: ask there first for a bus."
String wrongWayText(NearbyHub skip, NearbyHub use, String home) =>
    'Going to $home, it adds about ${skip.detourKm!.round()} km. '
    '${use.name} (${use.distanceText.toLowerCase()}) is on your road: check '
    'for a ${use.type == HubType.train ? 'train' : 'bus'} from there first.';

class _HubRow extends StatelessWidget {
  const _HubRow({required this.hub, this.byRoad = true});

  final NearbyHub hub;

  /// The way home is by road or rail.
  final bool byRoad;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final way = switch (byRoad ? hub.onTheWay : null) {
      true => 'on your way home',
      false => '${hub.detourKm!.round()} km out of your way home',
      null => null,
    };
    return Padding(
      key: ValueKey('hub-${hub.type.name}-${hub.name}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FeatureIcon(
            icon: hubIcon(hub.type),
            feature: FeatureTint.travel,
            size: 36,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(hub.name, style: text.titleSmall),
                MutedText(
                  [
                    if (hub.named) hub.kind,
                    hub.distanceText,
                    ?way,
                    if (hub.maybeNoFlights)
                      'air force field, may have no passenger flights'
                    else if (hub.type == HubType.flight)
                      'check flights run',
                  ].join(' · '),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
