import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../features/home/features_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/journal/presentation/adventure_detail_screen.dart';
import '../../features/journal/presentation/journal_screen.dart';
import '../../features/map/map_screen.dart';
import '../../features/journal/presentation/calendar_screen.dart';
import '../../features/memories/presentation/community_memories_screen.dart';
import '../../features/memories/presentation/memories_gallery_screen.dart';
import '../../features/preferences/presentation/preferences_screen.dart';
import '../../features/social/data/social_repository.dart';
import '../../features/social/presentation/activity_feed_screen.dart';
import '../../features/social/presentation/footprint_screen.dart';
import '../../features/social/presentation/leaderboard_screen.dart';
import '../../features/social/presentation/group_adventures_screen.dart';
import '../../features/social/presentation/group_chat_screen.dart';
import '../../features/social/presentation/group_detail_screen.dart';
import '../../features/social/presentation/group_live_map_screen.dart';
import '../../features/social/presentation/groups_screen.dart';
import '../../features/wishlist/presentation/wishlist_screen.dart';
import '../../features/safety/presentation/safety_screen.dart';
import '../../features/passport/presentation/friend_passport_screen.dart';
import '../../features/passport/presentation/passport_book_screen.dart';
import '../../features/heatmap/presentation/heatmap_screen.dart';
import '../../features/profile/achievements_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/social/presentation/social_screen.dart';
import '../../features/tracking/domain/directions.dart';
import '../../features/tracking/presentation/tracking_screen.dart';
import '../config/feature_flags.dart';
import '../../features/ecosystem/presentation/ecosystem_screen.dart';
import '../../features/ecosystem/presentation/events_screen.dart';
import '../../features/ecosystem/presentation/gear_screen.dart';
import '../../features/ecosystem/presentation/guides_screen.dart';
import '../../features/ecosystem/presentation/accommodation_screen.dart';
import '../../features/ecosystem/presentation/transport_screen.dart';
import '../../features/ecosystem/presentation/creator_mode_screen.dart';
import '../../features/ecosystem/presentation/rewards_screen.dart';
import '../../features/onboarding/application/onboarding_service.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/explore/domain/area.dart';
import '../../features/explore/presentation/city_detail_screen.dart';
import '../../features/explore/presentation/widgets/explore_search_bar.dart';
import '../../features/planner/presentation/leave_planner_screen.dart';
import '../../features/planner/presentation/trip_planner_screen.dart';
import '../../features/planner/presentation/my_trips_screen.dart';
import '../../features/planner/presentation/trip_route_screen.dart';
import '../../features/settings/presentation/credits_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import 'main_layout.dart';
import 'page_not_found.dart';
import '../../features/profile/regions_screen.dart';
import '../../features/social/presentation/privacy_screen.dart';
import '../../features/album/presentation/trip_album_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  // Read, not watched: finishing onboarding must not rebuild the router
  // (that would drop the navigation in progress). The redirect below reads
  // the current value on every navigation.
  final onboardingDone = ref.read(onboardingCompletedProvider);

  return GoRouter(
    initialLocation: startLocation(onboarded: onboardingDone),
    redirect: (context, state) => onboardingRedirect(
      onboarded: ref.read(onboardingCompletedProvider),
      location: state.matchedLocation,
    ),
    errorBuilder: (context, state) => const PageNotFoundScreen(),
    routes: [
      GoRoute(path: '/', redirect: (context, state) => '/explore'),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      // Any area found by search (a village, town, valley or district): the
      // city page for it, listing the places within `km`.
      GoRoute(
        path: '/area',
        builder: (context, state) {
          final q = state.uri.queryParameters;
          final lat = double.tryParse(q['lat'] ?? '');
          final lng = double.tryParse(q['lng'] ?? '');
          return CityDetailScreen.area(
            area: lat == null || lng == null
                ? null
                : areaCity(
                    name: q['name'] ?? 'This area',
                    at: LatLng(lat, lng),
                    state: q['state'],
                    kind: q['kind'],
                  ),
            radiusKm: (double.tryParse(q['km'] ?? '') ?? 10).clamp(2.0, 60.0),
          );
        },
      ),
      // Search as a page: what's opened from it sits on top, so Back comes
      // back to the same search.
      GoRoute(
        path: '/search',
        builder: (context, state) => const SearchScreen(),
      ),
      // Every feature with a line on what it's for.
      GoRoute(
        path: '/features',
        builder: (context, state) => const FeaturesScreen(),
      ),
      GoRoute(
        path: '/city/:cityId',
        builder: (context, state) {
          final cityId = state.pathParameters['cityId']!;
          return CityDetailScreen(cityId: cityId);
        },
      ),
      GoRoute(
        path: '/trip-planner',
        builder: (context, state) {
          final q = state.uri.queryParameters;
          return TripPlannerScreen(
            initialDestination: q['destination'],
            initialCityId: q['cityId'],
            initialFrom: q['from'],
            initialStart: DateTime.tryParse(q['start'] ?? ''),
            initialDays: int.tryParse(q['days'] ?? ''),
          );
        },
      ),
      GoRoute(
        path: '/leave-planner',
        builder: (context, state) => LeavePlannerScreen(
          initialFrom: state.uri.queryParameters['from'],
          initialTo: state.uri.queryParameters['to'],
        ),
      ),
      // Old address of the Trips list: now a tab.
      GoRoute(path: '/my-trips', redirect: (context, state) => '/trips'),
      GoRoute(
        path: '/trips/:tripId',
        builder: (context, state) => TripRouteScreen(
          tripId: state.pathParameters['tripId']!,
          day: int.tryParse(state.uri.queryParameters['day'] ?? '') ?? 0,
        ),
        routes: [
          GoRoute(
            path: 'album',
            builder: (context, state) =>
                TripAlbumScreen(tripId: state.pathParameters['tripId']!),
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
        routes: [
          GoRoute(
            path: 'privacy',
            builder: (context, state) => const PrivacyScreen(),
          ),
          GoRoute(
            path: 'credits',
            builder: (context, state) => const CreditsScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/tracking',
        builder: (context, state) {
          final title = state.uri.queryParameters['title'] ?? 'New Adventure';

          // Started from a place: carries the destination so the screen can
          // guide there step by step, and `autostart` skips the start view.
          final query = state.uri.queryParameters;
          final lat = double.tryParse(query['destLat'] ?? '');
          final lng = double.tryParse(query['destLng'] ?? '');
          final destination = (lat == null || lng == null)
              ? null
              : Destination(
                  id: query['destId'] ?? 'place',
                  name: query['destName'] ?? title,
                  latitude: lat,
                  longitude: lng,
                  xpReward: int.tryParse(query['destXp'] ?? '') ?? 50,
                );

          return TrackingScreen(
            title: title,
            destination: destination,
            autoStart: query['autostart'] == '1',
          );
        },
      ),
      GoRoute(
        path: '/memories',
        builder: (context, state) => const MemoriesGalleryScreen(),
      ),
      GoRoute(
        path: '/community-memories',
        builder: (context, state) => const CommunityMemoriesScreen(),
      ),
      GoRoute(
        path: '/preferences',
        builder: (context, state) => const PreferencesScreen(),
      ),
      GoRoute(
        path: '/wishlist',
        builder: (context, state) => const WishlistScreen(),
      ),
      GoRoute(
        path: '/safety',
        builder: (context, state) => const SafetyScreen(),
      ),
      // Opened from Home and Me; no longer tabs (four tabs are easier).
      GoRoute(
        path: '/map',
        builder: (context, state) => const MapScreen(),
      ),
      GoRoute(
        path: '/social',
        builder: (context, state) => const SocialScreen(),
      ),
      GoRoute(
        path: '/heatmap',
        builder: (context, state) => const HeatmapScreen(),
      ),
      GoRoute(
        path: '/activity-feed',
        builder: (context, state) => const ActivityFeedScreen(),
      ),
      if (FeatureFlags.groups)
        GoRoute(
          path: '/group-adventures',
          builder: (context, state) => const GroupAdventuresScreen(),
          routes: [
            GoRoute(
              path: ':adventureId/chat',
              builder: (context, state) {
                final adventureId = state.pathParameters['adventureId']!;
                final name = state.uri.queryParameters['name'] ?? 'Group Chat';
                return GroupChatScreen(
                  parent: ChatParent.groupAdventure,
                  parentId: adventureId,
                  title: name,
                );
              },
            ),
            GoRoute(
              path: ':adventureId/live-map',
              builder: (context, state) {
                final adventureId = state.pathParameters['adventureId']!;
                final name =
                    state.uri.queryParameters['name'] ?? 'Group Adventure';
                return GroupLiveMapScreen(
                  adventureId: adventureId,
                  adventureName: name,
                );
              },
            ),
          ],
        ),
      if (FeatureFlags.achievements)
        GoRoute(
          path: '/achievements',
          builder: (context, state) => const AchievementsScreen(),
        ),
      if (FeatureFlags.xp)
        GoRoute(
          path: '/leaderboard',
          builder: (context, state) => const LeaderboardScreen(),
        ),
      GoRoute(
        path: '/footprint/:uid',
        builder: (context, state) {
          final uid = state.pathParameters['uid']!;
          final name = state.uri.queryParameters['name'] ?? 'Explorer';
          return FootprintScreen(uid: uid, name: name);
        },
      ),
      GoRoute(
        path: '/passport/friend/:uid',
        builder: (context, state) {
          final uid = state.pathParameters['uid']!;
          final name = state.uri.queryParameters['name'] ?? 'Explorer';
          return FriendPassportScreen(uid: uid, name: name);
        },
      ),
      if (FeatureFlags.groups)
        GoRoute(
          path: '/groups',
          builder: (context, state) => const GroupsScreen(),
          routes: [
            GoRoute(
              path: ':groupId',
              builder: (context, state) {
                final groupId = state.pathParameters['groupId']!;
                final name = state.uri.queryParameters['name'] ?? 'Group';
                return GroupDetailScreen(groupId: groupId, groupName: name);
              },
              routes: [
                GoRoute(
                  path: 'chat',
                  builder: (context, state) {
                    final groupId = state.pathParameters['groupId']!;
                    final name =
                        state.uri.queryParameters['name'] ?? 'Group Chat';
                    return GroupChatScreen(
                      parent: ChatParent.group,
                      parentId: groupId,
                      title: name,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      // Real timetables and stands, so it's open whatever the ecosystem flag
      // says.
      GoRoute(
        path: '/getting-around',
        builder: (context, state) => TransportScreen(
          // A new route from Home opens afresh.
          key: ValueKey(state.uri.query),
          initialFromId: state.uri.queryParameters['from'],
          initialToId: state.uri.queryParameters['to'],
          initialPlace: state.uri.queryParameters['place'],
        ),
      ),
      if (FeatureFlags.ecosystem)
        GoRoute(
          path: '/ecosystem',
          builder: (context, state) => const EcosystemScreen(),
          routes: [
            GoRoute(
              path: 'guides',
              builder: (context, state) => const GuidesScreen(),
            ),
            GoRoute(
              path: 'gear',
              builder: (context, state) => const GearScreen(),
            ),
            GoRoute(
              path: 'events',
              builder: (context, state) => const EventsScreen(),
            ),
            GoRoute(
              path: 'accommodation',
              builder: (context, state) => const AccommodationScreen(),
            ),
            if (FeatureFlags.creatorMode)
              GoRoute(
                path: 'creator-mode',
                builder: (context, state) => const CreatorModeScreen(),
              ),
            if (FeatureFlags.rewards)
              GoRoute(
                path: 'rewards',
                builder: (context, state) => const RewardsScreen(),
              ),
          ],
        ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/regions',
        builder: (context, state) => const RegionsScreen(),
      ),
      GoRoute(
        path: '/calendar',
        builder: (context, state) => const CalendarScreen(),
      ),
      GoRoute(
        path: '/journal',
        builder: (context, state) => const JournalScreen(),
        routes: [
          GoRoute(
            path: ':adventureId',
            builder: (context, state) {
              final adventureId = state.pathParameters['adventureId']!;
              return AdventureDetailScreen(adventureId: adventureId);
            },
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainLayout(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/explore',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/trips',
                builder: (context, state) => const MyTripsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/passport-stamps',
                builder: (context, state) => const PassportBookScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/passport',
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
