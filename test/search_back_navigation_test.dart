import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/services/location_service.dart';
import 'package:real_world_exploration/features/explore/data/city_repository.dart';
import 'package:real_world_exploration/features/explore/data/place_search_service.dart';
import 'package:real_world_exploration/features/explore/domain/search_result.dart';
import 'package:real_world_exploration/features/explore/presentation/widgets/explore_search_bar.dart';
import 'package:real_world_exploration/features/planner/presentation/trip_planner_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The real bundled catalog, read from disk.
class _CatalogBundle extends Fake implements AssetBundle {
  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File('assets/data/india_cities.json').readAsString();
}

class _NoGps extends LocationService {
  @override
  Future<LatLng?> getCurrentLocation({
    bool acceptRecent = false,
    Duration recentFor = const Duration(minutes: 10),
  }) async => null;
}

/// Phone search as normal; nothing extra online.
class _OfflineSearch extends PlaceSearchService {
  _OfflineSearch(CityRepository cities)
    : super(dio: Dio(), cityRepository: cities, savedPlaces: () async => []);

  @override
  Future<List<SearchResult>> searchOnline(
    String query, {
    LatLng? near,
    int limit = 10,
  }) async => const [];

  @override
  Future<List<SearchResult>> searchNominatim(
    String query, {
    LatLng? near,
  }) async => const [];
}

/// A stand-in page with a title and one button.
Widget _page(String title, {String? button, VoidCallback? onPressed}) =>
    Scaffold(
      appBar: AppBar(title: Text(title)),
      body: button == null
          ? const SizedBox()
          : Center(
              child: ElevatedButton(onPressed: onPressed, child: Text(button)),
            ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Search → city → planner → plan, then Back three times is Search again',
    (tester) async {
      final cities = CityRepository(bundle: _CatalogBundle());
      await tester.runAsync(cities.getCities);

      // The real Search page and the planner's own "open the new trip";
      // the city page, form and trip are stand-ins with the same routes.
      final router = GoRouter(
        initialLocation: '/explore',
        routes: [
          GoRoute(
            path: '/explore',
            builder: (context, _) => _page(
              'Explore',
              button: 'Search',
              onPressed: () => context.push('/search'),
            ),
          ),
          GoRoute(
            path: '/search',
            builder: (context, _) => const SearchScreen(),
          ),
          GoRoute(
            path: '/city/:cityId',
            builder: (context, state) => _page(
              'City ${state.pathParameters['cityId']}',
              button: 'Plan a trip',
              onPressed: () => context.push('/trip-planner'),
            ),
          ),
          GoRoute(
            path: '/trip-planner',
            builder: (context, _) => _page(
              'Plan a trip',
              button: 'Plan it',
              onPressed: () => showGeneratedTrip(context, 'trip-1'),
            ),
          ),
          GoRoute(
            path: '/trips/:tripId',
            builder: (context, state) =>
                _page('Trip ${state.pathParameters['tripId']}'),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cityRepositoryProvider.overrideWithValue(cities),
            placeSearchServiceProvider.overrideWithValue(
              _OfflineSearch(cities),
            ),
            locationServiceProvider.overrideWithValue(_NoGps()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> settle() async {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Search'));
      await settle();
      await tester.enterText(find.byType(TextField), 'banaras');
      await settle();
      expect(find.text('Varanasi'), findsOneWidget);

      await tester.tap(find.text('Varanasi'));
      await settle();
      expect(find.textContaining('City '), findsOneWidget);

      await tester.tap(find.text('Plan a trip').last);
      await settle();
      await tester.tap(find.text('Plan it'));
      await settle();
      expect(find.text('Trip trip-1'), findsOneWidget);

      // App bar back from the trip: the planner form.
      await tester.pageBack();
      await settle();
      expect(find.text('Plan it'), findsOneWidget);

      // Android system back: the city page, then Search.
      await tester.binding.handlePopRoute();
      await settle();
      expect(find.textContaining('City '), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle();

      // Search, with the same query and results.
      expect(find.widgetWithText(AppBar, 'Search'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'banaras');
      expect(find.text('Varanasi'), findsOneWidget);

      // Leaving Search and opening it again keeps the last search too.
      await tester.binding.handlePopRoute();
      await settle();
      expect(find.text('Explore'), findsOneWidget);
      await tester.tap(find.text('Search'));
      await settle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'banaras',
      );
      expect(find.text('Varanasi'), findsOneWidget);
    },
  );
}
