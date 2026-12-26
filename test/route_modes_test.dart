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

  @override
  bool covers(String fromPlaceId, String toPlaceId) => true;
}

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

  test('a taxi all the way goes by the real road, not a straight line', () {
    JourneyLeg taxi(String from, String to, DateTime day) => availableModes(
      catalog,
      from,
      to,
      day: day,
    )!.options.firstWhere((o) => o.title.startsWith('Taxi')).legs.single;

    // Chandigarh–Kalpa is about 335 km and 11 hours by car.
    final kalpa = taxi('chandigarh', 'kalpa', winter);
    expect(kalpa.roadKm, inInclusiveRange(325, 350));
    expect(kalpa.minutes / 60, inInclusiveRange(10, 12));
    expect(kalpa.fareInr, inInclusiveRange(9700, 10500));

    // Kunzum Pass is under snow in winter: round by Shimla and Kinnaur.
    expect(taxi('manali', 'kaza', september).roadKm, lessThan(200));
    expect(taxi('manali', 'kaza', winter).roadKm, greaterThan(600));
    expect(taxi('kaza', 'manali', winter).roadKm, greaterThan(600));
  });

  test('every two places have a road distance', () {
    for (final a in catalog.places) {
      for (final b in catalog.places) {
        if (a.id == b.id) continue;
        expect(
          catalog.roadKmBetween(a.id, b.id, month: 7),
          isNotNull,
          reason: '${a.id} – ${b.id}',
        );
      }
    }
  });

  group('with the real bus timetable', () {
    final buses = TimetableBusLookup(timetable.forMonth(12), catalog);

    test('Chandigarh → Kalpa is the overnight Himmani', () {
      final ride = buses.bestBus('chandigarh', 'kalpa')!;
      expect(ride.departs, '17:50');
      expect(ride.operator, 'HRTC');
      expect(ride.name, contains('Himmani'));
      expect(ride.bookable, isTrue);
      // From Delhi: a bus to Chandigarh first, a bus all the same.
      final fromDelhi = buses.bestBus('delhi', 'kalpa')!;
      expect(fromDelhi.bookable, isTrue);
    });

    test('Delhi → Kalpa: no train or flight within 200 km, buses via '
        'Chandigarh', () {
      final modes = availableModes(
        catalog,
        'delhi',
        'kalpa',
        buses: buses,
        day: winter,
      )!;
      expect(modes.modes, [TransportMode.bus, TransportMode.taxi]);
      expect(
        modes.why,
        'No trains or flights go to Kalpa; the nearest are Shimla station, '
        '245 km, and Chandigarh airport, 345 km.',
      );
      final suggested = modes.suggested!;
      expect(suggested.mainMode, TransportMode.bus);
      expect(suggested.legs.single.bookingUrl, isNotNull);
    });

    test('a bus after a train leaves after the train gets in', () {
      // The 7:15 PM Shatabdi reaches Chandigarh at 10:35 PM: no bus to
      // Mandi leaves that late, so the next one in the morning, with the
      // wait shown.
      final modes = availableModes(
        catalog,
        'delhi',
        'mandi',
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
      expect(prompt, contains('Bus Delhi → Kalpa'));
      expect(prompt, isNot(contains('Flight Delhi airport')));
      expect(prompt, contains('There are no trains or flights on this route.'));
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
      expect(legs.map((l) => l.mode), [TripLegMode.bus]);
      expect(legs.single.departs, isNotNull);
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

  group('Delhi → Shimla and Kalpa', () {
    test('Kalpa: no station or airport within 200 km, so taxi only without '
        'the bus timetable', () {
      final modes = availableModes(catalog, 'delhi', 'Kalpa', day: winter)!;
      expect(modes.modes, [TransportMode.taxi]);
      expect(
        modes.why,
        'No trains or flights go to Kalpa; the nearest are Shimla station, '
        '245 km, and Chandigarh airport, 345 km.',
      );
      expect(modes.options.single.suggested, isTrue);
      expect(modes.options.single.legs.single.snowRisk, isTrue);
    });

    test('Shimla: the toy train from Kalka, flights to Chandigarh', () {
      final modes = availableModes(catalog, 'delhi', 'shimla', day: winter)!;
      expect(modes.modes, [
        TransportMode.train,
        TransportMode.flight,
        TransportMode.taxi,
      ]);
      expect(modes.why, 'Flights land at Chandigarh airport.');
      expect(modes.options.where((o) => o.suggested), hasLength(1));

      final toyTrain = modes.options.firstWhere(
        (o) => o.legs.any((l) => l.name?.contains('toy train') ?? false),
      );
      expect(toyTrain.legs.map((l) => l.mode), [
        TransportMode.train,
        TransportMode.train,
      ]);
      final shatabdi = toyTrain.legs.first;
      expect(shatabdi.departs, '07:40');
      expect(shatabdi.bookingUrl, contains('irctc'));
      expect(shatabdi.approximate, isFalse);
      expect(toyTrain.legs[1].snowRisk, isTrue);
      final viaKalka = modes.options.firstWhere(
        (o) =>
            o.legs.first.departs == '07:40' &&
            o.legs.last.mode == TransportMode.taxi,
      );
      final taxi = viaKalka.legs.last;
      expect(taxi.bookingUrl, isNull);
      expect(taxi.payOnBoard, isFalse);
      expect(taxi.fareInr, 90 * 30);
      expect(taxi.fareMaxInr, 90 * 45);
    });

    test('with the bus timetable: fly to Chandigarh, then HRTC', () {
      const volvo = BusRide(
        minutes: 240,
        operator: 'HRTC',
        name: 'HRTC Himmani',
        departs: '18:00',
        fareInr: 450,
        approximate: false,
      );
      final modes = availableModes(
        catalog,
        'delhi',
        'shimla',
        day: winter,
        buses: const _Buses({'chandigarh>shimla': volvo}),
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
      expect(suggested.totalMinutes, 70 + 240);
      expect(suggested.totalFareInr, 450);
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
      // Chandigarh station is 310 km from Manali: too far to count.
      expect(december.modes, isNot(contains(TransportMode.train)));
      expect(
        december.why,
        'No trains or flights go to Manali; the nearest is Chandigarh '
        'station, 310 km.',
      );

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
      expect(
        modes.why,
        'No trains or flights go to Kaza; the nearest are Shimla station, '
        '420 km, and Kullu–Manali airport (Bhuntar), 250 km.',
      );
      expect(modes.options.single.suggested, isTrue);
      expect(modes.tip, contains('June to October'));
    });

    test('unknown places give nothing', () {
      expect(availableModes(catalog, 'delhi', 'atlantis'), isNull);
      expect(availableModes(catalog, 'kalpa', 'kalpa'), isNull);
    });
  });

  test('sorting and the prompt section', () {
    final modes = availableModes(catalog, 'delhi', 'mandi', day: winter)!;
    expect(modes.options.length, greaterThan(1));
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
    expect(prompt, contains('Ways to get from Delhi to Mandi'));
    expect(prompt, contains('[suggested]'));
    expect(prompt, contains('There are no flights on this route.'));
  });

  test('saved with the trip: round trip through JSON', () {
    final modes = availableModes(catalog, 'delhi', 'shimla', day: winter)!;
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
    final modes = availableModes(catalog, 'delhi', 'shimla', day: winter)!;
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
      expect(trainClassFor(const ['SL', '3A', '2A', '1A'], TripBudget.luxury), '2A');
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
      // Not a luxury trip: the overnight Shiv Ganga, not the flight or the
      // daytime Vande Bharat.
      expect(legs.first.departs, '20:05');
    });
  });
}

