import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/config/feature_flags.dart';
import 'package:real_world_exploration/features/notifications/application/reminder_settings_service.dart';
import 'package:real_world_exploration/features/notifications/domain/reminder_schedule.dart';
import 'package:real_world_exploration/features/tracking/domain/trip_guard.dart';

void main() {
  test('rewards, creator mode, groups, XP and achievements are hidden', () {
    expect(FeatureFlags.ecosystem, isFalse);
    expect(FeatureFlags.rewards, isFalse);
    expect(FeatureFlags.creatorMode, isFalse);
    expect(FeatureFlags.groups, isFalse);
    expect(FeatureFlags.xp, isFalse);
    expect(FeatureFlags.achievements, isFalse);
  });

  test('without XP, trip rules say whether the trip counts', () {
    for (final denial in XpDenial.values) {
      expect(denial.message, isNot(contains('XP')), reason: denial.name);
    }
    FeatureFlags.xp = true;
    addTearDown(() => FeatureFlags.xp = false);
    expect(XpDenial.mockLocation.message, contains('earn XP'));
  });

  test('without XP, no daily-challenge reminder', () {
    const all = ReminderSettings(
      streakReminders: true,
      challengeReminders: true,
      socialReminders: true,
    );
    expect(remindersFor(all), isNot(contains(challengeReminder)));
    FeatureFlags.xp = true;
    addTearDown(() => FeatureFlags.xp = false);
    expect(remindersFor(all), contains(challengeReminder));
  });
}
