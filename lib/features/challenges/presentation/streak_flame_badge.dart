import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/scenery.dart';
import '../application/streak_service.dart';
import '../domain/streak_data.dart';

/// How many days in a row the user has walked, as a small flame. Tap it for
/// what it means. Nothing shows until there's a first day.
class StreakFlameBadge extends ConsumerWidget {
  const StreakFlameBadge({super.key});

  static String _days(int n) => n == 1 ? '1 day' : '$n days';

  void _showStreakDetails(BuildContext context, StreakData data) {
    showAppSheet<void>(
      context,
      title: '${_days(data.currentStreak)} in a row',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatusBanner(
            kind: data.completedToday ? StatusKind.success : StatusKind.info,
            title: data.completedToday
                ? 'You walked today: your streak is safe'
                : 'Walk today to keep your streak',
          ),
          const SizedBox(height: 16),
          AppListGroup(
            children: [
              AppListTile(
                leading: const FeatureIcon(
                  icon: Icons.emoji_events_outlined,
                  feature: FeatureTint.explore,
                  size: 44,
                ),
                title: 'Your best: ${_days(data.bestStreak)}',
                subtitle: 'The most days in a row so far',
              ),
              AppListTile(
                leading: const FeatureIcon(
                  icon: Icons.ac_unit_rounded,
                  feature: FeatureTint.travel,
                  size: 44,
                ),
                title: data.freezesAvailable == 1
                    ? '1 day off saved up'
                    : '${data.freezesAvailable} days off saved up',
                subtitle:
                    'A day off keeps your streak when you miss a day. You '
                    'get one for every 7 days in a row.',
                subtitleLines: 3,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(streakDataProvider).value;
    // A cold flame with a 0 tells nobody anything: it comes with the first
    // day.
    if (data == null || data.currentStreak == 0) return const SizedBox.shrink();
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      label: '${_days(data.currentStreak)} in a row',
      excludeSemantics: true,
      onTap: () => _showStreakDetails(context, data),
      child: InkWell(
        onTap: () => _showStreakDetails(context, data),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: SizedBox(
          height: 48,
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    size: 20,
                    // Lit once today's walk is done.
                    color: data.completedToday
                        ? colors.tint(FeatureTint.explore).fg
                        : colors.textDisabled,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${data.currentStreak}',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.textPrimary,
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
