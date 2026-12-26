import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/services/battery_settings_service.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../notifications/application/reminder_settings_service.dart';
import '../application/preferences_service.dart';
import '../domain/user_preferences.dart';

/// `/preferences`: how you like to travel, which every new plan starts from,
/// and the reminders. Every change is saved at once; there's no button to
/// forget.
class PreferencesScreen extends ConsumerWidget {
  const PreferencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(userPreferencesProvider);
    final notifier = ref.read(userPreferencesProvider.notifier);

    /// Changes one answer and keeps it.
    ValueChanged<String?> keep(void Function(String?) set) => (value) {
      set(value);
      notifier.save();
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Preferences')),
      body: loaded.when(
        loading: () => const _PreferencesSkeleton(),
        error: (error, _) => Padding(
          padding: AppSpacing.page,
          child: ErrorState(
            error: error,
            onRetry: () => ref.invalidate(userPreferencesProvider),
          ),
        ),
        data: (preferences) => ListView(
          padding: AppSpacing.page,
          children: [
            const MutedText(
              'Every new plan starts from these. Changes are saved as you '
              'make them.',
            ),
            const SizedBox(height: 16),
            _Question(
              icon: Icons.favorite_outline_rounded,
              feature: FeatureTint.memories,
              title: 'What you like',
              hint: 'The trip planner picks places like these first.',
              children: [
                for (final interest in interestOptions)
                  CategoryChip(
                    label: interest,
                    selected: preferences.interests.contains(interest),
                    onTap: () {
                      notifier.toggleInterest(interest);
                      notifier.save();
                    },
                  ),
              ],
            ),
            _PickOne(
              icon: Icons.group_outlined,
              feature: FeatureTint.passport,
              title: 'Who you travel with',
              hint: 'Fills in "Who\'s going" for a new plan.',
              options: socialPreferenceOptions,
              selected: preferences.socialPreference,
              onSelected: keep(notifier.setSocialPreference),
            ),
            _PickOne(
              icon: Icons.account_balance_wallet_outlined,
              feature: FeatureTint.plan,
              title: 'Trip budget',
              hint: 'For stays, food and how you get around.',
              options: budgetOptions,
              selected: preferences.budget,
              onSelected: keep(notifier.setBudget),
            ),
            _PickOne(
              icon: Icons.speed_rounded,
              feature: FeatureTint.time,
              title: 'Pace',
              hint: 'Easy leaves time to rest. Hard fills the day.',
              options: difficultyOptions,
              selected: preferences.difficulty,
              onSelected: keep(notifier.setDifficulty),
            ),
            _PickOne(
              icon: Icons.directions_walk_rounded,
              feature: FeatureTint.map,
              title: 'Walking',
              hint: 'For anything longer, the plan takes a cab or a bus.',
              options: walkingOptions,
              selected: preferences.walking,
              onSelected: keep(notifier.setWalking),
            ),
            _PickOne(
              icon: Icons.near_me_outlined,
              feature: FeatureTint.explore,
              title: 'A day out near you',
              hint: 'How far "Around you" on Home looks, by the time you have.',
              options: durationOptions,
              selected: preferences.duration,
              onSelected: keep(notifier.setDuration),
            ),
            const _RemindersCard(),
            const SizedBox(height: 12),
            const _BatterySavingCard(),
          ],
        ),
      ),
    );
  }
}

/// A question with one answer; choosing it again takes it back.
class _PickOne extends StatelessWidget {
  const _PickOne({
    required this.icon,
    required this.feature,
    required this.title,
    required this.hint,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final IconData icon;
  final FeatureTint feature;
  final String title;
  final String hint;
  final List<String> options;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => _Question(
    icon: icon,
    feature: feature,
    title: title,
    hint: hint,
    children: [
      for (final option in options)
        CategoryChip(
          label: option,
          selected: selected == option,
          onTap: () => onSelected(selected == option ? null : option),
        ),
    ],
  );
}

/// Battery saving for trips: lower GPS accuracy and fewer updates. Applied
/// the next time a trip starts or resumes.
class _BatterySavingCard extends ConsumerWidget {
  const _BatterySavingCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(batterySavingModeProvider).value ?? false;
    return AppListGroup(
      title: 'Battery',
      children: [
        _Switch(
          title: 'Battery saving on trips',
          line:
              'Uses less GPS: longer trips last longer, but directions update '
              'a little less often.',
          value: enabled,
          onChanged: (value) =>
              ref.read(batterySavingModeProvider.notifier).setEnabled(value),
        ),
      ],
    );
  }
}

class _RemindersCard extends ConsumerWidget {
  const _RemindersCard();

  /// Tells the user why a reminder didn't turn on.
  Future<void> _explainIfRefused(BuildContext context, Future<bool> set) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await set) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Notifications are off for Tabi. Allow them in your phone '
          'settings to get reminders.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(reminderSettingsProvider);
    final notifier = ref.read(reminderSettingsProvider.notifier);

    return AppListGroup(
      title: 'Reminders',
      children: [
        _Switch(
          title: 'Keep your streak',
          line: 'A reminder at 7 PM to go for your walk.',
          value: settings.streakReminders,
          onChanged: (on) =>
              _explainIfRefused(context, notifier.setStreakReminders(on)),
        ),
        if (FeatureFlags.xp)
          _Switch(
            title: 'Daily challenge',
            line: 'At 9 AM, when the day\'s new challenge is ready.',
            value: settings.challengeReminders,
            onChanged: (on) =>
                _explainIfRefused(context, notifier.setChallengeReminders(on)),
          ),
        _Switch(
          title: 'Your friends\' week',
          line: 'On Sundays at 11 AM: see where your friends have been.',
          value: settings.socialReminders,
          onChanged: (on) =>
              _explainIfRefused(context, notifier.setSocialReminders(on)),
        ),
      ],
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.title,
    required this.line,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String line;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: Text(title, style: Theme.of(context).textTheme.bodyLarge),
    subtitle: MutedText(line),
    value: value,
    onChanged: onChanged,
  );
}

/// One question with its choices as chips.
class _Question extends StatelessWidget {
  const _Question({
    required this.icon,
    required this.feature,
    required this.title,
    required this.hint,
    required this.children,
  });

  final IconData icon;
  final FeatureTint feature;
  final String title;

  /// What the answer changes in the app.
  final String hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FeatureIcon(icon: icon, feature: feature, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    MutedText(hint),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: children),
        ],
      ),
    ),
  );
}

class _PreferencesSkeleton extends StatelessWidget {
  const _PreferencesSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: AppSpacing.page,
    child: Shimmer(
      child: Column(
        children: [
          SkeletonBox(height: 220, radius: AppRadius.lg),
          SizedBox(height: 12),
          SkeletonBox(height: 140, radius: AppRadius.lg),
          SizedBox(height: 12),
          SkeletonBox(height: 140, radius: AppRadius.lg),
        ],
      ),
    ),
  );
}
