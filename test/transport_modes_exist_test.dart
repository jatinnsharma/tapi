// December follow-ups, task 7: only show transport modes that really exist
// (chips, booking links, budget line, prompt), with one why-line.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';
import 'package:real_world_exploration/features/transit/domain/timetable_bus_lookup.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

TripPlan _plan(
  String destination, {
  String? from,
  List<TripLeg> there = const [],
  List<TripLeg> back = const [],
}) => TripPlan(
  id: 't',
  title: '3 days in $destination',
  destination: destination,
  daysCount: 3,
  companion: TripCompanion.friends,
  budget: TripBudget.budget,
  interests: const [],
  startDate: DateTime(2027, 1, 15),
  createdAt: DateTime(2026, 12, 10),
  days: const [],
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
  final june = DateTime(2027, 6, 15);
  final january = DateTime(2027, 1, 15);

  TravelModes modes(String from, String to, DateTime day) => availableModes(
    catalog,
    from,
    to,
    day: day,
    buses: TimetableBusLookup(timetable.forMonth(day.month), catalog),
  )!;

  test('hubs further than 200 km by road do not count', () {
    expect(catalog.maxHubRoadKm, 200);
  });

  group('what exists, from Delhi', () {
    test('Kalpa: no flight, no train; why names the nearest', () {
      final kalpa = modes('delhi', 'kalpa', june);
      expect(kalpa.modes, isNot(contains(TransportMode.flight)));
      expect(kalpa.modes, isNot(contains(TransportMode.train)));
      expect(kalpa.why, contains('the nearest are Shimla station, 245 km'));
      expect(
        kalpa.options.expand((o) => o.legs).map((l) => l.mode),
        everyElement(isNot(TransportMode.flight)),
      );
    });

    test('Kaza: no flight even in summer (Kullu airport is 250 km)', () {
      final kaza = modes('delhi', 'kaza', june);
      expect(kaza.modes, isNot(contains(TransportMode.flight)));
      expect(kaza.why, contains('Kullu–Manali airport (Bhuntar), 250 km'));
    });

    test('Chitkul: no train', () {
      final chitkul = modes('delhi', 'chitkul', june);
      expect(chitkul.modes, isNot(contains(TransportMode.train)));
      expect(chitkul.why, contains('Shimla station, 250 km'));
    });

    test('Varanasi: train and flight', () {
      final varanasi = modes('delhi', 'varanasi', january);
      expect(
        varanasi.modes,
        containsAll([TransportMode.train, TransportMode.flight]),
      );
      expect(varanasi.why, 'Flights land at Varanasi airport.');
    });

    test('Manali: the overnight HRTC Volvo from Delhi', () {
      final manali = modes('delhi', 'manali', january);
      expect(manali.modes, contains(TransportMode.bus));
      final volvo = manali.options.firstWhere(
        (o) => o.legs.length == 1 && o.legs.single.mode == TransportMode.bus,
      );
      expect(volvo.overnight, isTrue);
      expect(volvo.legs.single.bookingUrl, contains('hrtc'));
      expect(volvo.legs.single.approximate, isTrue);
    });
  });

  test('a frequent intercity bus is a bus, not a pay-on-board jeep', () {
    final ride = TimetableBusLookup(
      timetable.forMonth(1),
      catalog,
    ).bestBus('delhi', 'chandigarh')!;
    expect(ride.bookable, isTrue);
    final shuttle = TimetableBusLookup(
      timetable.forMonth(6),
      catalog,
    ).bestBus('reckong-peo', 'kalpa')!;
    expect(shuttle.bookable, isFalse);
  });

  test('from Delhi to Kalpa the Chandigarh bus is taken late, not at 6 AM '
      'with hours to wait', () {
    final j = timetable
        .forMonth(6)
        .journeys('delhi-isbt-kashmere-gate', 'kalpa')
        .firstWhere((j) => j.trips.length > 1);
    final first = j.trips.first;
    final next = j.trips[1];
    expect(first.service.id, 'delhi-chandigarh-frequent');
    expect(next.departs - first.arrives, lessThan(20 + 30));
    expect(next.departs - first.arrives, greaterThanOrEqualTo(20));
  });

  group('reachableModes, without a starting city', () {
    test('Kalpa and Chitkul: bus and taxi only', () {
      for (final place in ['Kalpa', 'Chitkul', 'Kaza']) {
        expect(
          reachableModes(catalog, place, day: june),
          [TransportMode.bus, TransportMode.taxi],
          reason: place,
        );
      }
    });

    test('Varanasi: every mode; unknown places: null', () {
      expect(reachableModes(catalog, 'Varanasi'), [
        TransportMode.bus,
        TransportMode.train,
        TransportMode.flight,
        TransportMode.taxi,
      ]);
      expect(reachableModes(catalog, 'Atlantis'), isNull);
    });
  });

  group('booking links', () {
    test('no train or flight link where none runs', () {
      final labels = bookingLinksFor(
        _plan('Kalpa'),
        himachal: true,
        modes: reachableModes(catalog, 'Kalpa'),
      ).map((l) => l.label);
      expect(labels, isNot(contains('Trains')));
      expect(labels, isNot(contains('Flights')));
      expect(labels, containsAll(['Hotels & stays', 'HRTC buses', 'Buses']));
    });

    test('Varanasi keeps both; unknown modes keep every link', () {
      final varanasi = bookingLinksFor(
        _plan('Varanasi'),
        modes: reachableModes(catalog, 'Varanasi'),
      ).map((l) => l.label);
      expect(varanasi, containsAll(['Trains', 'Flights']));
      expect(
        bookingLinksFor(_plan('Goa')).map((l) => l.label),
        containsAll(['Trains', 'Flights']),
      );
    });
  });

  group('the rest of the trip says only what exists', () {
    test('the packing list does not name trains or flights', () {
      final items = packingListFor(_plan('Kalpa')).expand((s) => s.items);
      expect(items, contains('Tickets for the journey'));
      expect(items.join(' '), isNot(contains('flight')));
    });

    test('the budget names the journey by its real modes', () {
      String label(List<TripLeg> legs) => estimateBudget(
        _plan('Varanasi', there: legs),
      ).lines.first.label;
      expect(
        label(const [
          TripLeg(mode: TripLegMode.bus, departs: '17:50', fareInr: 953),
        ]),
        'Buses there & back',
      );
      expect(
        label(const [
          TripLeg(mode: TripLegMode.train, departs: '20:05', fareInr: 450),
          TripLeg(mode: TripLegMode.cab, fareInr: 200),
        ]),
        'Train + cab there & back',
      );
      // A train with no listed fare isn't named in a total without it.
      expect(
        label(const [
          TripLeg(mode: TripLegMode.train, departs: '20:05'),
          TripLeg(mode: TripLegMode.cab, fareInr: 250),
        ]),
        'Cab there & back',
      );
    });

    test('the planner prompt says which modes do not run', () {
      final prompt = modesPromptSection(modes('delhi', 'chitkul', june));
      expect(prompt, contains('There are no trains or flights on this route.'));
    });
  });
}
