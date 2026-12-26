import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../home/app_features.dart';
import '../../profile/profile_screen.dart' show tripDateLabel;
import '../../tracking/data/adventure_repository.dart';
import '../../tracking/domain/adventure_session.dart';
import 'adventure_detail_screen.dart';

final journalAdventuresProvider =
    FutureProvider.autoDispose<List<AdventureSession>>((ref) {
      return ref
          .watch(adventureRepositoryProvider)
          .getRecentAdventures(limit: 100);
    });

/// `/journal`: every walk and trek the app recorded, newest first, under its
/// month.
class JournalScreen extends ConsumerWidget {
  const JournalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(journalAdventuresProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(journalFeature.name),
        actions: [
          AppIconButton(
            icon: calendarFeature.icon,
            tooltip: calendarFeature.name,
            onPressed: () => context.push('/calendar'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: trips.when(
        loading: () => const Padding(
          padding: AppSpacing.page,
          child: Shimmer(
            child: Column(
              children: [
                SkeletonBox(height: 78, radius: AppRadius.lg),
                SizedBox(height: 12),
                SkeletonBox(height: 78, radius: AppRadius.lg),
                SizedBox(height: 12),
                SkeletonBox(height: 78, radius: AppRadius.lg),
              ],
            ),
          ),
        ),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () => ref.invalidate(journalAdventuresProvider),
        ),
        data: (trips) {
          if (trips.isEmpty) {
            return GateCard(
              icon: journalFeature.icon,
              feature: journalFeature.tint,
              title: 'Your journal starts with a walk',
              message:
                  'Each walk or trek you record is kept here, with its route '
                  'and photos.',
              actionLabel: exploreFeature.name,
              onAction: () => exploreFeature.open(context),
            );
          }
          final months = <DateTime, List<AdventureSession>>{};
          for (final t in trips) {
            final at = t.startedAt.toLocal();
            months.putIfAbsent(DateTime(at.year, at.month), () => []).add(t);
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(journalAdventuresProvider),
            child: ListView(
              padding: AppSpacing.page,
              children: [
                for (final MapEntry(key: month, value: trips) in months.entries)
                  AppListGroup(
                    title: DateFormat('MMMM y').format(month),
                    children: [
                      for (final trip in trips) _JournalRow(trip: trip),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _JournalRow extends StatelessWidget {
  const _JournalRow({required this.trip});

  final AdventureSession trip;

  @override
  Widget build(BuildContext context) {
    final (icon, note) = switch (trip.status) {
      AdventureStatus.completed => (Icons.hiking_rounded, null),
      AdventureStatus.active => (Icons.play_arrow_rounded, 'running now'),
      AdventureStatus.paused => (Icons.pause_rounded, 'paused'),
      AdventureStatus.discarded => (Icons.close_rounded, 'discarded'),
      AdventureStatus.unverified => (
        Icons.help_outline_rounded,
        'not counted',
      ),
    };
    return AppListTile(
      leading: FeatureIcon(icon: icon, feature: FeatureTint.map, size: 44),
      title: trip.title,
      subtitle: [
        tripDateLabel(trip.startedAt, DateTime.now()),
        '${(trip.trekMeters / 1000).toStringAsFixed(1)} km on foot',
        if (FeatureFlags.xp) '+${trip.xpEarned} XP',
        ?note,
      ].join(' · '),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: AppColors.of(context).textSecondary,
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AdventureDetailScreen(adventureId: trip.id),
        ),
      ),
    );
  }
}
