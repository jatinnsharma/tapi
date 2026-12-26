import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/glass.dart';
import '../../home/app_features.dart';
import '../../memories/data/memory_repository.dart';
import '../../memories/domain/memory_model.dart';
import '../../memories/presentation/memory_widgets.dart';
import '../../tracking/data/adventure_repository.dart';
import '../../tracking/domain/adventure_session.dart';
import '../../tracking/presentation/journey_trek_breakdown.dart';
import '../../tracking/domain/checkpoint.dart';
import '../../tracking/domain/route_point.dart';
import '../../map/person_marker.dart';
import '../../map/osm_tiles.dart';

class AdventureJournalData {
  const AdventureJournalData({
    required this.session,
    required this.routePoints,
    required this.checkpoints,
    required this.memories,
  });

  final AdventureSession session;
  final List<RoutePoint> routePoints;
  final List<Checkpoint> checkpoints;
  final List<Memory> memories;
}

final adventureJournalProvider = FutureProvider.autoDispose
    .family<AdventureJournalData?, String>((ref, adventureId) async {
      final adventureRepository = ref.watch(adventureRepositoryProvider);
      final memoryRepository = ref.watch(memoryRepositoryProvider);

      final session = await adventureRepository.getAdventureById(adventureId);
      if (session == null) return null;

      final routePoints = await adventureRepository.getRoutePoints(adventureId);
      final checkpoints = await adventureRepository.getCheckpoints(adventureId);
      final memories = await memoryRepository.getByAdventure(adventureId);

      return AdventureJournalData(
        session: session,
        routePoints: routePoints,
        checkpoints: checkpoints,
        memories: memories,
      );
    });

class AdventureDetailScreen extends ConsumerWidget {
  const AdventureDetailScreen({super.key, required this.adventureId});

  final String adventureId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journalAsync = ref.watch(adventureJournalProvider(adventureId));

    return Scaffold(
      appBar: AppBar(title: Text(journalFeature.name)),
      body: journalAsync.when(
        loading: () => const Padding(
          padding: AppSpacing.page,
          child: Shimmer(
            child: Column(
              children: [
                SkeletonBox(height: 120, radius: 32),
                SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: SkeletonBox(height: 82, radius: 22)),
                    SizedBox(width: 10),
                    Expanded(child: SkeletonBox(height: 82, radius: 22)),
                    SizedBox(width: 10),
                    Expanded(child: SkeletonBox(height: 82, radius: 22)),
                  ],
                ),
                SizedBox(height: 24),
                SkeletonBox(height: 220, radius: 28),
              ],
            ),
          ),
        ),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () => ref.invalidate(adventureJournalProvider(adventureId)),
        ),
        data: (data) {
          if (data == null) {
            return GateCard(
              icon: journalFeature.icon,
              feature: journalFeature.tint,
              title: 'Trip not found',
              message: 'This trip isn\'t on this phone any more.',
            );
          }
          return ListView(
            padding: AppSpacing.page,
            children: [
              FadeSlideIn(
                child: HeroCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.session.title,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(color: Colors.white),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        DateFormat('EEEE, d MMMM y')
                            .format(data.session.startedAt.toLocal()),
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                      if (FeatureFlags.xp) ...[
                        const SizedBox(height: 16),
                        MetaPill(
                          icon: Icons.bolt_rounded,
                          label: '+${data.session.xpEarned} XP',
                          background: AppTheme.amber,
                          foreground: AppTheme.ink,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideIn(
                delay: const Duration(milliseconds: 80),
                child: _StatsRow(session: data.session),
              ),
              const SizedBox(height: 16),
              if (data.routePoints.length >= 2) ...[
                _RouteMap(
                  routePoints: data.routePoints,
                  checkpoints: data.checkpoints,
                ),
                const SizedBox(height: 12),
              ],
              if (data.checkpoints.isNotEmpty) ...[
                const SectionHeader(title: 'Places on the way'),
                AppListGroup(
                  children: [
                    for (final checkpoint in data.checkpoints)
                      AppListTile(
                        leading: Icon(
                          checkpoint.isReached
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked,
                          color: checkpoint.isReached
                              ? AppColors.of(context).success
                              : AppColors.of(context).textSecondary,
                        ),
                        title: checkpoint.name,
                        subtitle: checkpoint.isReached
                            ? 'Reached'
                            : 'Not reached',
                        trailing: FeatureFlags.xp
                            ? Tag(
                                '+${checkpoint.xpReward} XP',
                                tone: TagTone.reward,
                              )
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              const SectionHeader(title: 'Memories'),
              if (data.memories.isEmpty)
                const MutedText('No photos or voice notes from this trip.')
              else
                MemoriesGrid(memories: data.memories),
            ],
          );
        },
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.session});

  final AdventureSession session;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoftCard(child: JourneyTrekBreakdown.ofSession(session)),
        if (FeatureFlags.xp) ...[
          const SizedBox(height: 10),
          StatTile(value: '${session.xpEarned}', label: 'XP earned'),
        ],
      ],
    );
  }
}

class _RouteMap extends StatefulWidget {
  const _RouteMap({required this.routePoints, required this.checkpoints});

  final List<RoutePoint> routePoints;
  final List<Checkpoint> checkpoints;

  @override
  State<_RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<_RouteMap>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _animation;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );
    _animation = Tween<double>(begin: 0, end: 1).animate(_animationController)
      ..addListener(() {
        setState(() {});
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          setState(() {
            _isPlaying = false;
          });
        }
      });
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _toggleReplay() {
    if (_isPlaying) {
      _animationController.stop();
    } else {
      if (_animationController.isCompleted) {
        _animationController.reset();
      }
      _animationController.forward();
    }
    setState(() {
      _isPlaying = !_isPlaying;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.routePoints.isEmpty) return const SizedBox.shrink();

    final points = widget.routePoints
        .map((p) => LatLng(p.latitude, p.longitude))
        .toList();
    final bounds = LatLngBounds.fromPoints(points);

    final currentIndex = (_animation.value * (points.length - 1)).floor();
    final visiblePoints = points.sublist(0, currentIndex + 1);
    final currentPoint = points[currentIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: SectionHeader(
                title: 'Your route',
                padding: EdgeInsets.only(top: 8, bottom: 8),
              ),
            ),
            AppButton.secondary(
              onPressed: _toggleReplay,
              icon: _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              label: _isPlaying
                  ? 'Pause'
                  : (_animationController.value == 0 ? 'Replay' : 'Resume'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // A picture of the route: a swipe that starts on it scrolls the page.
        IgnorePointer(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: SizedBox(
              height: 240,
              child: FlutterMap(
                options: MapOptions(
                  initialCameraFit: CameraFit.bounds(
                    bounds: bounds,
                    padding: const EdgeInsets.all(24),
                  ),
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                ),
                children: [
                  osmTileLayer(),
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: points,
                        strokeWidth: 4,
                        color: AppTheme.emerald.withValues(alpha: 0.3),
                      ),
                      Polyline(
                        points: visiblePoints,
                        strokeWidth: 4,
                        color: AppTheme.emerald,
                      ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      startMarker(points.first),
                      if (_animation.value == 1.0)
                        Marker(
                          point: points.last,
                          width: 24,
                          height: 24,
                          child: const Icon(
                            Icons.flag_circle,
                            color: Colors.red,
                            size: 24,
                          ),
                        ),
                      for (final checkpoint in widget.checkpoints)
                        Marker(
                          point: LatLng(
                            checkpoint.latitude,
                            checkpoint.longitude,
                          ),
                          width: 24,
                          height: 24,
                          child: Icon(
                            Icons.circle,
                            size: 14,
                            color: checkpoint.isReached
                                ? Colors.green
                                : AppTheme.inkMuted,
                          ),
                        ),
                      if (_isPlaying || _animationController.value > 0)
                        personMarker(currentPoint),
                    ],
                  ),
                  const OsmAttribution(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
