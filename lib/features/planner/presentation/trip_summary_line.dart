import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../domain/trip_plan.dart';
import '../domain/trip_summary.dart';

/// "3 days · 2 nights" over "Leave Thu 5:50 PM · Back Mon 6:30 AM" at the top
/// of a trip, leading to Getting there ([onChooseTravel]). Without a journey
/// yet it asks to choose one.
class TripSummaryLine extends StatelessWidget {
  const TripSummaryLine({super.key, required this.plan, this.onChooseTravel});

  final TripPlan plan;
  final VoidCallback? onChooseTravel;

  @override
  Widget build(BuildContext context) {
    final summary = tripSummaryFor(plan);
    final language = plan.language ?? 'en';
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final muted = text.bodyMedium?.copyWith(color: colors.textSecondary);
    return SoftCard(
      key: const ValueKey('trip-summary'),
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      onTap: onChooseTravel,
      child: Row(
        children: [
          FeatureIcon(
            icon: plan.ownCar == null
                ? Icons.directions_bus_filled_outlined
                : Icons.directions_car_outlined,
            feature: FeatureTint.travel,
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (summary.times(language) case final times?) ...[
                  Text(summary.basics(language), style: text.titleSmall),
                  Text(times, style: muted),
                ] else if (onChooseTravel == null)
                  Text(summary.basics(language), style: text.titleSmall)
                else ...[
                  Text(
                    TripSummary.chooseLabel(language),
                    style: text.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  Text(summary.basics(language), style: muted),
                ],
              ],
            ),
          ),
          if (onChooseTravel != null)
            Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
        ],
      ),
    );
  }
}
