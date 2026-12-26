import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../../core/ui/confirm_destructive.dart';
import '../domain/trip_groups.dart';
import '../data/saved_trips_repository.dart';
import '../domain/trip_plan.dart';
import 'trip_cover_card.dart';

class MyTripsScreen extends ConsumerWidget {
  const MyTripsScreen({super.key});

  Future<void> _deleteTrip(
    BuildContext context,
    WidgetRef ref,
    TripPlan plan,
  ) async {
    final uid = ref.read(tripSyncUidProvider);
    // Someone else's shared trip is left, not deleted: they keep it.
    final leaving = uid != null && !plan.isOwnedBy(uid);
    final confirmed = await confirmDestructive(
      context,
      title: leaving ? 'Leave this trip?' : 'Delete this trip?',
      message: leaving
          ? 'You\'ll stop seeing "${plan.title}". The friend who shared it '
                'keeps their copy.'
          : plan.isShared
          ? 'This removes "${plan.title}" for everyone it\'s shared with.'
          : '"${plan.title}" will be removed from this phone and your '
                'account.',
      confirmLabel: leaving ? 'Leave trip' : 'Delete trip',
    );
    if (!confirmed) return;
    await ref.read(savedTripsListProvider.notifier).delete(plan.id);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(leaving ? 'Left the trip' : 'Trip deleted')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripsAsync = ref.watch(savedTripsListProvider);
    final uid = ref.watch(tripSyncUidProvider);
    final hasTrips = tripsAsync.value?.isNotEmpty ?? false;
    Future<void> refresh() =>
        ref.read(savedTripsListProvider.notifier).refresh();

    return Scaffold(
      // A tab now (Trips), so no back arrow.
      appBar: AppBar(
        titleSpacing: 20,
        title: Text(
          'Trips',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
      body: SafeArea(
        child: tripsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => ErrorState(
            error: err,
            onRetry: () => ref.invalidate(savedTripsListProvider),
          ),
          data: (trips) {
            if (trips.isEmpty) {
              // Scrollable so pull-to-refresh can fetch trips from the cloud.
              return RefreshIndicator(
                onRefresh: refresh,
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: constraints.maxHeight,
                      child: GateCard(
                        icon: Icons.luggage_outlined,
                        title: 'No trips yet',
                        message:
                            'Tell us where you\'re going and get a day-by-day '
                            'plan with real places, saved on this phone.',
                        actionLabel: 'Plan a trip',
                        onAction: () => context.push('/trip-planner'),
                      ),
                    ),
                  ),
                ),
              );
            }

            final groups = groupTrips(trips, DateTime.now());
            return RefreshIndicator(
              onRefresh: refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                // Room for the button floating over the list.
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                children: [
                  for (final MapEntry(key: group, value: plans)
                      in groups.entries) ...[
                    SectionHeader(
                      title: group.label,
                      subtitle: group.line,
                      padding: const EdgeInsets.only(top: 8, bottom: 12),
                    ),
                    for (final plan in plans) ...[
                      TripCard(
                        plan: plan,
                        highlight: group == TripGroup.now,
                        sharedWithMe: uid != null && !plan.isOwnedBy(uid),
                        onOpen: () => context.push('/trips/${plan.id}'),
                        onDelete: () => _deleteTrip(context, ref, plan),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ],
              ),
            );
          },
        ),
      ),
      // Empty, the page's own button does this.
      floatingActionButton: hasTrips
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('Plan a trip'),
              onPressed: () => context.push('/trip-planner'),
            )
          : null,
    );
  }
}

/// A saved trip on a photo of the place: when, how far along, and who it's
/// shared with.
class TripCard extends StatelessWidget {
  const TripCard({
    super.key,
    required this.plan,
    required this.onOpen,
    required this.onDelete,
    this.highlight = false,
    this.sharedWithMe = false,
  });

  final TripPlan plan;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  /// Happening now: said on the photo.
  final bool highlight;

  /// Someone else's shared trip: "Leave" instead of "Delete".
  final bool sharedWithMe;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final dates = tripDates(plan);
    final dayFormat = DateFormat('EEE d MMM');
    final days = plan.days.isEmpty ? plan.daysCount : plan.days.length;
    final when = dates == null
        ? 'No dates yet'
        : days <= 1
        ? dayFormat.format(dates.start)
        : '${dayFormat.format(dates.start)} – ${dayFormat.format(dates.end)}';
    final total = plan.totalStops;
    final done = completedStops(plan);

    return TripCoverCard(
      plan: plan,
      onTap: onOpen,
      topLeft: highlight
          ? const PhotoLabel('Happening now', icon: Icons.near_me_rounded)
          : null,
      topRight: PopupMenuButton<String>(
        tooltip: 'Trip options',
        icon: const PhotoButtonFace(Icons.more_vert_rounded),
        onSelected: (_) => onDelete(),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'delete',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                sharedWithMe
                    ? Icons.logout_rounded
                    : Icons.delete_outline_rounded,
              ),
              title: Text(sharedWithMe ? 'Leave trip' : 'Delete trip'),
            ),
          ),
        ],
      ),
      header: TripCoverTitle(
        title: plan.title,
        line: [
          when,
          '$days ${days == 1 ? 'day' : 'days'}',
          plan.companion.label,
        ].join(' · '),
      ),
      body: total == 0 && !plan.isShared
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (total > 0) ...[
                    if (done > 0) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        child: LinearProgressIndicator(
                          value: done / total,
                          minHeight: 8,
                          backgroundColor: colors.surfaceMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      done == 0
                          ? '$total stops planned'
                          : '$done of $total stops done',
                      style: text.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                  if (plan.isShared) ...[
                    if (total > 0) const SizedBox(height: 8),
                    Tag(
                      sharedWithMe
                          ? 'Shared with you'
                          : 'Shared with ${plan.memberUids.length - 1} '
                                '${plan.memberUids.length == 2 ? 'friend' : 'friends'}',
                      icon: Icons.group_outlined,
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
