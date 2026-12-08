import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/passport_palette.dart';
import '../../explore/data/city_repository.dart';
import '../application/passport_backup_service.dart';
import '../application/passport_service.dart';
import '../application/stamp_sound.dart';
import '../data/passport_local_store.dart';
import '../domain/passport_region.dart';
import '../domain/passport_stamp.dart';
import '../domain/stamp_events.dart';
import 'stamp_view.dart';

/// At most this many stamp moments play in a row; the rest are just in the
/// passport (a first trip through several spots shouldn't be a slideshow).
const maxStampMomentsAtOnce = 4;

Future<void>? _revealing;

/// Plays a stamp moment for everything new in the passport since last
/// time, then remembers it. The first time ever on a device it only
/// remembers what is there (an update must not replay old stamps). Calls
/// while one is playing wait for it instead of playing twice.
Future<void> revealNewStamps(
  BuildContext context,
  WidgetRef ref, {
  List<PassportStamp>? stamps,
}) {
  final running = _revealing;
  if (running != null) return running;
  final future = _reveal(context, ref, stamps).whenComplete(() {
    _revealing = null;
  });
  _revealing = future;
  return future;
}

Future<void> _reveal(
  BuildContext context,
  WidgetRef ref,
  List<PassportStamp>? given,
) async {
  try {
    final store = ref.read(passportLocalStoreProvider);
    final stamps =
        given ??
        await ref
            .read(passportStampsProvider.future)
            .timeout(const Duration(seconds: 5));
    final regions = given == null
        ? (await ref.read(passportRegionsProvider.future)).regions
        : regionProgress(
            stamps,
            await ref.read(cityRepositoryProvider).getCities(),
          );
    final seen = await store.seenKeys();
    final keys = allStampKeys(stamps, regions: regions);
    if (seen == null) {
      await store.markSeen(keys);
      return;
    }
    final events = newStampEvents(stamps, seen, regions: regions);
    if (events.isEmpty) return;
    // Remember first, so leaving halfway never replays them.
    await store.markSeen(keys);
    unawaited(ref.read(passportBackupServiceProvider).sync());
    for (final event in events.take(maxStampMomentsAtOnce)) {
      if (!context.mounted) return;
      await showStampMoment(context, event);
    }
  } catch (_) {
    // A stamp moment is a treat: it must never break the screen under it.
  }
}

/// Watches the passport while [child] is on screen and plays the stamp
/// moment when something new is stamped.
class NewStampsWatcher extends ConsumerStatefulWidget {
  const NewStampsWatcher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NewStampsWatcher> createState() => _NewStampsWatcherState();
}

class _NewStampsWatcherState extends ConsumerState<NewStampsWatcher> {
  @override
  void initState() {
    super.initState();
    // Pull the backup (a new phone gets its check-ins back), then look for
    // anything new.
    unawaited(ref.read(passportBackupServiceProvider).sync());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _check(ref.read(passportStampsProvider).value);
    });
  }

  void _check(List<PassportStamp>? stamps) {
    if (!mounted || stamps == null || stamps.isEmpty) return;
    unawaited(revealNewStamps(context, ref, stamps: stamps));
  }

  void _onStamps(
    AsyncValue<List<PassportStamp>>? previous,
    AsyncValue<List<PassportStamp>> next,
  ) {
    final stamps = next.value;
    if (stamps == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check(stamps));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(passportStampsProvider, _onStamps);
    return widget.child;
  }
}

/// The stamp coming down on the page: the most satisfying moment in the
/// app. Resolves when the user closes it.
Future<void> showStampMoment(BuildContext context, StampEvent event) {
  final scrim = Theme.of(context).colorScheme.scrim;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: scrim.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, _, _) => StampMomentView(event: event),
  );
}

/// Words for a stamp moment.
({String title, String subtitle}) stampMomentText(StampEvent event) {
  final stamp = event.stamp;
  switch (event.kind) {
    case StampEventKind.city:
      return (
        title: 'Welcome to ${stamp!.city.name}',
        subtitle: '${stamp.visaType.label} granted · ${stamp.serialLabel}',
      );
    case StampEventKind.spot:
      final progress = stamp!.spotProgressLabel;
      return (
        title: '${event.spot!.name} stamped',
        subtitle: progress == null
            ? stamp.city.name
            : '$progress in ${stamp.city.name}',
      );
    case StampEventKind.event:
      final festival = event.eventStamp!.event;
      return (
        title: '${festival.name}!',
        subtitle:
            'A ${festival.rarity.label.toLowerCase()} stamp in '
            '${stamp!.city.name}',
      );
    case StampEventKind.visa:
      return stamp!.visaType == VisaType.explorer
          ? (
              title: 'Explorer visa!',
              subtitle:
                  'You collected ${stamp.spotStamps.length} of '
                  '${stamp.spots.length} spots in ${stamp.city.name}',
            )
          : (
              title: 'Resident visa',
              subtitle: 'You keep coming back to ${stamp.city.name}',
            );
    case StampEventKind.region:
      final region = event.region!;
      return (
        title: '${region.state} complete!',
        subtitle: 'All ${region.total} of its cities stamped · region badge',
      );
    case StampEventKind.milestone:
      return (
        title: '${event.milestone} places stamped',
        subtitle: 'Passport milestone badge',
      );
  }
}

class StampMomentView extends ConsumerStatefulWidget {
  const StampMomentView({super.key, required this.event});

  final StampEvent event;

  @override
  ConsumerState<StampMomentView> createState() => _StampMomentViewState();
}

class _StampMomentViewState extends ConsumerState<StampMomentView>
    with SingleTickerProviderStateMixin {
  /// Where in the animation the stamp hits the paper.
  static const _impact = 0.32;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  bool _thunked = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (!_thunked && _controller.value >= _impact) {
        _thunked = true;
        unawaited(_thunk());
        unawaited(ref.read(stampSoundProvider).play());
      }
    });
    _controller.forward();
  }

  /// The thunk you feel as the stamp lands (the sound plays alongside).
  Future<void> _thunk() async {
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {
      // No haptics on this device.
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _stamp() {
    final event = widget.event;
    switch (event.kind) {
      case StampEventKind.city:
      case StampEventKind.visa:
        return StampView(stamp: event.stamp!, size: 190);
      case StampEventKind.event:
        return EventSealView(stamp: event.eventStamp!, size: 190);
      case StampEventKind.spot:
        return SpotSealView(
          spot: event.spot!,
          stamp: event.spotStamp,
          size: 160,
        );
      case StampEventKind.region:
        return StampMark(
          seed: event.key,
          ink: PassportPalette.inkForest,
          shape: StampShape.circle,
          icon: Icons.map_outlined,
          size: 190,
          gold: true,
          topLine: 'REGION COMPLETE',
          title: event.region!.state.toUpperCase(),
          footer: '${event.region!.total} CITIES',
        );
      case StampEventKind.milestone:
        return StampMark(
          seed: event.key,
          ink: PassportPalette.inkIndigo,
          shape: StampShape.rectangle,
          icon: Icons.workspace_premium,
          size: 190,
          gold: true,
          topLine: 'PASSPORT MILESTONE',
          title: '${event.milestone} PLACES',
          footer: 'TABI EXPLORER',
        );
    }
  }

  Color _ink() {
    final event = widget.event;
    return switch (event.kind) {
      StampEventKind.spot => spotSealStyle(event.spot!.kind).ink,
      StampEventKind.event => eventSealStyle(event.eventStamp!.event.kind).ink,
      StampEventKind.milestone || StampEventKind.region => PassportPalette.gold,
      _ => cityStampStyle(event.stamp!.city.category).ink,
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final copy = stampMomentText(widget.event);
    final onScrim = Theme.of(context).colorScheme.onInverseSurface;
    final ink = _ink();
    final stamp = _stamp();

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              // Falling: big, faint and turned; landing: full ink.
              final fall = Curves.easeInCubic.transform(
                (t / _impact).clamp(0.0, 1.0),
              );
              final after = ((t - _impact) / (1 - _impact)).clamp(0.0, 1.0);
              final settle = (1 - after) * (1 - after);
              final shake = t < _impact
                  ? 0.0
                  : math.sin(after * math.pi * 6) * 6 * settle;
              final burst = Curves.easeOut.transform(
                (after * 2.5).clamp(0.0, 1.0),
              );
              final reveal = Curves.easeOut.transform(
                ((t - 0.55) / 0.35).clamp(0.0, 1.0),
              );

              return Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Transform.translate(
                      offset: Offset(shake, shake * 0.4),
                      child: Container(
                        width: 280,
                        height: 280,
                        decoration: BoxDecoration(
                          color: PassportPalette.paper,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: PassportPalette.paperEdge),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (t >= _impact)
                              Opacity(
                                opacity: 0.35 * (1 - burst),
                                child: Container(
                                  width: 120 + 140 * burst,
                                  height: 120 + 140 * burst,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: ink, width: 3),
                                  ),
                                ),
                              ),
                            Opacity(
                              opacity: (0.15 + 0.85 * fall).clamp(0.0, 1.0),
                              child: Transform.rotate(
                                angle: 0.25 * (1 - fall),
                                child: Transform.scale(
                                  scale: 2.3 - 1.3 * fall,
                                  child: stamp,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Opacity(
                      opacity: reveal,
                      child: Column(
                        children: [
                          Text(
                            copy.title,
                            textAlign: TextAlign.center,
                            style: text.headlineSmall?.copyWith(
                              color: onScrim,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            copy.subtitle,
                            textAlign: TextAlign.center,
                            style: text.bodyLarge?.copyWith(color: onScrim),
                          ),
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Nice!'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
