import 'package:flutter/material.dart';

import 'package:intl/intl.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/scenery.dart';
import '../application/tracking_service.dart';
import '../domain/trip_guard.dart';
import '../domain/adventure_session.dart';

class TripNotCountedChecklist extends StatelessWidget {
  const TripNotCountedChecklist({
    super.key,
    required this.session,
    this.xpNotice,
  });

  final AdventureSession session;
  final String? xpNotice;

  static void showHowXpWorksModal(BuildContext context) {
    final rules = [
      (
        Icons.directions_walk_rounded,
        'Only what you walk',
        'XP is for the part of the trip on foot. The car or bus ride to get '
            'there is recorded separately and does not count as trek.',
      ),
      (
        Icons.timer_outlined,
        'Minimum ${TripGuard.minCompletionMeters} m & '
            '${_minutes(TripGuard.minCompletionSeconds)}',
        'A counted trip must cover at least '
            '${TripGuard.minCompletionMeters} meters on foot and last at '
            'least ${_minutes(TripGuard.minCompletionSeconds)}.',
      ),
      (
        Icons.social_distance_rounded,
        'Start distance from places',
        'Start at least ${TripGuard.minStartDistanceMeters.round()} meters '
            'away from a place for reaching it to count.',
      ),
      (
        Icons.camera_alt_outlined,
        'A photo at the place',
        'When you reach a new place, take a photo there with the camera to '
            'confirm it.',
      ),
      (
        Icons.lock_clock_rounded,
        'A daily limit',
        'To keep it fair, you can earn up to '
            '${NumberFormat.decimalPattern('en_IN').format(TrackingService.dailyTripXpCap)} '
            'XP a day from trips. Each place pays XP once every '
            '${TrackingService.placeCooldown.inDays} days.',
      ),
    ];
    showAppSheet<void>(
      context,
      title: 'How Tabi XP works',
      body: AppListGroup(
        children: [
          for (final (icon, title, body) in rules)
            AppListTile(
              leading: FeatureIcon(
                icon: icon,
                feature: FeatureTint.explore,
                size: 44,
              ),
              title: title,
              subtitle: body,
              subtitleLines: 5,
            ),
        ],
      ),
      action: AppButton(
        label: 'Got it',
        expand: true,
        onPressed: () => Navigator.of(context).pop(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final note = xpNotice ?? '';
    final noGpsFlag = !note.contains('jump') && !note.contains('mock');
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    Widget check(bool passed, String label) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            passed ? Icons.check_circle_rounded : Icons.cancel_rounded,
            color: passed ? colors.success : colors.danger,
            semanticLabel: passed ? 'Done' : 'Missing',
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: passed ? text.bodyMedium : text.titleSmall,
            ),
          ),
        ],
      ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What a trip needs to count', style: text.titleSmall),
          const SizedBox(height: 6),
          check(
            session.trekMeters >= TripGuard.minCompletionMeters,
            'At least ${TripGuard.minCompletionMeters} m on foot '
            '(you walked ${session.trekMeters.round()} m)',
          ),
          check(
            session.trekSeconds >= TripGuard.minCompletionSeconds,
            'At least ${_minutes(TripGuard.minCompletionSeconds)} on foot '
            '(yours: ${session.trekSeconds ~/ 60} min '
            '${session.trekSeconds % 60} s)',
          ),
          check(noGpsFlag, 'A steady GPS signal'),
          if (note.contains('started less than'))
            check(
              false,
              'A start at least ${TripGuard.minStartDistanceMeters.round()} m '
              'from the place',
            ),
          if (note.contains('confirmation photo'))
            check(false, 'A photo taken at the place'),
          if (FeatureFlags.xp)
            Align(
              alignment: Alignment.centerRight,
              child: AppButton.tertiary(
                label: 'How XP works',
                onPressed: () => showHowXpWorksModal(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// "2 minutes" / "1 minute" for a rule given in seconds.
String _minutes(int seconds) {
  final m = seconds ~/ 60;
  return '$m ${m == 1 ? 'minute' : 'minutes'}';
}
