const List<String> interestOptions = [
  'Nature',
  'Photography',
  'Heritage',
  'History',
  'Architecture',
  'Art',
  'Culture',
  'Shopping',
  'Sunrise',
  'Sunset',
  'Hidden gems',
  'Adventure',
  'Local experiences',
];

const List<String> durationOptions = [
  '30 minutes',
  '1 hour',
  '2 hours',
  '3 hours',
  'Half day',
  'Full day',
  'Multiple days',
];

const List<String> difficultyOptions = [
  'Beginner',
  'Easy',
  'Moderate',
  'Hard',
  'Expert',
];

const List<String> budgetOptions = ['Budget', 'Moderate', 'Luxury'];

const List<String> walkingOptions = ['A little', 'Some', 'Lots'];

const List<String> socialPreferenceOptions = [
  'Solo',
  'Friends',
  'Family',
  'Group',
  'Meet explorers',
];

class UserPreferences {
  const UserPreferences({
    this.interests = const {},
    this.duration,
    this.difficulty,
    this.socialPreference,
    this.budget,
    this.walking,
  });

  final Set<String> interests;
  final String? duration;
  final String? difficulty;
  final String? socialPreference;

  /// One of [budgetOptions]: sets the trip planner's budget.
  final String? budget;

  /// One of [walkingOptions]: how much walking the trip planner plans.
  final String? walking;

  bool get hasAnyPreference =>
      interests.isNotEmpty ||
      duration != null ||
      difficulty != null ||
      socialPreference != null ||
      budget != null ||
      walking != null;

  /// A copy with the given answers changed; null takes an answer back.
  UserPreferences copyWith({
    Set<String>? interests,
    Object? duration = _same,
    Object? difficulty = _same,
    Object? socialPreference = _same,
    Object? budget = _same,
    Object? walking = _same,
  }) {
    String? pick(Object? value, String? old) =>
        identical(value, _same) ? old : value as String?;
    return UserPreferences(
      interests: interests ?? this.interests,
      duration: pick(duration, this.duration),
      difficulty: pick(difficulty, this.difficulty),
      socialPreference: pick(socialPreference, this.socialPreference),
      budget: pick(budget, this.budget),
      walking: pick(walking, this.walking),
    );
  }

  static const _same = Object();
}
