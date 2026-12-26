import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/before_you_go.dart';
import 'package:real_world_exploration/features/planner/domain/meet_up.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/rest_days.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/planner/presentation/getting_there_card.dart';
import 'package:real_world_exploration/features/planner/presentation/meeting_up_card.dart';
import 'package:real_world_exploration/features/planner/presentation/trip_planner_screen.dart';
import 'package:real_world_exploration/features/planner/presentation/trip_share.dart';
import 'package:real_world_exploration/features/transit/data/nearby_hubs_service.dart';
import 'package:real_world_exploration/features/transit/data/place_lookup.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/data/ways_there_repository.dart';
import 'package:real_world_exploration/features/transit/domain/flights.dart';
import 'package:real_world_exploration/features/transit/domain/nearby_hubs.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:real_world_exploration/features/transit/domain/travel_areas.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('assets/data/$name').readAsStringSync())
        as Map<String, dynamic>;

final _areas = TravelAreas.fromJson(_json('travel_areas.json'));
final _flights = FlightNetwork.fromJson(_json('flight_network.json'));
final _index = TransitIndex.fromJson(_json('transit_india.json'));
final _routes = RouteModesCatalog.fromJson(_json('route_modes.json'));

const _towns = <String, TownAt>{
  'leh': (name: 'Leh', at: LatLng(34.1526, 77.5771), state: 'Ladakh'),
  'chandigarh': (
    name: 'Chandigarh',
    at: LatLng(30.7333, 76.7794),
    state: 'Chandigarh',
  ),
  'mumbai': (
    name: 'Mumbai',
    at: LatLng(19.0760, 72.8777),
    state: 'Maharashtra',
  ),
  'delhi': (name: 'Delhi', at: LatLng(28.6139, 77.2090), state: 'Delhi'),
};

class _Planner extends Fake implements TripPlannerService {
  final calls = <PlannerInput>[];
  final _never = Completer<TripPlan>();

  @override
  Future<TripPlan> generatePlan(PlannerInput input) {
    calls.add(input);
    return _never.future;
  }
}

Widget _app(Widget home, {_Planner? planner}) => ProviderScope(
  overrides: [
    if (planner != null) tripPlannerServiceProvider.overrideWithValue(planner),
    travelAreasProvider.overrideWith((ref) async => _areas),
    flightNetworkProvider.overrideWith((ref) async => _flights),
    transitIndexProvider.overrideWith((ref) async => _index),
    routeModesCatalogProvider.overrideWith((ref) async => _routes),
    townAtProvider.overrideWith(
      (ref, name) async => _towns[name.trim().toLowerCase()],
    ),
    nearbyHubsProvider.overrideWith(
      (ref, q) => Stream.value(const [
        NearbyHub(
          type: HubType.bus,
          name: 'Leh Bus Stand',
          latitude: 34.15,
          longitude: 77.58,
          straightKm: 0.5,
        ),
        NearbyHub(
          type: HubType.taxi,
          name: 'Taxi Leh',
          latitude: 34.16,
          longitude: 77.58,
          straightKm: 1,
          detourKm: 19,
        ),
        NearbyHub(
          type: HubType.train,
          name: 'Pathankot Junction',
          latitude: 32.27,
          longitude: 75.65,
          straightKm: 276,
        ),
        NearbyHub(
          type: HubType.flight,
          name: 'Leh Airport',
          latitude: 34.1358,
          longitude: 77.5464,
          straightKm: 3,
        ),
      ]),
    ),
  ],
  child: MaterialApp(theme: AppTheme.light, home: home),
);

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

TripStop _stop(
  String name,
  double lat,
  double lng, [
  String slot = 'Morning',
]) => TripStop(
  id: name,
  placeName: name,
  description: '',
  timeSlot: slot,
  durationMinutes: 60,
  latitude: lat,
  longitude: lng,
  category: 'sight',
);

final _starters = [
  for (final n in ['chandigarh', 'mumbai'])
    TripStarter(
      name: n == 'mumbai' ? 'Rahul' : null,
      city: _towns[n]!.name,
      latitude: _towns[n]!.at.latitude,
      longitude: _towns[n]!.at.longitude,
    ),
];

TripPlan _lehTrip({
  DateTime? start,
  String from = 'Chandigarh',
  List<TripStarter> starters = const [],
  MeetPlace? meet,
}) => TripPlan(
  id: 't',
  title: '5 days in Leh',
  destination: 'Leh',
  daysCount: 5,
  startDate: start ?? DateTime(2026, 12, 29),
  createdAt: DateTime(2026, 12, 25),
  travelingFrom: from,
  starters: starters,
  meetPlace: meet,
  days: [
    TripDayPlan(
      dayNumber: 1,
      title: 'Lakes',
      stops: [_stop('Pangong Lake', 33.7595, 78.6674)],
    ),
    TripDayPlan(
      dayNumber: 2,
      title: 'Old town',
      stops: [
        _stop('Leh Palace', 34.1660, 77.5850),
        _stop('Shanti Stupa', 34.1740, 77.5740, 'Afternoon'),
        _stop('Thiksey Monastery', 34.0560, 77.6670, 'Afternoon'),
      ],
    ),
    TripDayPlan(
      dayNumber: 3,
      title: 'Khardung La',
      stops: [_stop('Khardung La', 34.2787, 77.6047)],
    ),
    TripDayPlan(
      dayNumber: 4,
      title: 'Sham valley',
      stops: [_stop('Magnetic Hill', 34.1700, 77.3500)],
    ),
    TripDayPlan(
      dayNumber: 5,
      title: 'Market',
      stops: [_stop('Leh Main Bazaar', 34.1640, 77.5850)],
    ),
  ],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Rest days', () {
    final plan = withRestDays(_lehTrip(), _towns['leh']!.at, _areas);
    List<String> names(int day) =>
        plan.days[day - 1].stops.map((s) => s.placeName).toList();

    test('two days of rest, places in town first, the lake last', () {
      expect(plan.days, hasLength(5));
      expect(plan.days.map((d) => d.dayNumber), [1, 2, 3, 4, 5]);
      expect(names(1), isEmpty);
      expect(plan.days.first.title, 'Rest in Leh');
      expect(plan.days.first.dayTip, contains('48 hours'));
      expect(names(2), isEmpty);
      expect(names(3), containsAll(['Leh Palace', 'Shanti Stupa']));
      expect(names(5), contains('Pangong Lake'));
    });

    test('no place is lost or doubled', () {
      final all = [for (final d in plan.days) ...d.stops.map((s) => s.id)];
      expect(all.toSet(), hasLength(all.length));
      expect(all, hasLength(7));
    });

    test('two days are too short: only near places, and it says so', () {
      final trip = _lehTrip();
      final p = withRestDays(
        trip.copyWith(days: trip.days.take(2).toList()),
        _towns['leh']!.at,
        _areas,
      );
      expect(p.days.first.stops, isEmpty);
      expect(p.days.last.stops.map((s) => s.placeName), [
        'Leh Palace',
        'Shanti Stupa',
      ]);
      expect(p.days.first.dayTip, startsWith('2 days are too short for Leh'));
    });

    test('unchanged at low height, and for people already up there', () {
      final low = _lehTrip();
      expect(withRestDays(low, _towns['delhi']!.at, _areas), same(low));
      expect(
        withRestDays(
          low,
          _towns['leh']!.at,
          _areas,
          from: const LatLng(34.557, 76.126),
        ),
        same(low),
      );
    });

    test('a last day for travelling home stays last and empty', () {
      final trip = _lehTrip();
      final p = withRestDays(
        trip.copyWith(
          days: [
            ...trip.days.take(4),
            const TripDayPlan(dayNumber: 5, title: 'Travel home', stops: []),
          ],
        ),
        _towns['leh']!.at,
        _areas,
      );
      expect(p.days.last.title, 'Travel home');
      expect(p.days.last.stops, isEmpty);
    });
  });

  test('a shut temple is left out, with the reason', () {
    final trip = _lehTrip(start: DateTime(2027, 1, 10)).copyWith(
      days: [
        TripDayPlan(
          dayNumber: 1,
          title: 'Hills',
          stops: [
            _stop('Kedarnath Temple', 30.7352, 79.0669),
            _stop('Triyuginarayan', 30.6430, 78.9800),
          ],
        ),
      ],
    );
    final p = withoutShutTemples(trip, _areas);
    expect(p.days.single.stops.map((s) => s.placeName), ['Triyuginarayan']);
    expect(p.days.single.dayTip, contains('Kedarnath temple: usually shut'));
    final june = trip.copyWith(startDate: DateTime(2027, 6, 10));
    expect(withoutShutTemples(june, _areas), same(june));
  });

  test('the AI planner is told about the season', () {
    final rules = seasonRulesForPrompt(
      _areas,
      _towns['leh']!.at,
      PlannerInput(
        destination: 'Leh',
        daysCount: 5,
        startDate: DateTime(2026, 12, 29),
      ),
    ).join('\n');
    expect(rules, contains('plan nothing on the first 2 days'));
    expect(rules, contains('Manali–Leh road'));
  });

  test('permits and height are in Before you go', () {
    final text = beforeYouGo(
      _lehTrip(),
      areas: _areas,
    ).expand((s) => s.items).join('\n');
    expect(text, contains('environment fee'));
    expect(text, contains('48 hours'));
    expect(text, contains('about 3,500 m'));
  });

  test('the meet-up is saved, shared and not mixed with home times', () {
    final trip = _lehTrip(
      from: 'Delhi',
      starters: _starters,
      meet: const MeetPlace(name: 'Delhi', latitude: 28.61, longitude: 77.2),
    ).copyWith(leaveAfter: 1080, homeBy: 1320);
    final back = TripPlan.fromJson(
      jsonDecode(jsonEncode(trip.toJson())) as Map<String, dynamic>,
    );
    expect(back.starters.map((s) => s.label), ['Chandigarh', 'Rahul (Mumbai)']);
    expect(back.meetPlace!.name, 'Delhi');
    expect(back.leaveAfter, 1080);
    expect(back.rideAfter, isNull);
    expect(back.rideHomeBy, isNull);
    expect(tripAsText(back), contains('Meet in Delhi'));
    // Trips saved before this have neither.
    final old = trip.toJson()
      ..remove('starters')
      ..remove('meetPlace');
    expect(TripPlan.fromJson(old).starters, isEmpty);
    expect(TripPlan.fromJson(old).rideAfter, 1080);
  });

  testWidgets('planner: another person joins, and picks where to meet', (
    tester,
  ) async {
    _tall(tester);
    final planner = _Planner();
    await tester.pumpWidget(
      _app(
        TripPlannerScreen(
          initialDestination: 'Leh',
          initialFrom: 'Chandigarh',
          initialStart: DateTime(2026, 12, 29),
          initialDays: 5,
        ),
        planner: planner,
      ),
    );
    await tester.pumpAndSettle();
    // What's open that day, before planning.
    expect(find.textContaining('No buses to Ladakh on Tue 29 Dec'), findsOne);
    expect(find.text('Chandigarh → Leh'), findsOne);
    expect(find.text('Train, bus or car'), findsNothing);
    expect(
      find.text(
        'Direct flights to Leh go from: Chandigarh, Delhi, Jammu, Srinagar.',
      ),
      findsOne,
    );

    await tester.tap(find.widgetWithText(TextField, 'Chandigarh'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-joiner')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('joiner-city')), 'mumbai');
    await tester.enterText(find.byKey(const ValueKey('joiner-name')), 'Rahul');
    await tester.tap(find.byKey(const ValueKey('joiner-add')));
    await tester.pumpAndSettle();
    expect(find.text('Rahul (Mumbai) joins'), findsOne);
    // The keyboard is gone, not back on the starting city.
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('Meet in Chandigarh'), findsOne);
    expect(find.text('Meet there, in Leh'), findsOne);

    await tester.tap(find.byKey(const ValueKey('meet-Delhi')));
    await tester.pumpAndSettle();
    expect(find.text('Delhi to Leh'), findsOne);
    await tester.tap(find.widgetWithText(FilledButton, 'Plan my trip'));
    await tester.pump();
    final input = planner.calls.single;
    expect(input.travelingFrom, 'Delhi');
    expect(input.meetPlace!.name, 'Delhi');
    expect(input.starters.map((s) => s.city), ['Chandigarh', 'Mumbai']);
    expect(input.starters.first.at, isNotNull);
    expect(tester.takeException(), isNull);
    // The screen gives a plan three minutes.
    await tester.pump(const Duration(minutes: 3, seconds: 1));
  });

  testWidgets('planner: meeting at the destination keeps your own city', (
    tester,
  ) async {
    _tall(tester);
    final planner = _Planner();
    await tester.pumpWidget(
      _app(
        TripPlannerScreen(
          initialDestination: 'Leh',
          initialFrom: 'Chandigarh',
          initialStart: DateTime(2026, 12, 29),
        ),
        planner: planner,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-joiner')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('joiner-city')), 'Mumbai');
    await tester.tap(find.byKey(const ValueKey('joiner-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('meet-Leh')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Plan my trip'));
    await tester.pump();
    expect(planner.calls.single.travelingFrom, 'Chandigarh');
    expect(planner.calls.single.meetPlace!.name, 'Leh');
    await tester.pump(const Duration(minutes: 3, seconds: 1));
  });

  testWidgets('planner: an unknown city is not added', (tester) async {
    _tall(tester);
    await tester.pumpWidget(
      _app(
        const TripPlannerScreen(
          initialDestination: 'Leh',
          initialFrom: 'Chandigarh',
        ),
        planner: _Planner(),
      ),
    );
    await tester.pumpAndSettle();
    // Typing goes on in the new field, not in the one above.
    await tester.tap(find.widgetWithText(TextField, 'Chandigarh'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-joiner')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('joiner-city')))
          .focusNode!
          .hasFocus,
      isTrue,
    );
    await tester.enterText(find.byKey(const ValueKey('joiner-city')), 'Zzz');
    await tester.tap(find.byKey(const ValueKey('joiner-add')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Couldn\'t find "Zzz"'), findsOne);
    expect(find.textContaining(' joins'), findsNothing);

    // A misspelt starting city says so too.
    expect(find.byKey(const ValueKey('from-unknown')), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, 'Chandigarh'),
      'Chandigarh by',
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('from-unknown')), findsOne);
  });

  testWidgets('trip: Leh in December shows flights and no bus stand', (
    tester,
  ) async {
    _tall(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            child: GettingThereCard(plan: _lehTrip(), onEdit: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No buses to Ladakh on Tue 29 Dec'), findsOne);
    expect(find.text('Chandigarh → Leh'), findsOne);
    expect(find.textContaining('IndiGo 11:45'), findsOne);
    expect(find.textContaining('keep a spare day'), findsOne);
    expect(find.textContaining('Rest for the first 2 days'), findsOne);

    // The other half: the way home, and where to catch it.
    await tester.tap(find.text('Coming back'));
    await tester.pumpAndSettle();
    expect(find.text('Chandigarh → Leh'), findsNothing);
    expect(find.text('Leh → Chandigarh'), findsOne);
    expect(find.textContaining('from Ladakh on Sat 2 Jan'), findsOne);
    expect(find.text('Leh Bus Stand'), findsNothing);
    expect(find.text('Pathankot Junction'), findsNothing);
    expect(find.text('Taxi Leh'), findsOne);
    expect(find.text('Leh Airport'), findsOne);
    expect(find.textContaining('No bus timetable'), findsNothing);
    // The town has a bus stand; it's just no use that day.
    expect(find.textContaining('No bus stand is on the map'), findsNothing);
    expect(find.textContaining('out of your way home'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trip: in July the bus stand is back', (tester) async {
    _tall(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            child: GettingThereCard(
              plan: _lehTrip(start: DateTime(2027, 7, 6)),
              onEdit: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No buses'), findsNothing);
    expect(find.text('Train, bus or car'), findsOne);
    await tester.tap(find.text('Coming back'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No buses'), findsNothing);
    expect(find.text('Leh Bus Stand'), findsOne);
  });

  testWidgets('trip: the meet-up card has each way there and home', (
    tester,
  ) async {
    _tall(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            child: MeetingUpCard(
              plan: _lehTrip(
                from: 'Delhi',
                starters: _starters,
                meet: const MeetPlace(
                  name: 'Delhi',
                  latitude: 28.6139,
                  longitude: 77.2090,
                ),
              ),
              onEdit: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Meet in Delhi'), findsOne);
    expect(
      find.textContaining('Be there by Mon 28 Dec, in the evening'),
      findsOne,
    );
    expect(find.text('Rahul (Mumbai)'), findsNWidgets(2));
    expect(find.textContaining('Fly Mumbai → Delhi'), findsOne);
    expect(find.text('Going home, Sat 2 Jan'), findsOne);
    expect(find.textContaining('Fly Leh → Chandigarh'), findsWidgets);
  });
}
