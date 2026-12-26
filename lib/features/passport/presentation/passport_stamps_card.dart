import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../application/passport_service.dart';

/// Passport tab entry to the stamps: how many cities, and the latest one.
class PassportStampsCard extends ConsumerWidget {
  const PassportStampsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stamps = ref.watch(passportStampsProvider).value;
    final count = stamps?.length ?? 0;
    final subtitle = stamps == null
        ? 'Loading…'
        : count == 0
        ? 'Reach a place on a trip to earn your first city stamp.'
        : 'Latest: ${stamps.last.city.name}';

    return SoftCard(
      padding: const EdgeInsets.all(16),
      onTap: () => context.go('/passport-stamps'),
      child: Row(
        children: [
          const FeatureIcon(
            icon: Icons.approval_rounded,
            feature: FeatureTint.passport,
            size: 52,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 0
                      ? 'Passport stamps'
                      : '$count ${count == 1 ? 'city' : 'cities'} stamped',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                MutedText(subtitle),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: AppColors.of(context).textSecondary,
          ),
        ],
      ),
    );
  }
}
