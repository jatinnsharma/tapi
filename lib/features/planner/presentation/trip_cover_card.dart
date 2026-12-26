import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/scenery.dart';
import '../data/trip_cover.dart';
import '../domain/trip_plan.dart';

/// A trip as a card: the photo of where it goes with [header] in white on
/// it, and [body] under it. The same on Home, in Trips and on the trip.
class TripCoverCard extends ConsumerWidget {
  const TripCoverCard({
    super.key,
    required this.plan,
    required this.header,
    this.body,
    this.topLeft,
    this.topRight,
    this.topSpace = 56,
    this.onTap,
  });

  final TripPlan plan;
  final Widget header;
  final Widget? body;
  final Widget? topLeft;
  final Widget? topRight;

  /// Clear photo above the words.
  final double topSpace;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final city = ref.watch(tripCoverProvider(tripCoverKey(plan))).value;
    final colors = AppColors.of(context);
    final shape = BorderRadius.circular(AppRadius.lg);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: colors.isDark ? AppElevation.level0 : AppElevation.card,
      ),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: BorderSide(color: colors.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              PhotoHeader(
                photoUrl: city?.imageUrl,
                topSpace: topSpace,
                topLeft: topLeft,
                topRight: topRight,
                child: header,
              ),
              ?body,
            ],
          ),
        ),
      ),
    );
  }
}

/// A trip's name in white on its photo, with the line under it ("Tue 29 Dec
/// – Sat 2 Jan").
class TripCoverTitle extends StatelessWidget {
  const TripCoverTitle({super.key, required this.title, this.label, this.line});

  /// A short line over the title ("DAY 2 OF 5").
  final String? label;
  final String title;
  final String? line;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Text(
            label!.toUpperCase(),
            style: text.labelMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.headlineSmall?.copyWith(color: Colors.white),
        ),
        if (line != null) ...[
          const SizedBox(height: 2),
          Text(line!, style: text.bodyMedium?.copyWith(color: Colors.white)),
        ],
      ],
    );
  }
}
