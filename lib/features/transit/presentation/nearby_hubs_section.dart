import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../data/nearby_hubs_service.dart';
import '../domain/nearby_hubs.dart';

const _muted = TextStyle(color: AppTheme.inkMuted, height: 1.35);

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = hubsQuery(at, home: home);
    final hubs = ref.watch(nearbyHubsProvider(query));
    final text = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('nearby-hubs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Where to catch transport near $place', style: text.titleSmall),
        const SizedBox(height: 4),
        ...switch (hubs) {
          AsyncData(:final value) => _found(
            context,
            value,
            ref.watch(hubCatalogProvider).value?.asOf,
          ),
          AsyncError() => const [
            Text('Could not read the stands and stations.', style: _muted),
          ],
          _ => [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Looking for bus stands, stations and airports…',
                style: _muted,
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
    DateTime? asOf,
  ) {
    if (hubs.isEmpty) {
      return [
        Text(
          'No bus stand, station or airport is on the map near $place. Ask '
          'your stay how people reach it.',
          style: _muted,
        ),
      ];
    }
    final wrong = wrongWayHub(hubs);
    final stretch = busStopKnown ? null : lastStretchAdvice(place, hubs);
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
      if (brief)
        for (final type in HubType.values)
          if (hubs.where((h) => h.type == type).firstOrNull case final h?)
            _HubRow(hub: h)
          else
            const SizedBox.shrink()
      else
        for (final h in hubs) _HubRow(hub: h),
      const SizedBox(height: 4),
      Text(
        'From OpenStreetMap'
        '${asOf == null ? '' : ' (${DateFormat('MMMM yyyy').format(asOf)})'}, '
        'which can miss small stands. It has no times or fares: check them '
        'live, or ask there.',
        style: _muted,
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
  const _HubRow({required this.hub});

  final NearbyHub hub;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final way = switch (hub.onTheWay) {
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
          Icon(hubIcon(hub.type), size: 20, color: AppTheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(hub.name, style: text.titleSmall),
                Text(
                  [
                    if (hub.named) hub.kind,
                    hub.distanceText,
                    ?way,
                    if (hub.maybeNoFlights)
                      'air force field, may have no passenger flights'
                    else if (hub.type == HubType.flight)
                      'check flights run',
                  ].join(' · '),
                  style: _muted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
