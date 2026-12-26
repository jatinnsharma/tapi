import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:intl/intl.dart';

import '../../../core/config/feature_flags.dart';
import '../../weather/application/weather_service.dart';

import '../../../core/services/firebase_status.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../auth/application/auth_service.dart';
import '../../memories/data/memory_repository.dart';
import '../../memories/domain/memory_model.dart';
import '../../map/cached_tile_provider.dart';
import '../../memories/presentation/camera_screen.dart';
import '../../memories/presentation/memory_capture.dart';
import '../../passport/presentation/stamp_moment.dart';
import '../../profile/application/rank_style_service.dart';

import 'package:latlong2/latlong.dart';

import '../application/tracking_service.dart';
import '../data/directions_service.dart';
import '../domain/adventure_session.dart';
import '../domain/checkpoint.dart';
import '../domain/directions.dart';
import '../domain/route_point.dart';
import 'journey_trek_breakdown.dart';
import 'live_trip_card.dart';
import 'start_adventure_view.dart';
import 'trip_not_counted_checklist.dart';

import 'trip_share_sheet.dart';
import '../../../core/ui/confirm_destructive.dart';

part 'navigation_view.dart';

final _adventureMemoriesProvider = FutureProvider.autoDispose
    .family<List<Memory>, String>((ref, adventureId) {
      return ref.watch(memoryRepositoryProvider).getByAdventure(adventureId);
    });

class TrackingScreen extends ConsumerStatefulWidget {
  const TrackingScreen({
    super.key,
    this.title = 'New Adventure',
    this.destination,
    this.autoStart = false,
  });

  final String title;

  /// A place to guide the user to, with live step-by-step directions.
  final Destination? destination;

  /// Begin tracking immediately instead of showing the start view.
  final bool autoStart;

  @override
  ConsumerState<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends ConsumerState<TrackingScreen> {
  /// Auto-start fires once. Without this, discarding the adventure would
  /// bring the screen back to "no session" and start another one.
  bool _autoStartUsed = false;

  @override
  Widget build(BuildContext context) {
    final trackingState = ref.watch(trackingServiceProvider);
    final trackingService = ref.read(trackingServiceProvider.notifier);
    final weatherAsync = ref.watch(currentWeatherProvider);

    // Reaching a place on the ground doesn't pay XP by itself: ask for a
    // photo taken there as proof, the moment the trip checks pass.
    ref.listen<String?>(
      trackingServiceProvider.select((s) => s.pendingArrival?.id),
      (before, now) {
        final pending = ref.read(trackingServiceProvider).pendingArrival;
        if (before == null && now != null && pending != null) {
          _promptArrivalPhoto(pending);
        }
      },
    );

    if (!trackingState.hasSession) {
      final destination = widget.destination;
      final title = widget.title;
      final checkpoints = destination != null
          ? [destination.toCheckpoint()]
          : const <Checkpoint>[];

      if (widget.autoStart && !_autoStartUsed) {
        return _AutoStartView(
          title: title,
          checkpoints: checkpoints,
          destination: destination,
          onStarted: () => _autoStartUsed = true,
        );
      }
      return StartAdventureView(
        title: title,
        checkpointTemplates: checkpoints,
        destination: destination,
      );
    }

    final session = trackingState.session!;
    final elapsed = trackingState.elapsed;

    // Heading to a place: full-screen, Google Maps-style navigation.
    if (trackingState.destination case final destination?) {
      return _NavigationView(
        destination: destination,
        onTakePhoto: _takeArrivalPhoto,
        onFinish: () async {
          final finished = await trackingService.finishAdventure();
          if (context.mounted && finished != null) {
            _showSummary(context, finished);
          }
        },
        onAddMemory: () async {
          final saved = await showAddMemorySheet(
            context,
            adventureId: session.id,
          );
          if (saved > 0) {
            ref.invalidate(_adventureMemoriesProvider(session.id));
          }
        },
        onDiscard: () => _discard(context),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(session.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_a_photo_outlined),
            tooltip: 'Add a memory',
            onPressed: () async {
              final saved = await showAddMemorySheet(
                context,
                adventureId: session.id,
              );
              if (saved > 0) {
                ref.invalidate(_adventureMemoriesProvider(session.id));
              }
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Padding(
        padding: AppSpacing.page,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The page scrolls; Pause and Finish stay pinned below.
            final content = Column(
              children: [
                if (trackingState.xpNotice case final notice?)
                  _Notice(StatusBanner(kind: StatusKind.info, title: notice)),
                if (trackingState.pendingArrival case final pending?)
                  _ArrivalProofCard(
                    place: pending.name,
                    onTakePhoto: () => _takeArrivalPhoto(pending),
                  ),
                if (trackingState.isOffRoute)
                  const _Notice(
                    StatusBanner(
                      kind: StatusKind.warning,
                      title: "You're far from the way you planned",
                    ),
                  ),
                if (weatherAsync.value case final weather?
                    when weather.isSevere)
                  _Notice(
                    StatusBanner(
                      kind: StatusKind.error,
                      title:
                          '${weather.conditionDescription}, '
                          '${weather.temperature.round()}°C',
                      message: 'Take care, and turn back if it gets worse.',
                    ),
                  ),
                LiveTripCard(
                  session: session,
                  elapsed: elapsed,
                  phase: trackingState.phase,
                  metersToTrekStart: trackingState.metersToTrekStart,
                  placeName: trackingState.destination?.name,
                  stepsCounting: trackingState.stepsCounting,
                ),
                const SizedBox(height: 16),
                _MemoriesRow(adventureId: session.id),
                const SizedBox(height: 16),
                const _LiveSharingToggle(),
                // Free exploration: the planned places, if there are any.
                if (trackingState.checkpoints.isNotEmpty) ...[
                  const SectionHeader(
                    title: 'Places on the way',
                    padding: EdgeInsets.only(top: 20, bottom: 10),
                  ),
                  AppListGroup(
                    children: [
                      for (final place in trackingState.checkpoints)
                        _CheckpointRow(
                          place: place,
                          from: trackingState.routePoints.lastOrNull,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                AppButton.tertiary(
                  label: 'Discard this trip',
                  icon: Icons.delete_outline_rounded,
                  onPressed: () => _discard(context),
                ),
                const SizedBox(height: 8),
              ],
            );
            final controls = _ControlButtons(
              session: session,
              onPause: trackingService.pauseAdventure,
              onResume: trackingService.resumeAdventure,
              onFinish: () async {
                final finished = await trackingService.finishAdventure();
                if (context.mounted && finished != null) {
                  _showSummary(context, finished);
                }
              },
            );
            return Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    key: const ValueKey('trip-scroll'),
                    child: content,
                  ),
                ),
                const SizedBox(height: 12),
                controls,
              ],
            );
          },
        ),
      ),
    );
  }

  /// Throws the trip away, after asking.
  Future<void> _discard(BuildContext context) async {
    final ok = await confirmDestructive(
      context,
      title: 'Discard this trip?',
      message:
          "The trip's route and time are deleted. Photos you took stay in "
          "Memories. This can't be undone.",
      confirmLabel: 'Discard trip',
    );
    if (ok) await ref.read(trackingServiceProvider.notifier).discardAdventure();
  }

  /// "You're here": asks for the proof photo that pays the place's XP.
  void _promptArrivalPhoto(Checkpoint place) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const FeatureIcon(
          icon: Icons.photo_camera_outlined,
          feature: FeatureTint.memories,
          size: 64,
        ),
        title: Text("You're at ${place.name}!", textAlign: TextAlign.center),
        content: Text(
          'Take a photo here to confirm your visit'
          '${FeatureFlags.xp ? ' and claim +${place.xpReward} XP' : ''}. '
          'It has to be taken now, with the camera, while you are at the '
          'place.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          AppButton.tertiary(
            label: 'Later',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          AppButton(
            label: 'Take photo',
            icon: Icons.photo_camera_outlined,
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _takeArrivalPhoto(place);
            },
          ),
        ],
      ),
    );
  }

  /// Opens the live camera (no gallery) and, if a photo is taken, asks the
  /// trip service whether it proves the visit.
  Future<void> _takeArrivalPhoto(Checkpoint place) async {
    final memory = await Navigator.of(context).push<Memory>(
      MaterialPageRoute(
        builder: (_) => CameraScreen(
          adventureId: ref.read(trackingServiceProvider).session?.id,
          proofMode: true,
        ),
      ),
    );
    if (memory == null || !mounted) return;
    final sessionId = ref.read(trackingServiceProvider).session?.id;
    if (sessionId != null) {
      ref.invalidate(_adventureMemoriesProvider(sessionId));
    }

    final outcome = await ref
        .read(trackingServiceProvider.notifier)
        .confirmArrivalWithPhoto(memory);
    if (!mounted) return;
    if (outcome.paid) {
      _showArrivedDialog(place.name, outcome);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(outcome.message)));
    }
  }

  void _showArrivedDialog(String placeName, ArrivalOutcome outcome) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const FeatureIcon(
          icon: Icons.celebration_outlined,
          feature: FeatureTint.explore,
          size: 64,
        ),
        title: const Text('You made it!', textAlign: TextAlign.center),
        content: Text(
          FeatureFlags.xp && outcome.xp > 0
              ? "You've arrived at $placeName and earned +${outcome.xp} XP."
              : FeatureFlags.xp
              ? outcome.message
              : "You've arrived at $placeName. Your visit counts.",
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          AppButton.tertiary(
            label: 'Keep exploring',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          AppButton(
            label: 'Finish trip',
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              final finished = await ref
                  .read(trackingServiceProvider.notifier)
                  .finishAdventure();
              if (mounted && finished != null) {
                _showSummary(context, finished);
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showSummary(
    BuildContext context,
    AdventureSession session,
  ) async {
    // A counted trip may have stamped the passport: the stamp comes down
    // first, then the summary.
    if (session.isCompleted) {
      await revealNewStamps(context, ref);
      if (!context.mounted) return;
    }
    final share = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          session.status == AdventureStatus.unverified
              ? 'Trip saved, but not counted'
              : 'Trip finished',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (session.status == AdventureStatus.unverified)
                TripNotCountedChecklist(
                  session: session,
                  xpNotice: ref.read(trackingServiceProvider).xpNotice,
                )
              else if (ref.read(trackingServiceProvider).xpNotice
                  case final note?)
                _Notice(StatusBanner(kind: StatusKind.info, title: note)),
              SizedBox(
                width: double.maxFinite,
                child: JourneyTrekBreakdown.ofSession(session),
              ),
              if (FeatureFlags.xp) ...[
                const SizedBox(height: 12),
                Tag('+${session.xpEarned} XP', tone: TagTone.reward),
              ],
            ],
          ),
        ),
        actions: [
          if (session.status != AdventureStatus.unverified)
            AppButton.tertiary(
              label: 'Share',
              icon: Icons.ios_share_rounded,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          AppButton(
            label: 'Done',
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
    // The trip is saved (in the journal, counted or not). Leave it: the
    // screen stopped here with Resume and Finish still offered, and the bar
    // on other tabs still showed the trip as running.
    ref.read(trackingServiceProvider.notifier).reset();
    if (!context.mounted) return;
    if (share == true) {
      await showTripShareSheet(context, session);
      if (!context.mounted) return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/explore');
    }
  }
}

class _LiveSharingToggle extends ConsumerWidget {
  const _LiveSharingToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final firebaseReady = ref.watch(firebaseReadyProvider);
    final user = ref.watch(authStateProvider).value;
    if (!firebaseReady || user == null) return const SizedBox.shrink();

    final trackingState = ref.watch(trackingServiceProvider);
    final trackingService = ref.read(trackingServiceProvider.notifier);

    return SoftCard(
      padding: EdgeInsets.zero,
      child: SwitchListTile(
        title: const Text('Show friends where I am'),
        subtitle: const Text(
          'Only friends you accepted, and only until this trip ends.',
        ),
        value: trackingState.isSharingLocation,
        onChanged: (value) {
          if (value) {
            trackingService.enableLiveSharing();
          } else {
            trackingService.disableLiveSharing();
          }
        },
      ),
    );
  }
}

class _MemoriesRow extends ConsumerWidget {
  const _MemoriesRow({required this.adventureId});

  final String adventureId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memoriesAsync = ref.watch(_adventureMemoriesProvider(adventureId));

    return memoriesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (error, stack) => const SizedBox.shrink(),
      data: (memories) {
        if (memories.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final memory in memories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: MetaPill(
                    icon: switch (memory.type) {
                      MemoryType.photo => Icons.photo,
                      MemoryType.video => Icons.videocam,
                      MemoryType.voiceNote => Icons.mic,
                    },
                    label: switch (memory.type) {
                      MemoryType.photo => 'Photo',
                      MemoryType.video => 'Video',
                      MemoryType.voiceNote => 'Voice note',
                    },
                    background: AppTheme.primaryGreen.withValues(alpha: 0.12),
                    foreground: AppTheme.forest,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Shown briefly while an adventure started from a place is being created.
class _AutoStartView extends ConsumerStatefulWidget {
  const _AutoStartView({
    required this.title,
    required this.checkpoints,
    required this.destination,
    required this.onStarted,
  });

  final String title;
  final List<Checkpoint> checkpoints;
  final Destination? destination;
  final VoidCallback onStarted;

  @override
  ConsumerState<_AutoStartView> createState() => _AutoStartViewState();
}

class _AutoStartViewState extends ConsumerState<_AutoStartView> {
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onStarted();
      _start();
    });
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      await ref
          .read(trackingServiceProvider.notifier)
          .startAdventure(
            title: widget.title,
            checkpoints: widget.checkpoints,
            destination: widget.destination,
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      // Without this the shimmer would stay forever.
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Padding(
        padding: AppSpacing.page,
        child: Align(
          alignment: Alignment.topCenter,
          child: _error == null
              ? const Shimmer(child: SkeletonBox(height: 150, radius: 32))
              : EmptyStateCard(
                  icon: Icons.error_outline_rounded,
                  feature: FeatureTint.safety,
                  title: 'Could not start the trip',
                  message: 'Something went wrong while starting. Try again.',
                  actionLabel: 'Try again',
                  onAction: _start,
                ),
        ),
      ),
    );
  }
}

/// Shown while a reached place waits for its proof photo.
class _ArrivalProofCard extends StatelessWidget {
  const _ArrivalProofCard({required this.place, required this.onTakePhoto});

  final String place;
  final VoidCallback onTakePhoto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SoftCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const FeatureIcon(
              icon: Icons.photo_camera_outlined,
              feature: FeatureTint.memories,
              size: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                FeatureFlags.xp
                    ? "You're at $place. Take a photo to claim your XP."
                    : "You're at $place. Take a photo to confirm your visit.",
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: 8),
            AppButton(label: 'Photo', onPressed: onTakePhoto),
          ],
        ),
      ),
    );
  }
}

/// A notice with room under it.
class _Notice extends StatelessWidget {
  const _Notice(this.banner);

  final StatusBanner banner;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 14), child: banner);
}

/// A planned place: reached, or how far it still is.
class _CheckpointRow extends StatelessWidget {
  const _CheckpointRow({required this.place, required this.from});

  final Checkpoint place;

  /// Where the user is now, once GPS knows.
  final RoutePoint? from;

  String? get _away {
    final here = from;
    if (place.isReached) return 'Reached';
    if (here == null) return null;
    final km =
        const Distance()(
          LatLng(here.latitude, here.longitude),
          LatLng(place.latitude, place.longitude),
        ) /
        1000;
    // Walking pace, about 5 km/h.
    final minutes = (km / 5 * 60).round();
    final walk = minutes < 60
        ? '$minutes min'
        : '${(minutes / 60).toStringAsFixed(1)} h';
    return '${km.toStringAsFixed(1)} km away, about $walk on foot';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppListTile(
      leading: Icon(
        place.isReached
            ? Icons.check_circle_rounded
            : Icons.radio_button_unchecked,
        color: place.isReached ? colors.success : colors.textSecondary,
      ),
      title: place.name,
      subtitle: _away,
      trailing: FeatureFlags.xp
          ? Tag('+${place.xpReward} XP', tone: TagTone.reward)
          : null,
    );
  }
}

/// Pause and Finish, always in reach at the bottom.
class _ControlButtons extends StatelessWidget {
  const _ControlButtons({
    required this.session,
    required this.onPause,
    required this.onResume,
    required this.onFinish,
  });

  final AdventureSession session;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final isActive = session.status == AdventureStatus.active;
    return Row(
      children: [
        Expanded(
          child: AppButton.secondary(
            label: isActive ? 'Pause' : 'Resume',
            icon: isActive ? Icons.pause_rounded : Icons.play_arrow_rounded,
            onPressed: isActive ? onPause : onResume,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: AppButton(
            label: 'Finish',
            icon: Icons.flag_rounded,
            onPressed: onFinish,
          ),
        ),
      ],
    );
  }
}

enum _StepStatus { done, current, upcoming }

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.number,
    required this.status,
  });

  final DirectionStep step;
  final int number;
  final _StepStatus status;

  @override
  Widget build(BuildContext context) {
    final (
      Color background,
      Color foreground,
      IconData icon,
    ) = switch (status) {
      _StepStatus.done => (
        AppTheme.emerald.withValues(alpha: 0.15),
        AppTheme.emerald,
        Icons.check_rounded,
      ),
      _StepStatus.current => (AppTheme.amber, AppTheme.ink, step.icon),
      _StepStatus.upcoming => (
        AppTheme.inkMuted.withValues(alpha: 0.12),
        AppTheme.inkMuted,
        step.icon,
      ),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: foreground, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$number. ${step.instruction}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: status == _StepStatus.current
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: status == _StepStatus.done
                        ? AppTheme.inkMuted
                        : AppTheme.ink,
                  ),
                ),
                if (step.distanceMeters > 0)
                  Text(
                    'then ${_formatMeters(step.distanceMeters)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatMeters(double meters) {
  if (meters < 1000) return '${(meters / 10).round() * 10} m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}
