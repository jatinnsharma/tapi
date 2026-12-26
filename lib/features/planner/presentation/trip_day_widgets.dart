import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/folding.dart';
import '../../../core/theme/scenery.dart';
import '../../locations/presentation/place_thumb.dart';
import '../../map/osm_tiles.dart';
import '../../places/domain/verified_place.dart';
import '../../transit/domain/transit.dart';
import '../../weather/domain/sun_times.dart';
import '../data/emergency_service.dart';
import '../data/trip_cover.dart';
import '../domain/trip_groups.dart';
import '../domain/trip_plan.dart';
import 'stop_actions.dart';
import 'stop_hours.dart';
import 'stop_number_badge.dart';

// The parts of a trip's page: its photo, the strip of days, and what a day
// holds.

/// The photo of where the trip goes, with its name, dates and how long until
/// it starts. Folds into a plain bar as the page scrolls.
class TripPhotoBar extends ConsumerWidget {
  const TripPhotoBar({super.key, required this.plan, this.actions = const []});

  /// Open, without the phone's own status bar.
  static const height = 236.0;

  /// How far the page scrolls before the photo is folded away.
  static const foldsAfter = height - kToolbarHeight;

  final TripPlan plan;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final city = ref.watch(tripCoverProvider(tripCoverKey(plan))).value;
    final dates = tripDates(plan);
    final fmt = DateFormat('EEE d MMM');
    final countdown = tripCountdown(plan, DateTime.now());
    final people = plan.travellerCount;
    return PhotoSliverBar(
      height: height,
      title: plan.destination,
      line: [
        if (dates == null)
          'No dates yet'
        else if (dates.start == dates.end)
          fmt.format(dates.start)
        else
          '${fmt.format(dates.start)} – ${fmt.format(dates.end)}',
        '$people ${people == 1 ? 'person' : 'people'}',
      ].join(' · '),
      photoUrl: city?.imageUrl,
      credit: city?.photoBy,
      label: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (countdown != null)
            PhotoLabel(countdown, icon: Icons.schedule_rounded),
          // Where the trip is kept: a quiet status, not a button.
          plan.cloudSynced
              ? const PhotoLabel('Backed up', icon: Icons.cloud_done_outlined)
              : const PhotoLabel(
                  'Saved on this phone',
                  icon: Icons.smartphone_outlined,
                ),
        ],
      ),
      leading: PhotoIconButton(
        icon: Icons.arrow_back,
        tooltip: 'Back',
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      actions: actions,
    );
  }
}

/// The trip's days side by side, each with its date. The chosen one slides
/// into view.
class DayStrip extends StatefulWidget {
  const DayStrip({
    super.key,
    required this.plan,
    required this.selected,
    required this.onSelected,
  });

  final TripPlan plan;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  State<DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<DayStrip> {
  final _scroll = ScrollController();
  final _chosen = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.selected > 0) _show(Duration.zero);
  }

  @override
  void didUpdateWidget(DayStrip old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _show(AppMotion.base);
  }

  void _show(Duration duration) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tile = _chosen.currentContext?.findRenderObject();
        if (!mounted || tile == null || !_scroll.hasClients) return;
        // Only this strip moves, not the page around it.
        _scroll.position.ensureVisible(
          tile,
          alignment: 0.5,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : duration,
          curve: AppMotion.curve,
        );
      });

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = tripDates(widget.plan)?.start;
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (final (i, day) in widget.plan.days.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            KeyedSubtree(
              key: i == widget.selected ? _chosen : ValueKey('day-$i'),
              child: _DayTile(
                number: i + 1,
                date: start == null
                    ? null
                    : DateTime(start.year, start.month, start.day + i),
                done:
                    day.stops.isNotEmpty &&
                    day.stops.every((s) => s.isCompleted),
                selected: i == widget.selected,
                onTap: () => widget.onSelected(i),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({
    required this.number,
    required this.date,
    required this.done,
    required this.selected,
    required this.onTap,
  });

  final int number;
  final DateTime? date;
  final bool done;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    // The same green as the main button, so the chosen day stands out.
    final fill = selected
        ? (colors.isDark ? scheme.primary : AppTheme.forest)
        : colors.surface;
    final ink = selected ? scheme.onPrimary : colors.textPrimary;
    final quiet = selected ? scheme.onPrimary : colors.textSecondary;
    final day = date;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.card,
          side: BorderSide(color: selected ? fill : colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Day $number',
                        style: day == null
                            ? text.titleSmall?.copyWith(color: ink)
                            : text.bodySmall?.copyWith(color: quiet),
                      ),
                      if (done) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.check_circle_rounded,
                          size: 14,
                          color: quiet,
                          semanticLabel: 'done',
                        ),
                      ],
                    ],
                  ),
                  if (day != null)
                    Text(
                      DateFormat('EEE d MMM').format(day),
                      style: text.titleSmall?.copyWith(color: ink),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the day is about.
class DayHeading extends StatelessWidget {
  const DayHeading({super.key, required this.day});

  final TripDayPlan day;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(day.title, style: text.headlineSmall),
        ),
        if (day.theme != null) ...[
          const SizedBox(height: 2),
          Text(
            day.theme!,
            style: text.bodyLarge?.copyWith(
              color: AppColors.of(context).textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

/// When there is light that day, and where the night is spent. The town can
/// be changed: the way back in the evening is planned to it.
class DayFactsCard extends StatelessWidget {
  const DayFactsCard({
    super.key,
    this.sun,
    this.sleepAt,
    this.sleepOptions = const [],
    this.onSleepAt,
  });

  final SunTimes? sun;
  final TransitStop? sleepAt;

  /// Towns to choose from; with one there is nothing to choose.
  final List<TransitStop> sleepOptions;

  /// A town name, or null for the trip's usual base.
  final ValueChanged<String?>? onSleepAt;

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('h:mm a');
    final light = sun;
    final canChoose = sleepOptions.length > 1 && onSleepAt != null;
    if (light == null && !canChoose) return const SizedBox.shrink();
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          if (light != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (icon, label, at) in [
                    (Icons.wb_sunny_outlined, 'Sunrise', light.sunrise),
                    (
                      Icons.photo_camera_outlined,
                      'Best light from',
                      light.eveningGoldenStart,
                    ),
                    (Icons.nights_stay_outlined, 'Sunset', light.sunset),
                  ])
                    Expanded(
                      child: _Fact(
                        icon: icon,
                        label: label,
                        value: time.format(at),
                      ),
                    ),
                ],
              ),
            ),
          if (light != null && canChoose) const Divider(indent: 16),
          if (canChoose)
            PopupMenuButton<String>(
              tooltip: 'Where you sleep tonight',
              onSelected: (v) => onSleepAt!(v.isEmpty ? null : v),
              itemBuilder: (_) => [
                const PopupMenuItem(value: '', child: Text('Usual base')),
                for (final s in sleepOptions)
                  PopupMenuItem(value: s.town, child: Text(s.town)),
              ],
              child: AppListTile(
                leading: const FeatureIcon(
                  icon: Icons.bed_outlined,
                  feature: FeatureTint.time,
                  size: 40,
                ),
                title: sleepAt?.town ?? 'Not set',
                subtitle: 'Staying tonight. Tap to change',
                trailing: Icon(
                  Icons.expand_more_rounded,
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return MergeSemantics(
      child: Column(
        children: [
          Icon(icon, size: 22, color: colors.tint(FeatureTint.explore).fg),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: text.titleSmall),
          ),
        ],
      ),
    );
  }
}

/// How to get from one stop to the next, in the gap between their cards.
class LegLine extends StatelessWidget {
  const LegLine({
    super.key,
    required this.label,
    required this.walk,
    this.scheduled = false,
  });

  final String? label;
  final bool walk;

  /// A bus or shared jeep that runs to a timetable.
  final bool scheduled;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final leg = label;
    return Padding(
      // The line runs under the middle of the stops' photos.
      padding: const EdgeInsets.only(left: 42),
      child: Row(
        children: [
          Container(
            width: 2,
            constraints: const BoxConstraints(minHeight: 34),
            color: colors.border,
          ),
          const SizedBox(width: 20),
          if (leg != null) ...[
            Icon(
              scheduled
                  ? Icons.directions_bus_outlined
                  : walk
                  ? Icons.directions_walk
                  : Icons.local_taxi_outlined,
              size: 18,
              color: colors.tint(FeatureTint.travel).fg,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                leg,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One stop of the day: its photo with its number, when and for how long, and
/// whether it's open then. Tap for details and edits.
class StopCard extends StatelessWidget {
  const StopCard({
    super.key,
    required this.number,
    required this.stop,
    required this.destination,
    required this.isNext,
    required this.verdict,
    required this.onTap,
    this.arrival,
    this.trailing,
  });

  final int number;
  final TripStop stop;

  /// The trip's town, for finding the place's photo.
  final String destination;
  final bool isNext;
  final HoursVerdict verdict;

  /// Null while reordering: the row is moved by its handle instead.
  final VoidCallback? onTap;

  /// Replaces the chevron (the drag handle while reordering).
  final Widget? trailing;

  /// "~9:40 AM", when the day's timeline is known.
  final String? arrival;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final hoursNote = switch (verdict) {
      HoursVerdict.closedThatDay => 'Closed that day',
      HoursVerdict.wrongTime => 'May be closed then',
      _ => null,
    };
    final fee = stop.entryFeeInr;
    return Semantics(
      button: true,
      label:
          'Stop $number, ${stop.placeName}, ${stop.timeSlot}'
          '${stop.isCompleted ? ', done' : ''}'
          '${isNext ? ', next' : ''}'
          '${hoursNote == null ? '' : ', $hoursNote'}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: AppRadius.card,
          boxShadow: colors.isDark ? AppElevation.level0 : AppElevation.card,
        ),
        child: Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.card,
            side: isNext
                ? BorderSide(color: scheme.primary, width: 1.6)
                : BorderSide(color: colors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
              child: Row(
                children: [
                  _StopPicture(
                    stop: stop,
                    destination: destination,
                    number: number,
                    isNext: isNext,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stop.placeName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium?.copyWith(
                            decoration: stop.isCompleted
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            arrival ?? stop.timeSlot,
                            '${stop.durationMinutes} min',
                            if (fee != null) fee == 0 ? 'free' : '₹$fee',
                          ].join(' · '),
                          style: text.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        if (stop.trust != null) ...[
                          const SizedBox(height: 2),
                          _TrustLabel(trust: stop.trust!),
                        ],
                        if (hoursNote != null) ...[
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(
                                Icons.event_busy_rounded,
                                size: 14,
                                color: colors.warning,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  hoursNote,
                                  style: text.labelMedium?.copyWith(
                                    color: colors.warning,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  // A fixed width, so the text can never push it out.
                  SizedBox(
                    width: trailing == null ? 24 : 48,
                    child:
                        trailing ??
                        Icon(
                          Icons.chevron_right_rounded,
                          color: colors.textSecondary,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A photo of the place, or its kind's colours and icon, with the stop's
/// number on the corner.
class _StopPicture extends StatelessWidget {
  const _StopPicture({
    required this.stop,
    required this.destination,
    required this.number,
    required this.isNext,
  });

  final TripStop stop;
  final String destination;
  final int number;
  final bool isNext;

  static const _side = 64.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _side,
      height: _side,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          PlaceThumb(place: stopAsPlace(stop, destination), size: _side),
          Positioned(
            left: -5,
            top: -5,
            child: StopNumberBadge(
              number: number,
              done: stop.isCompleted,
              highlight: isNext,
              size: 28,
            ),
          ),
        ],
      ),
    );
  }
}

/// Where a stop's facts come from: ✓ Verified, ≈ Approximate, the open map,
/// or an AI suggestion nobody checked.
class _TrustLabel extends StatelessWidget {
  const _TrustLabel({required this.trust});

  final StopTrust trust;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final (icon, color, label) = switch (trust) {
      StopTrust.verified => (
        Icons.verified_outlined,
        colors.success,
        'Verified',
      ),
      StopTrust.approximate => (
        Icons.info_outline_rounded,
        colors.textSecondary,
        'Details approximate',
      ),
      StopTrust.map => (
        Icons.map_outlined,
        colors.textSecondary,
        'On the map, not checked by us',
      ),
      StopTrust.ai => (
        Icons.auto_awesome_outlined,
        colors.warning,
        'AI suggestion, not checked',
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// One thing worth knowing about a day.
typedef DayNote = ({
  IconData icon,
  FeatureTint feature,
  String title,
  List<String> lines,
});

/// What helps on the day, one row each: the bus, a local tip, cash, plan B.
class DayNotesCard extends StatelessWidget {
  const DayNotesCard({super.key, required this.notes});

  final List<DayNote> notes;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, note) in notes.indexed) ...[
            if (i > 0) const Divider(indent: 68),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FeatureIcon(icon: note.icon, feature: note.feature, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(note.title, style: text.titleSmall),
                        for (final line in note.lines)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(line, style: text.bodyMedium),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The nearest hospital, police station and petrol pump to the day's first
/// stop, from OpenStreetMap, fetched only when opened. 112 works anywhere
/// in India.
class EmergencyCard extends StatelessWidget {
  const EmergencyCard({super.key, required this.point});

  final LatLng point;

  Future<void> _open(BuildContext context, Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open that.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FoldingCard(
      icon: Icons.local_hospital_outlined,
      feature: FeatureTint.safety,
      title: 'Emergency nearby',
      line: 'Hospital, police and petrol. Call 112 in any emergency',
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        ListTile(
          leading: const Icon(Icons.phone_in_talk_outlined),
          title: const Text('Call 112 (all emergencies in India)'),
          onTap: () => _open(context, Uri(scheme: 'tel', path: '112')),
        ),
        Consumer(
          builder: (context, ref, _) {
            final places = ref.watch(
              emergencyNearProvider(emergencyKey(point)),
            );
            return places.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(16),
                child: LinearProgressIndicator(),
              ),
              error: (_, _) => ListTile(
                title: const Text(
                  "Can't search without internet. In an emergency, "
                  'call 112.',
                ),
                trailing: TextButton(
                  onPressed: () => ref.invalidate(
                    emergencyNearProvider(emergencyKey(point)),
                  ),
                  child: const Text('Try again'),
                ),
              ),
              data: (list) => Column(
                children: [
                  if (list.isEmpty)
                    const ListTile(
                      title: Text('None found on the map nearby.'),
                    ),
                  for (final p in list)
                    ListTile(
                      leading: Icon(switch (p.kind) {
                        'hospital' => Icons.local_hospital_outlined,
                        'police' => Icons.local_police_outlined,
                        _ => Icons.local_gas_station_outlined,
                      }),
                      title: Text(p.name),
                      subtitle: Text(
                        '${p.distanceKm.toStringAsFixed(1)} km away (straight line)'
                        '${p.phone == null ? '' : ' · ${p.phone}'}',
                      ),
                      trailing: const Icon(Icons.directions_outlined),
                      onTap: () => _open(
                        context,
                        Uri.https('www.google.com', '/maps/dir/', {
                          'api': '1',
                          'destination': '${p.latitude},${p.longitude}',
                        }),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The day's map in the list: still (so the page scrolls over it), with a
/// button to open it full screen.
class DayMap extends StatelessWidget {
  const DayMap({
    super.key,
    required this.stops,
    required this.route,
    required this.nextStop,
    required this.onExpand,
  });

  final List<TripStop> stops;
  final List<LatLng>? route;
  final int? nextStop;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: SizedBox(
        height: 200,
        child: Stack(
          children: [
            // A picture, not a map to drag: a swipe that starts on it scrolls
            // the page, and a tap opens the map to move around in.
            IgnorePointer(
              child: DayMapView(
                stops: stops,
                route: route,
                nextStop: nextStop,
                interactive: false,
              ),
            ),
            Positioned.fill(
              child: ExcludeSemantics(
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onExpand),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Material(
                color: AppColors.of(context).surface,
                shape: const CircleBorder(),
                elevation: 1,
                child: AppIconButton(
                  icon: Icons.fullscreen_rounded,
                  tooltip: 'Full-screen map',
                  onPressed: onExpand,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The day's stops on a map, all of them in view.
class DayMapView extends StatelessWidget {
  const DayMapView({
    super.key,
    required this.stops,
    required this.route,
    required this.nextStop,
    required this.interactive,
  });

  final List<TripStop> stops;

  /// The road route; null draws dotted straight lines (order only).
  final List<LatLng>? route;
  final int? nextStop;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    final path = route;
    final places = [for (final s in stops) s.coordinates];
    return FlutterMap(
      // Other places are another map: it starts with those in view.
      key: ValueKey(Object.hashAll(places)),
      options: MapOptions(
        initialCenter: places.first,
        initialZoom: 13,
        initialCameraFit: places.toSet().length < 2
            ? null
            : CameraFit.coordinates(
                coordinates: places,
                padding: const EdgeInsets.all(40),
                maxZoom: 15,
              ),
        interactionOptions: InteractionOptions(
          flags: interactive
              ? InteractiveFlag.all & ~InteractiveFlag.rotate
              : InteractiveFlag.none,
        ),
      ),
      children: [
        osmTileLayer(),
        if (stops.length > 1)
          PolylineLayer(
            polylines: [
              Polyline(
                points: path ?? places,
                color: AppTheme.forest,
                strokeWidth: 4.0,
                pattern: path != null
                    ? const StrokePattern.solid()
                    : StrokePattern.dotted(),
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (var i = 0; i < stops.length; i++)
              Marker(
                point: stops[i].coordinates,
                width: 32,
                height: 32,
                child: StopNumberBadge(
                  number: i + 1,
                  done: stops[i].isCompleted,
                  highlight: i == nextStop,
                ),
              ),
          ],
        ),
        const OsmAttribution(),
      ],
    );
  }
}
