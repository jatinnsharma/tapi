import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/planner/data/saved_trips_repository.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/nearby_hubs_service.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/nearby_hubs.dart';
import 'package:real_world_exploration/features/transit/domain/next_departures.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:real_world_exploration/features/transit/presentation/home_transport_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _index = TransitIndex.fromJson(
  jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);
final _catalog = RouteModesCatalog.fromJson(
  jsonDecode(File('assets/data/route_modes.json').readAsStringSync())
      as Map<String, dynamic>,
);

const _jaipur = LatLng(26.9124, 75.7873);
const _munnar = LatLng(10.0889, 77.0595);

/// Saturday 26 December 2026, 1 PM.
final _now = DateTime(2026, 12, 26, 13);

TripLeg _leg(TripLegMode mode, String departs, {int? fare}) => TripLeg(
  mode: mode,
  from: 'Mumbai',
  to: 'Goa',
  operator: 'IndiGo',
  departs: departs,
  durationMinutes: 80,
  fareInr: fare,
);

TripPlan _trip({
  List<TripLeg> there = const [],
  List<TripLeg> back = const [],
}) => TripPlan(
  id: 't',
  title: 'Goa',
  destination: 'Goa',
  daysCount: 2,
  createdAt: DateTime(2026, 12, 20),
  startDate: DateTime(2026, 12, 27),
  days: const [
    TripDayPlan(dayNumber: 1, title: 'Beach', stops: []),
    TripDayPlan(dayNumber: 2, title: 'Fort', stops: []),
  ],
  gettingThere: there,
  returnJourney: back,
);

class _Trips extends SavedTripsNotifier {
  _Trips(this.plans);
  final List<TripPlan> plans;
  @override
  Future<List<TripPlan>> build() async => plans;
}

void main() {
  group("the trip's next ride", () {
    test('is any kind of transport, the first still to leave', () {
      final plan = _trip(
        there: [_leg(TripLegMode.flight, '09:00')],
        back: [_leg(TripLegMode.train, '18:00')],
      );
      final first = nextRideFor(plan, _now)!;
      expect(first.leg.mode, TripLegMode.flight);
      expect(first.departs, DateTime(2026, 12, 27, 9));
      final later = nextRideFor(plan, DateTime(2026, 12, 27, 12))!;
      expect(later.leg.mode, TripLegMode.train);
      expect(later.departs, DateTime(2026, 12, 28, 18));
      expect(nextRideFor(plan, DateTime(2026, 12, 29)), isNull);
    });
  });

  group('the town shown', () {
    final towns = transportTowns(_index, _catalog);

    test('covers towns with only trains, once each', () {
      final names = [for (final t in towns) t.name];
      expect(names, containsAll(['Chandigarh', 'Jaipur', 'Varanasi']));
      expect(names.toSet().length, names.length);
    });

    test('the picked one, else the nearest, else the trip start', () {
      expect(homeTownFor(towns, here: _jaipur)?.name, 'Jaipur');
      expect(homeTownFor(towns, picked: 'Agra', here: _jaipur)?.name, 'Agra');
      expect(homeTownFor(towns, from: 'Delhi')?.name, 'Delhi');
      // Munnar isn't in the timetables: no other city's times are shown.
      expect(homeTownFor(towns, here: _munnar, from: 'Delhi'), isNull);
    });
  });

  group('what leaves next', () {
    TransportTown town(String name) =>
        homeTownFor(transportTowns(_index, _catalog), picked: name)!;

    test('soonest first, all still to come, one row a service', () {
      for (final name in ['Chandigarh', 'Delhi', 'Shimla', 'Reckong Peo']) {
        final list = nextDepartures(_index, _catalog, town(name), _now);
        expect(list, isNotEmpty, reason: name);
        for (var i = 0; i < list.length; i++) {
          expect(list[i].departs.isAfter(_now), isTrue, reason: name);
          if (i > 0) {
            expect(list[i].departs.isBefore(list[i - 1].departs), isFalse);
          }
        }
        expect({for (final d in list) d.id}.length, list.length);
      }
    });

    test('trains are among them, from a station up to 60 km away', () {
      final all = nextDepartures(
        _index,
        _catalog,
        town('Chandigarh'),
        _now,
        limit: 200,
      );
      final modes = {for (final d in all) d.mode};
      expect(modes, containsAll([TransportMode.bus, TransportMode.train]));
      final begampura = all.firstWhere((d) => d.name.contains('Begampura'));
      expect(begampura.departs, DateTime(2026, 12, 26, 21, 3));
      expect(begampura.stationKm, greaterThan(30));
      expect(begampura.fareInr, isNull);
    });

    test('a train skips the days it does not run', () {
      // 22436 to Varanasi doesn't run on Thursdays.
      final wednesday = DateTime(2026, 12, 30, 12);
      final vande = nextDepartures(
        _index,
        _catalog,
        town('Delhi'),
        wednesday,
        limit: 200,
      ).firstWhere((d) => d.name.contains('Vande Bharat'));
      expect(vande.departs, DateTime(2027, 1, 1, 6));
      expect(leavesInText(vande.departs, wednesday), 'in 2 days');
    });
  });

  test('how long until it leaves, in words', () {
    String at(Duration d) => leavesInText(_now.add(d), _now);
    expect(at(const Duration(minutes: 40)), 'in 40 min');
    expect(at(const Duration(hours: 3, minutes: 20)), 'in 3 h 20 min');
    expect(at(const Duration(hours: 2)), 'in 2 h');
    expect(at(const Duration(hours: 20)), 'tomorrow');
  });

  group('the Home card', () {
    Future<void> pump(
      WidgetTester tester, {
      LatLng? here,
      bool locating = false,
      List<TripPlan> trips = const [],
      Size size = const Size(400, 1400),
      double textScale = 1,
    }) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transitIndexProvider.overrideWith((ref) async => _index),
            routeModesCatalogProvider.overrideWith((ref) async => _catalog),
            savedTripsListProvider.overrideWith(() => _Trips(trips)),
            hubCatalogProvider.overrideWith((ref) async => HubCatalog.empty),
            nearbyHubsProvider.overrideWith(
              (ref, q) => Stream.value([
                const NearbyHub(
                  type: HubType.bus,
                  name: 'Town Bus Stand',
                  latitude: 10.09,
                  longitude: 77.06,
                  straightKm: 0.3,
                ),
              ]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: HomeTransportCard(
                  locating: locating,
                  here: here,
                  now: _now,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the next flight with its time and fare', (tester) async {
      await pump(
        tester,
        trips: [
          _trip(there: [_leg(TripLegMode.flight, '09:00', fare: 4200)]),
        ],
      );
      expect(find.text('Your next flight leaves tomorrow'), findsOneWidget);
      expect(find.text('Sun 27 Dec, 9:00 AM'), findsOneWidget);
      expect(find.text('Mumbai → Goa'), findsOneWidget);
      expect(find.textContaining('₹4,200'), findsOneWidget);
    });

    testWidgets('Jaipur: no times from there is said plainly', (tester) async {
      await pump(tester, here: _jaipur);
      expect(find.text('Leaving Jaipur next'), findsOneWidget);
      expect(
        find.textContaining('No times listed from Jaipur'),
        findsOneWidget,
      );
    });

    testWidgets('Munnar: no timetable, but the stands near you', (
      tester,
    ) async {
      await pump(tester, here: _munnar);
      expect(find.textContaining('no timetable where you are'), findsOneWidget);
      expect(find.text('Town Bus Stand'), findsOneWidget);
    });

    testWidgets('no location: asks for it, claims nothing about "here"', (
      tester,
    ) async {
      await pump(tester);
      expect(find.textContaining('Turn on location'), findsOneWidget);
      expect(find.textContaining('where you are'), findsNothing);
      expect(find.text('Town Bus Stand'), findsNothing);
    });

    testWidgets('while the phone finds the place, it says so', (tester) async {
      await pump(tester, locating: true);
      expect(find.textContaining('Finding where you are'), findsOneWidget);
      expect(find.textContaining('Turn on location'), findsNothing);
    });

    testWidgets('another town can be picked, and is remembered', (
      tester,
    ) async {
      await pump(tester, here: _jaipur);
      await tester.tap(find.byKey(const ValueKey('home-transport-town')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chandigarh'));
      await tester.pumpAndSettle();
      expect(find.text('Leaving Chandigarh next'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('home_transport_town'), 'Chandigarh');
    });

    testWidgets('fits a 320 dp phone at 1.3x text', (tester) async {
      await pump(
        tester,
        here: const LatLng(30.7333, 76.7794),
        trips: [
          _trip(there: [_leg(TripLegMode.flight, '09:00', fare: 4200)]),
        ],
        size: const Size(320, 640),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Leaving Chandigarh next'), findsOneWidget);
    });
  });
}
