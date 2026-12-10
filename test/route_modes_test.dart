import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/journey_legs.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';
import 'package:real_world_exploration/features/transit/domain/timetable_bus_lookup.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:real_world_exploration/features/transit/presentation/travel_modes_card.dart';

/// A stand-in for the app's bus timetable.
class _Buses implements BusLookup {
  const _Buses(this.rides);

  final Map<String, BusRide> rides;

  @override
  BusRide? bestBus(String fromPlaceId, String toPlaceId, {int? after}) =>
      rides['$fromPlaceId>$toPlaceId'];
}

const _himmani = BusRide(
  minutes: 720,
  operator: 'HRTC',
  name: 'HRTC Himmani',
  departs: '17:50',
  fareInr: 800,
  approximate: false,
);

void main() {
  final catalog = parseRouteModes(
    File('assets/data/route_modes.json').readAsStringSync(),
  );
  final winter = DateTime(2026, 12, 15);
  final september = DateTime(2026, 9, 1);
  final timetable = TransitIndex.fromJson(
    jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
        as Map<String, dynamic>,
  );

  test('places named inside longer text: the first one', () {
    expect(catalog.find('Kinnaur (Kalpa & Chitkul)')?.id, 'kalpa');
    expect(catalog.find('Kalpa, Himachal Pradesh')?.id, 'kalpa');
    expect(catalog.find('reckong-peo')?.name, 'Reckong Peo');
    expect(catalog.find('Goa'), isNull);
  });

  group('with the real bus timetable', () {
    final buses = TimetableBusLookup(timetable.forMonth(12), catalog);

    test('Chandigarh → Kalpa is the overnight Himmani', () {
      final ride = buses.bestBus('chandigarh', 'kalpa')!;
      expect(ride.departs, '17:50');
      expect(ride.operator, 'HRTC');
      expect(ride.name, contains('Himmani'));
      expect(ride.bookable, isTrue);
      expect(buses.bestBus('delhi', 'kalpa'), isNull);
    });

    test('Delhi → Kalpa: fly to Chandigarh, then the Himmani', () {
      final modes = availableModes(
        catalog,
        'delhi',
        'kalpa',
        buses: buses,
        day: winter,
      )!;
      expect(modes.modes, contains(TransportMode.bus));
      final suggested = modes.suggested!;
      expect(suggested.title, 'Flight to Chandigarh airport, then bus');
      expect(suggested.legs.last.departs, '17:50');
      expect(suggested.legs.last.bookingUrl, contains('hrtc'));
    });

    test('a bus after a train leaves after the train gets in', () {
      // The 7:15 PM Shatabdi reaches Chandigarh at 10:35 PM: the 10 PM
      // Volvo has gone, so the next bus it is, with the wait shown.
      final modes = availableModes(
        catalog,
        'delhi',
        'manali',
        buses: buses,
        day: winter,
      )!;
      final viaTrain = modes.options.firstWhere(
        (o) =>
            o.legs.any((l) => l.name?.contains('12045') ?? false) &&
            o.legs.last.mode == TransportMode.bus,
      );
      final bus = viaTrain.legs.last;
      expect(bus.departs, isNot('22:00'));
      final trainIn = 19 * 60 + 15 + 200;
      final leaves = clockMinutes(bus.departs)!;
      expect(
        (leaves - trainIn + 1440) % 1440,
        greaterThanOrEqualTo(connectionMinutes),
      );
      expect(bus.waitMinutes, greaterThanOrEqualTo(connectionMinutes));
      // Kept when the trip saves the journey.
      expect(JourneyLeg.fromJson(bus.toJson()).waitMinutes, bus.waitMinutes);
    });

    test('Chandigarh → Manali: a direct bus, no flight in December', () {
      final modes = availableModes(
        catalog,
        'chandigarh',
        'manali',
        buses: TimetableBusLookup(timetable.forMonth(12), catalog),
        day: winter,
      )!;
      expect(modes.modes, contains(TransportMode.bus));
      expect(modes.modes, isNot(contains(TransportMode.flight)));
      expect(
        modes.options.any(
          (o) => o.legs.length == 1 && o.legs.single.mode == TransportMode.bus,
        ),
        isTrue,
      );
    });

    test('the planner prompt lists only what runs', () {
      final transit = TripPlannerService.transitFor(
        timetable,
        PlannerInput(
          destination: 'Kinnaur (Kalpa & Chitkul)',
          daysCount: 3,
          travelingFrom: 'Delhi',
          startDate: winter,
        ),
        null,
        routes: catalog,
      );
      expect(transit.modes, isNotNull);
      final prompt = TripPlannerService.transitPromptSection(transit);
      expect(prompt, contains('GETTING THERE'));
      expect(prompt, contains('Flight Delhi airport → Chandigarh airport'));
      expect(prompt, contains('never suggest another train, flight or bus'));
    });

    test('a picked journey is saved as the trip\'s own legs', () {
      final modes = availableModes(
        catalog,
        'delhi',
        'kalpa',
        buses: buses,
        day: winter,
      )!;
      final legs = tripLegsFor(modes.suggested!);
      expect(legs.map((l) => l.mode), [TripLegMode.flight, TripLegMode.bus]);
      expect(legs.last.departs, '17:50');
      expect(isSavedJourney(modes.suggested!, legs), isTrue);
      expect(isSavedJourney(modes.options.last, legs), isFalse);
    });
  });

  test('the route table is consistent', () {
    final hubIds = {for (final hub in catalog.hubs) hub.id};
    final placeIds = {for (final place in catalog.places) place.id};
    expect(hubIds, hasLength(catalog.hubs.length), reason: 'unique hubs');
    expect(placeIds, hasLength(catalog.places.length), reason: 'unique ids');
    for (final hub in catalog.hubs) {
      expect(placeIds, contains(hub.placeId), reason: hub.id);
    }
    for (final place in catalog.places) {
      for (final access in place.hubs) {
        expect(hubIds, contains(access.hubId), reason: place.id);
      }
    }
    for (final route in catalog.routes) {
      expect(
        hubIds,
        containsAll([route.fromHub, route.toHub]),
        reason: route.id,
      );
      expect(route.mode.scheduled, isTrue, reason: route.id);
      expect(catalog.booking, contains(route.operator), reason: route.id);
    }
  });

  group('Delhi → Kalpa', () {
    test('trains and flights reach hubs; no bus timetable yet', () {
      final modes = availableModes(catalog, 'delhi', 'Kalpa', day: winter)!;
      expect(modes.modes, [
        TransportMode.train,
        TransportMode.flight,
        TransportMode.taxi,
      ]);
      expect(
        modes.why,
        'Trains go as far as Shimla station; flights land at Chandigarh '
        'airport.',
      );
      final suggested = modes.suggested!;
      expect(suggested.title, 'Flight to Chandigarh airport, then taxi');
      expect(suggested.legs.last.snowRisk, isTrue);
      expect(modes.options.where((o) => o.suggested), hasLength(1));

      final toyTrain = modes.options.firstWhere(
        (o) => o.legs.any((l) => l.name?.contains('toy train') ?? false),
      );
      expect(toyTrain.legs.map((l) => l.mode), [
        TransportMode.train,
        TransportMode.train,
        TransportMode.taxi,
      ]);
      final shatabdi = toyTrain.legs.first;
      expect(shatabdi.departs, '07:40');
      expect(shatabdi.bookingUrl, contains('irctc'));
      expect(shatabdi.approximate, isFalse);
      expect(toyTrain.legs[1].snowRisk, isTrue);
      final taxi = toyTrain.legs.last;
      expect(taxi.bookingUrl, isNull);
      expect(taxi.payOnBoard, isFalse);
      expect(taxi.fareInr, 245 * 30);
      expect(taxi.fareMaxInr, 245 * 45);
    });

    test('with the bus timetable: fly to Chandigarh, then HRTC', () {
      final modes = availableModes(
        catalog,
        'delhi',
        'kalpa',
        day: winter,
        buses: const _Buses({'chandigarh>kalpa': _himmani}),
      )!;
      expect(modes.modes, [
        TransportMode.bus,
        TransportMode.train,
        TransportMode.flight,
        TransportMode.taxi,
      ]);
      final suggested = modes.suggested!;
      expect(suggested.title, 'Flight to Chandigarh airport, then bus');
      expect(suggested.legs.last.name, 'HRTC Himmani');
      expect(suggested.legs.last.bookingUrl, contains('hrtc'));
      expect(suggested.totalMinutes, 70 + 720);
      expect(suggested.totalFareInr, 800);
      expect(suggested.fareIncomplete, isTrue);
    });

    test('a shuttle with no online booking says pay on board', () {
      final modes = availableModes(
        catalog,
        'reckong-peo',
        'kalpa',
        buses: const _Buses({
          'reckong-peo>kalpa': BusRide(
            minutes: 30,
            operator: 'Local',
            name: 'Shuttle up to Kalpa',
            bookable: false,
          ),
        }),
      )!;
      final shuttle = modes.suggested!.legs.single;
      expect(shuttle.mode, TransportMode.jeep);
      expect(shuttle.payOnBoard, isTrue);
      expect(modes.modes, contains(TransportMode.bus));
    });
  });

  group('only what runs on the day', () {
    test('Delhi–Kullu flights ended after 24 Oct 2026', () {
      final december = availableModes(catalog, 'delhi', 'manali', day: winter)!;
      expect(december.modes, isNot(contains(TransportMode.flight)));
      expect(december.modes, contains(TransportMode.train));
      expect(december.why, startsWith('No flights go to Manali'));

      final earlier = availableModes(
        catalog,
        'delhi',
        'manali',
        day: september,
      )!;
      expect(earlier.modes, contains(TransportMode.flight));
    });

    test('in winter nothing public reaches Kaza: taxi only', () {
      final modes = availableModes(catalog, 'delhi', 'kaza', day: winter)!;
      expect(modes.modes, [TransportMode.taxi]);
      expect(modes.why, 'No trains or flights go to Kaza.');
      expect(modes.options.single.suggested, isTrue);
      expect(modes.tip, contains('June to October'));
    });

    test('unknown places give nothing', () {
      expect(availableModes(catalog, 'delhi', 'atlantis'), isNull);
      expect(availableModes(catalog, 'kalpa', 'kalpa'), isNull);
    });
  });

  test('sorting and the prompt section', () {
    final modes = availableModes(catalog, 'delhi', 'manali', day: winter)!;
    final fastest = modes.optionsFor(sort: JourneySort.fastest);
    for (var i = 1; i < fastest.length; i++) {
      expect(
        fastest[i].totalMinutes,
        greaterThanOrEqualTo(fastest[i - 1].totalMinutes),
      );
    }
    final comfort = modes.optionsFor(sort: JourneySort.comfort);
    expect(comfort.first.comfort, greaterThanOrEqualTo(comfort.last.comfort));
    expect(modes.optionsFor(mode: TransportMode.flight), isEmpty);

    final prompt = modesPromptSection(modes);
    expect(prompt, contains('Ways to get from Delhi to Manali'));
    expect(prompt, contains('[suggested]'));
    expect(prompt, contains('There are no flights on this route.'));
  });

  test('saved with the trip: round trip through JSON', () {
    final modes = availableModes(catalog, 'delhi', 'kalpa', day: winter)!;
    final back = TravelModes.fromJson(
      jsonDecode(jsonEncode(modes.toJson())) as Map<String, dynamic>,
    );
    expect(back.modes, modes.modes);
    expect(back.why, modes.why);
    expect(back.suggested!.title, modes.suggested!.title);
    expect(back.options.length, modes.options.length);
    expect(
      back.options.first.legs.first.bookingUrl,
      modes.options.first.legs.first.bookingUrl,
    );
  });

  test('times read like people say them', () {
    expect(formatJourneyMinutes(45), '45m');
    expect(formatJourneyMinutes(120), '2h');
    expect(formatJourneyMinutes(670), '11h 10m');
  });

  testWidgets('chips only for modes that exist', (tester) async {
    final modes = availableModes(catalog, 'delhi', 'kalpa', day: winter)!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: TravelModesCard(modes: modes)),
        ),
      ),
    );
    expect(find.widgetWithText(ChoiceChip, 'Train'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Flight'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Taxi'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Bus'), findsNothing);
    expect(find.text('Suggested'), findsOneWidget);
    expect(find.text('IRCTC'), findsWidgets);
    expect(find.text('Arrange locally'), findsWidgets);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Flight'));
    await tester.pump();
    expect(find.text('IRCTC'), findsNothing);
  });

  group('trains beyond Himachal (planner audit W7, W9)', () {
    test('Delhi → Varanasi by the Vande Bharat, except on Thursdays', () {
      // 11 December 2026 is a Friday, the 10th a Thursday.
      final friday = availableModes(
        catalog,
        'Delhi',
        'Varanasi',
        day: DateTime(2026, 12, 11),
      )!;
      final train = friday.options
          .expand((o) => o.legs)
          .firstWhere((l) => l.mode == TransportMode.train);
      expect(train.name, contains('22436'));
      expect(train.departs, '06:00');
      expect(train.classes, ['CC', 'EC']);
      expect(train.bookingTip, contains('Tatkal'));

      final thursday = availableModes(
        catalog,
        'Delhi',
        'Varanasi',
        day: DateTime(2026, 12, 10),
      )!;
      expect(
        thursday.options.expand((o) => o.legs).map((l) => l.name),
        isNot(contains(contains('22436'))),
      );
    });

    test('Agra and Jaipur have morning Shatabdis', () {
      for (final (to, number) in [('Agra', '12002'), ('Jaipur', '12015')]) {
        final modes = availableModes(
          catalog,
          'Delhi',
          to,
          day: DateTime(2026, 12, 14),
        )!;
        expect(
          modes.options.expand((o) => o.legs).map((l) => l.name ?? ''),
          contains(contains(number)),
          reason: to,
        );
      }
    });

    test('the class to suggest follows the budget', () {
      expect(trainClassFor(const ['CC', 'EC'], TripBudget.budget), 'CC');
      expect(trainClassFor(const ['CC', 'EC'], TripBudget.luxury), 'EC');
      expect(trainClassFor(const ['SL', '3A', '2A'], TripBudget.budget), 'SL');
      expect(trainClassFor(const ['SL', '3A', '2A'], TripBudget.moderate), '3A');
      expect(trainClassFor(const [], TripBudget.moderate), isNull);
    });

    test('a timed train becomes the journey there when there is no bus', () {
      final transit = TripPlannerService.transitFor(
        TransitIndex.empty(),
        PlannerInput(
          destination: 'Varanasi',
          daysCount: 3,
          travelingFrom: 'New Delhi',
          startDate: DateTime(2026, 12, 11),
        ),
        null,
        routes: catalog,
      );
      final legs = journeyThere(transit);
      expect(legs.map((l) => l.mode), contains(TripLegMode.train));
      expect(legs.first.departs, '06:00');
    });
  });
}

