/// Switches for features that exist in the code but aren't part of the
/// current release. Flip a flag to bring the feature back: its routes and
/// entry points check these. The ones that aren't `const` are set only by
/// tests, which turn them on to keep the hidden screens covered.
class FeatureFlags {
  FeatureFlags._();

  /// Guides, gear, events, stays, transport, rewards and creator mode. Off for
  /// version 1: these screens still run on sample data, which users would
  /// mistake for real listings, prices and points.
  static const bool ecosystem = false;

  /// Explorer rewards (redeeming points) and creator mode (earning from
  /// routes). Stay off even if the ecosystem comes back, until there is a
  /// real programme behind them. On the Trello board under Backlog.
  static bool rewards = false;
  static bool creatorMode = false;

  /// Groups, meetups (group adventures), their chat and group live map.
  /// On the Trello board under Backlog.
  static bool groups = false;

  /// XP as users see it: the XP card and levels, "+50 XP" labels, rank
  /// styles, the leaderboard, daily challenges and how-XP-works guides.
  /// Trips still work XP out and save it, so nobody loses any when this
  /// comes back. On the Trello board under Backlog.
  static bool xp = false;

  /// Achievements: the Stars tile on You and the achievements screen.
  /// Progress is still worked out from trips, so nothing is lost when this
  /// comes back. On the Trello board under Backlog.
  static bool achievements = false;

  /// Sends each finished trip to the `verifyTrip` Cloud Function so XP is
  /// judged on the server too. Turn on only after the function is deployed
  /// (see ACHIEVEMENT_RULES.md), otherwise every trip logs a failed call.
  static const bool serverVerifiedXp = false;
}
