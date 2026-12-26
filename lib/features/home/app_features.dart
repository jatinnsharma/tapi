import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/feature_flags.dart';
import '../../core/config/memories_api.dart';
import '../../core/theme/app_theme.dart';

/// One thing the app does: a tile on Home, a row in "Everything in Tabi".
class AppFeature {
  const AppFeature({
    required this.icon,
    required this.name,
    required this.what,
    required this.route,
    required this.tint,
    this.isTab = false,
  });

  final IconData icon;
  final String name;

  /// What it does for you, in one plain sentence.
  final String what;
  final String route;
  final FeatureTint tint;

  /// Opens one of the tabs at the bottom, not a page on top.
  final bool isTab;

  void open(BuildContext context) =>
      isTab ? context.go(route) : context.push(route);
}

typedef FeatureGroup = ({String title, String line, List<AppFeature> features});

const plannerFeature = AppFeature(
  icon: Icons.route_rounded,
  name: 'Trip planner',
  what: 'Say where and when. Get a plan for every day, with the cost.',
  route: '/trip-planner',
  tint: FeatureTint.plan,
);
const meetUpFeature = AppFeature(
  icon: Icons.group_add_outlined,
  name: 'Meet from different cities',
  what: 'See where to meet and how each friend gets there.',
  route: '/trip-planner',
  tint: FeatureTint.plan,
);
const whenToGoFeature = AppFeature(
  icon: Icons.event_available_rounded,
  name: 'When can I go?',
  what: 'Turns long weekends and your office leave into trip dates.',
  route: '/leave-planner',
  tint: FeatureTint.time,
);
const tripsFeature = AppFeature(
  icon: Icons.luggage_outlined,
  name: 'My trips',
  what: 'Every plan you saved: running now, coming up and past.',
  route: '/trips',
  tint: FeatureTint.plan,
  isTab: true,
);
const wishlistFeature = AppFeature(
  icon: Icons.bookmark_outline_rounded,
  name: 'Wishlist',
  what: 'Places you saved to visit later.',
  route: '/wishlist',
  tint: FeatureTint.explore,
);
const gettingAroundFeature = AppFeature(
  icon: Icons.directions_bus_filled_outlined,
  name: 'Getting around',
  what: 'Buses, trains, flights and taxis: when, how much, from where.',
  route: '/getting-around',
  tint: FeatureTint.travel,
);
const searchFeature = AppFeature(
  icon: Icons.search_rounded,
  name: 'Search',
  what: 'Find any city, village or place in India.',
  route: '/search',
  tint: FeatureTint.explore,
);
const mapFeature = AppFeature(
  icon: Icons.map_outlined,
  name: 'Map',
  what: 'What is around you, and where you have been.',
  route: '/map',
  tint: FeatureTint.map,
);
const exploreFeature = AppFeature(
  icon: Icons.directions_walk_rounded,
  name: 'Start exploring',
  what: 'Records your walk or trek and the places you reach.',
  route: '/tracking',
  tint: FeatureTint.map,
);
const safetyFeature = AppFeature(
  icon: Icons.health_and_safety_outlined,
  name: 'Safety & SOS',
  what: 'Emergency numbers for India and the people to call for you.',
  route: '/safety',
  tint: FeatureTint.safety,
);
const passportFeature = AppFeature(
  icon: Icons.approval_outlined,
  name: 'Passport',
  what: 'A stamp for every city you reach.',
  route: '/passport-stamps',
  tint: FeatureTint.passport,
  isTab: true,
);
const memoriesFeature = AppFeature(
  icon: Icons.photo_library_outlined,
  name: 'Memories',
  what: 'Your photos and videos, kept with the place you took them.',
  route: '/memories',
  tint: FeatureTint.memories,
);
const journalFeature = AppFeature(
  icon: Icons.menu_book_outlined,
  name: 'Journal',
  what: 'Every walk and trek you recorded, with its route and photos.',
  route: '/journal',
  tint: FeatureTint.memories,
);
const calendarFeature = AppFeature(
  icon: Icons.calendar_month_outlined,
  name: 'Calendar',
  what: 'Which days you were out, month by month.',
  route: '/calendar',
  tint: FeatureTint.time,
);
const routesFeature = AppFeature(
  icon: Icons.timeline_rounded,
  name: 'My exploration map',
  what: 'All your routes on one map. Make a poster of it.',
  route: '/heatmap',
  tint: FeatureTint.map,
);
const regionsFeature = AppFeature(
  icon: Icons.pie_chart_outline_rounded,
  name: 'Regions',
  what: 'How much of each city, district and state you have seen.',
  route: '/regions',
  tint: FeatureTint.passport,
);
const friendsFeature = AppFeature(
  icon: Icons.people_outline_rounded,
  name: 'Friends',
  what: 'Add friends, share a trip and see their stamps.',
  route: '/social',
  tint: FeatureTint.memories,
);
const activityFeature = AppFeature(
  icon: Icons.dynamic_feed_rounded,
  name: 'Activity',
  what: 'What your friends have been up to.',
  route: '/activity-feed',
  tint: FeatureTint.explore,
);
const communityFeature = AppFeature(
  icon: Icons.public_rounded,
  name: 'Community memories',
  what: 'Photos and videos other travellers shared.',
  route: '/community-memories',
  tint: FeatureTint.memories,
);
const preferencesFeature = AppFeature(
  icon: Icons.tune_rounded,
  name: 'Preferences',
  what: 'What you like, your pace and budget, for every new plan.',
  route: '/preferences',
  tint: FeatureTint.plan,
);
const settingsFeature = AppFeature(
  icon: Icons.settings_outlined,
  name: 'Settings',
  what: 'Your account, privacy, reminders and offline maps.',
  route: '/settings',
  tint: FeatureTint.travel,
);

/// The tiles on Home: what people open most, one tap away.
const homeFeatures = [
  plannerFeature,
  gettingAroundFeature,
  whenToGoFeature,
  mapFeature,
  wishlistFeature,
  memoriesFeature,
  friendsFeature,
  safetyFeature,
];

/// Everything the app does, by when you need it.
List<FeatureGroup> featureGroups() => [
  (
    title: 'Before the trip',
    line: 'Decide where, when and with whom',
    features: const [plannerFeature, meetUpFeature, whenToGoFeature, searchFeature, wishlistFeature, tripsFeature],
  ),
  (
    title: 'On the way and there',
    line: 'Reach, look around and stay safe',
    features: const [gettingAroundFeature, mapFeature, exploreFeature, safetyFeature],
  ),
  (
    title: 'Your memories',
    line: 'Kept for you while you travel',
    features: const [
      passportFeature,
      memoriesFeature,
      journalFeature,
      calendarFeature,
      routesFeature,
      regionsFeature,
    ],
  ),
  (
    title: 'Friends',
    line: 'Travel together, near or far',
    features: [
      friendsFeature,
      activityFeature,
      // Needs the memories server, which not every build has.
      if (memoriesApiUrl.isNotEmpty) communityFeature,
      if (FeatureFlags.groups)
        const AppFeature(
          icon: Icons.groups_outlined,
          name: 'Groups',
          what: 'Plan and chat with a group.',
          route: '/groups',
          tint: FeatureTint.travel,
        ),
    ],
  ),
  (
    title: 'Make it yours',
    line: 'Tell Tabi how you like to travel',
    features: const [preferencesFeature, settingsFeature],
  ),
];
