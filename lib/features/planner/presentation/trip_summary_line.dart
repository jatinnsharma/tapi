import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/trip_plan.dart';
import '../domain/trip_summary.dart';

/// "3 days · 2 nights · Leave Thu 5:50 PM (HRTC from ISBT 43) · Back Mon
/// 6:30 AM" at the top of a trip. Without a journey yet, a link to choose
/// one ([onChooseTravel], Getting there).
class TripSummaryLine extends StatelessWidget {
  const TripSummaryLine({super.key, required this.plan, this.onChooseTravel});

  final TripPlan plan;
  final VoidCallback? onChooseTravel;

  @override
  Widget build(BuildContext context) {
    final summary = tripSummaryFor(plan);
    final language = plan.language ?? 'en';
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: AppColors.of(context).textSecondary,
    );
    if (summary.hasJourney || onChooseTravel == null) {
      return Text(
        summary.line(language, true),
        key: const ValueKey('trip-summary'),
        style: style,
      );
    }
    return Wrap(
      key: const ValueKey('trip-summary'),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('${summary.basics(language)} · ', style: style),
        TextButton(
          onPressed: onChooseTravel,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(48, 48),
          ),
          child: Text(TripSummary.chooseLabel(language)),
        ),
      ],
    );
  }
}
