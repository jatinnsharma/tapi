// December follow-ups, task 6: Indian money and time rules in code.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/planner/domain/before_you_go.dart';
import 'package:real_world_exploration/features/planner/domain/day_clusters.dart';
import 'package:real_world_exploration/features/planner/domain/money_time_tips.dart';
import 'package:real_world_exploration/features/planner/domain/plan_quality.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:real_world_exploration/features/transit/presentation/travel_modes_card.dart';

TripStop _stop(String name, double lat, double lng) => TripStop(
  id: name,
  placeName: name,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: 60,
  latitude: lat,
  longitude: lng,
  category: 'heritage',
);

TripPlan _plan({
  String destination = 'Kinnaur (Kalpa & Chitkul)',
  String? from = 'Chandigarh',
  DateTime? start,
  TripBudget budget = TripBudget.budget,
  List<TripLeg> there = const [],
  List<TripLeg> back = const [],
  List<TripDayPlan> days = const [],
}) => TripPlan(
  id: 't',
  title: 'Trip',
  destination: destination,
  daysCount: days.isEmpty ? 3 : days.length,
  companion: TripCompanion.friends,
  budget: budget,
  interests: const [],
  startDate: start,
  createdAt: DateTime(2026, 12, 10),
  days: days,
  travelingFrom: from,
  gettingThere: there,
  returnJourney: back,
);

void main() {
  final catalog = parseRouteModes(
    File('assets/data/route_modes.json').readAsStringSync(),
  );
  final timetable = TransitIndex.fromJson(
    jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
        as Map<String, dynamic>,
  );
  // A Friday: the Vande Bharat runs.
  final friday = DateTime(2027, 1, 15);

  group('overnight first, by budget', () {
    JourneyOption suggested(TripBudget? budget) => availableModes(
      catalog,
      'New Delhi',
      'Varanasi',
      day: friday,
      budget: budget,
    )!.suggested!;

    test('budget and moderate: the overnight Shiv Ganga, not the flight', () {
      for (final budget in [TripBudget.budget, TripBudget.moderate]) {
        final pick = suggested(budget);
        expect(pick.overnight, isTrue, reason: budget.name);
        expect(pick.legs.first.name, contains('12560'), reason: budget.name);
        expect(pick.modes, isNot(contains(TransportMode.flight)));
      }
    });

    test('luxury: the flight', () {
      expect(suggested(TripBudget.luxury).modes, contains(TransportMode.flight));
    });

    test('the daytime Vande Bharat is not overnight', () {
      final modes = availableModes(catalog, 'New Delhi', 'Varanasi', day: friday)!;
      final vandeBharat = modes.options.firstWhere(
        (o) => o.legs.any((l) => l.name?.contains('22436') ?? false),
      );
      expect(vandeBharat.overnight, isFalse);
    });
  });

  group('class by budget', () {
    test('trains: SL on a budget, 3A moderate, 2A luxury', () {
      const classes = ['SL', '3A', '2A', '1A'];
      expect(trainClassFor(classes, TripBudget.budget), 'SL');
      expect(trainClassFor(classes, TripBudget.moderate), '3A');
      expect(trainClassFor(classes, TripBudget.luxury), '2A');
      expect(trainClassFor(const ['CC', 'EC'], TripBudget.moderate), 'CC');
    });

    test('buses: the ordinary overnight bus on a budget, Himmani otherwise',
        () {
      final cheap = timetable.recommended(
        'chandigarh-isbt-43',
        'kalpa',
        budget: TripBudget.budget,
      )!;
      expect(cheap.first.service.id, 'hrtc-chd-peo-ordinary-1800');
      final comfy = timetable.recommended(
        'chandigarh-isbt-43',
        'kalpa',
        budget: TripBudget.moderate,
      )!;
      expect(comfy.first.service.id, 'hrtc-chd-peo-himmani-1750');
    });
  });

  group('Cheapest / Fastest / Best value, per person', () {
    const nightVolvo = JourneyOption(
      legs: [
        JourneyLeg(
          mode: TransportMode.bus,
          from: 'Chandigarh',
          to: 'Manali',
          minutes: 600,
          departs: '22:00',
          fareInr: 1146,
        ),
      ],
    );
    const dayVolvo = JourneyOption(
      legs: [
        JourneyLeg(
          mode: TransportMode.bus,
          from: 'Chandigarh',
          to: 'Manali',
          minutes: 490,
          departs: '08:50',
          fareInr: 1121,
        ),
      ],
    );
    const taxi = JourneyOption(
      legs: [
        JourneyLeg(
          mode: TransportMode.taxi,
          from: 'Chandigarh',
          to: 'Manali',
          minutes: 420,
          fareInr: 9000,
          fareMaxInr: 13500,
        ),
      ],
    );
    const unpriced = JourneyOption(
      legs: [
        JourneyLeg(
          mode: TransportMode.train,
          from: 'Delhi',
          to: 'Chandigarh',
          minutes: 200,
          departs: '19:15',
        ),
      ],
    );

    test('a taxi is shared: one car per four', () {
      expect(taxi.farePerPerson(1), (9000, 13500));
      expect(taxi.farePerPerson(3), (3000, 4500));
      expect(taxi.farePerPerson(6), (3000, 4500));
      expect(nightVolvo.farePerPerson(3), (1146, 1146));
      expect(unpriced.farePerPerson(2), isNull);
    });

    test('the overnight bus is the best value: it saves a hotel night', () {
      expect(nightVolvo.overnight, isTrue);
      expect(dayVolvo.overnight, isFalse);
      final labels = journeyLabels(
        [nightVolvo, dayVolvo, taxi, unpriced],
        travellers: 3,
        hotelNightPerPerson: TripBudget.budget.hotelNightPerPersonInr.$1,
      );
      expect(labels[dayVolvo], {JourneyLabel.cheapest});
      expect(labels[nightVolvo], {JourneyLabel.bestValue});
      expect(labels[unpriced], {JourneyLabel.fastest});
      expect(labels[taxi], isNull);
    });

    test('no fare, no price label', () {
      final labels = journeyLabels([unpriced, taxi]);
      expect(labels[unpriced], {JourneyLabel.fastest});
      expect(
        labels.values.expand((l) => l),
        isNot(contains(JourneyLabel.cheapest)),
      );
    });

    test('the saving uses the budget estimate\'s stay rates', () {
      expect(TripBudget.budget.hotelNightPerPersonInr, (400, 900));
      expect(
        overnightSaving(TripBudget.budget),
        'Overnight: saves a hotel night (about ₹400–900 per person) and a day',
      );
      expect(overnightSaving(null), 'Overnight: saves a hotel night and a day');
    });

    testWidgets('the card shows the labels and the saving', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TravelModesCard(
                budget: TripBudget.budget,
                travellers: 3,
                modes: TravelModes(
                  from: 'Chandigarh',
                  to: 'Manali',
                  options: [
                    JourneyOption(
                      legs: [
                        JourneyLeg(
                          mode: TransportMode.bus,
                          from: 'Chandigarh',
                          to: 'Manali',
                          minutes: 600,
                          departs: '22:00',
                          fareInr: 1146,
                        ),
                      ],
                      suggested: true,
                    ),
                    JourneyOption(
                      legs: [
                        JourneyLeg(
                          mode: TransportMode.bus,
                          from: 'Chandigarh',
                          to: 'Manali',
                          minutes: 490,
                          departs: '08:50',
                          fareInr: 1121,
                        ),
                      ],
                    ),
                  ],
                  modes: [TransportMode.bus],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Suggested'), findsOneWidget);
      expect(find.text('Best value'), findsOneWidget);
      expect(find.text('Cheapest'), findsWidgets);
      expect(find.byKey(const ValueKey('overnight-saving')), findsOneWidget);
    });
  });

  group('nearby places on the same day', () {
    test('each day starts from the best place left and takes its neighbours',
        () {
      final a = ('A', const LatLng(31.0, 77.0));
      final b = ('B', const LatLng(31.5, 78.0));
      final c = ('C', const LatLng(31.01, 77.01));
      final d = ('D', const LatLng(31.51, 78.01));
      final days = clusterIntoDays([a, b, c, d], [2, 2], (p) => p.$2);
      expect(days.map((day) => day.map((p) => p.$1).toList()), [
        ['A', 'C'],
        ['B', 'D'],
      ]);
    });

    test('a place that shuts by 5 PM goes first, not in the evening', () {
      final closes = {'Hawa Mahal': 16 * 60 + 30, 'Amber Fort': 17 * 60 + 30};
      expect(
        closingEarlyFirst(
          ['City Palace', 'Jantar Mantar', 'Hawa Mahal'],
          (p) => closes[p],
        ),
        ['Hawa Mahal', 'City Palace', 'Jantar Mantar'],
      );
      expect(
        closingEarlyFirst(['Jal Mahal', 'Amber Fort'], (p) => closes[p]),
        ['Jal Mahal', 'Amber Fort'],
      );
    });

    test('the same places are used as before, spread over the days', () {
      expect(placesPerDay(21, 3, 4), [4, 4, 4]);
      expect(placesPerDay(5, 3, 4), [2, 2, 1]);
      expect(placesPerDay(0, 2, 4), [0, 0]);
      final ids = List.generate(12, (i) => i);
      final days = clusterIntoDays(
        ids,
        placesPerDay(ids.length, 3, 3),
        (i) => LatLng(30 + i * 0.1, 77),
      );
      expect(days.expand((d) => d).toSet(), {for (var i = 0; i < 9; i++) i});
    });
  });

  group('money and time tips', () {
    final peo = _stop('Reckong Peo market', 31.538, 78.27);
    final kalpa = _stop('Kalpa village', 31.539, 78.254);

    test('shared jeeps, union rates, weekend crowds, check-in and checkout',
        () {
      final tips = moneyAndTimeTips(
        _plan(
          start: friday,
          there: const [
            TripLeg(
              mode: TripLegMode.bus,
              from: 'Chandigarh',
              to: 'Reckong Peo',
              departs: '18:00',
              durationMinutes: 740,
            ),
          ],
          back: const [
            TripLeg(
              mode: TripLegMode.bus,
              from: 'Reckong Peo',
              to: 'Chandigarh',
              departs: '18:00',
              durationMinutes: 740,
            ),
          ],
          days: [
            TripDayPlan(dayNumber: 1, title: 'Peo', stops: [peo, kalpa]),
            TripDayPlan(dayNumber: 2, title: 'Kalpa', stops: [kalpa]),
            TripDayPlan(dayNumber: 3, title: 'Peo', stops: [peo]),
          ],
        ),
        index: timetable,
      ).join(' ');
      expect(tips, contains('Shared jeeps run Kalpa–Reckong Peo'));
      expect(tips, contains('union rate'));
      expect(tips, contains('weekend'));
      expect(tips, contains('You get in around 6:20 AM'));
      expect(tips, contains('until your 6:00 PM bus'));
    });

    test('no snow-road note for Varanasi in winter, though the journey '
        'starts at Delhi', () {
      final trip = _plan(
        destination: 'Varanasi',
        from: 'New Delhi',
        start: DateTime(2026, 12, 24),
        there: const [
          TripLeg(
            mode: TripLegMode.train,
            from: 'New Delhi station',
            to: 'Banaras station',
            departs: '20:05',
            durationMinutes: 605,
          ),
        ],
      );
      final titles = beforeYouGo(trip, index: timetable).map((s) => s.title);
      expect(titles, isNot(contains('Roads & season')));
      expect(titles, contains('Money & time'));
    });

    test('weekdays and no journey: the usual hotel times', () {
      final tips = moneyAndTimeTips(
        _plan(start: DateTime(2027, 1, 18)),
      ).join(' ');
      expect(tips, contains('All weekdays'));
      expect(tips, contains('check in at 12 PM and check out at 11 AM'));
      expect(tips, isNot(contains('Shared jeeps')));
    });
  });

  group('quality: a hotel night where an overnight journey ran', () {
    test('a daytime train to Varanasi counts; the overnight one does not', () {
      final routes = catalog;
      PlanQuality measure(String departs, int minutes) => measurePlan(
        _plan(
          destination: 'Varanasi',
          from: 'New Delhi',
          start: friday,
          budget: TripBudget.moderate,
          there: [
            TripLeg(
              mode: TripLegMode.train,
              from: 'New Delhi',
              to: 'Varanasi',
              departs: departs,
              durationMinutes: minutes,
            ),
          ],
          days: [
            TripDayPlan(
              dayNumber: 1,
              title: 'Ghats',
              stops: [_stop('Dashashwamedh Ghat', 25.3068, 83.0104)],
            ),
          ],
        ),
        routes: routes,
      );
      expect(measure('06:00', 480).missedOvernight, 1);
      expect(measure('20:05', 605).missedOvernight, 0);
      expect(
        QualitySummary([measure('06:00', 480)]).toJson()['missedOvernight'],
        1,
      );
    });
  });
}
