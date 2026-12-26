import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/planner/domain/day_feasibility.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/boarding_points.dart';
import 'package:real_world_exploration/features/transit/domain/day_transit_advice.dart';
import 'package:real_world_exploration/features/transit/domain/transit.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:real_world_exploration/features/transit/presentation/boarding_points_card.dart';

// A real trip that went wrong (December 2026): staying in Kalpa, out to
// Chitkul, then a taxi all the way to Reckong Peo for the bus home. The bus
// from Chitkul passes Sangla, on the same road, and nobody told them.

TransitIndex _bundled() => TransitIndex.fromJson(
  jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);

const _kalpa = LatLng(31.5390, 78.2540);
const _chitkul = LatLng(31.3517, 78.4374);

TripStop _stop(String id, LatLng at) => TripStop(
  id: id,
  placeName: id,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: 60,
  latitude: at.latitude,
  longitude: at.longitude,
  category: 'nature',
);

TripPlan _kinnaur({List<TripLeg> back = const []}) => TripPlan(
  id: 'trip',
  title: 'Kalpa',
  destination: 'Kalpa',
  daysCount: 2,
  createdAt: DateTime(2026, 12, 8),
  travelingFrom: 'Chandigarh',
  days: [
    TripDayPlan(
      dayNumber: 1,
      title: 'Kalpa',
      stops: [_stop('Kalpa village', _kalpa)],
      sleepAt: 'Chitkul',
    ),
    TripDayPlan(
      dayNumber: 2,
      title: 'Chitkul',
      stops: [_stop('Chitkul village', _chitkul)],
    ),
  ],
  returnJourney: back,
);

void main() {
  late TransitIndex index;
  late TransitStop chitkul, sangla, peo, kalpa, home;
  setUp(() {
    index = _bundled();
    chitkul = index.stop('chitkul')!;
    sangla = index.stop('sangla')!;
    peo = index.stop('reckong-peo')!;
    kalpa = index.stop('kalpa')!;
    home = index.stop('chandigarh-isbt-43')!;
  });

  group('the timetable', () {
    test('HRTC-194 leaves Chitkul 3:30 PM, in Chandigarh 7 AM, ₹923', () {
      final bus = index
          .trips('chitkul', 'chandigarh-isbt-43')
          .singleWhere((t) => t.service.id == 'hrtc-chitkul-chd-194');
      expect(formatClock(bus.departs), '3:30 PM');
      expect(formatClock(bus.arrives), '7:00 AM (+1)');
      expect(bus.fareInr, 923);
      expect(bus.departsEstimated, isFalse);
      // It doesn't go up to Reckong Peo.
      expect(
        bus.service.calls.map((c) => c.stopId),
        isNot(contains('reckong-peo')),
      );
    });

    test('part of a route: a fare "up to", and an estimated time says so', () {
      final bus = index
          .trips('sangla', 'chandigarh-isbt-43')
          .singleWhere((t) => t.service.id == 'hrtc-chitkul-chd-194');
      expect(bus.fareInr, isNull);
      expect(bus.fareUpToInr, 923);
      expect(bus.departsEstimated, isTrue);
      expect(bus.toTripLeg().approximate, isTrue);
      // Guides give 5 to 5:30 PM at Sangla.
      expect(bus.departs, inInclusiveRange(17 * 60, 17 * 60 + 30));
    });

    test('distances run in order along every route', () {
      for (final s in index.services) {
        final km = [for (final c in s.calls) ?c.km];
        for (var i = 1; i < km.length; i++) {
          expect(km[i], greaterThan(km[i - 1]), reason: s.id);
        }
      }
    });

    test('nobody is told to change buses at a roadside stop', () {
      for (final (a, b) in [
        ('sangla', 'chandigarh-isbt-43'),
        ('chitkul', 'kalpa'),
        ('chandigarh-isbt-43', 'chitkul'),
        ('kalpa', 'shimla-isbt'),
      ]) {
        for (final j in index.journeys(a, b, limit: 50)) {
          for (final t in j.trips.skip(1)) {
            expect(t.from.roadside, isFalse, reason: '$a → $b');
          }
        }
      }
    });
  });

  group('getting off on the way there', () {
    test('Chandigarh to Sangla: Karcham, not up to Reckong Peo and back', () {
      final j = index.journeys(home.id, sangla.id).first;
      final early = getOffEarlier(index, j)!;
      expect(early.at.id, 'karcham');
      expect(early.hub.id, peo.id);
      expect(early.beforeHubKm, 24);
      expect(early.remainingKm, 18);
      expect(early.savesKm, 48);
      final text = getOffMessage(early);
      expect(text, contains('turns off at Karcham, ~24 km before Reckong Peo'));
      expect(text, contains('about 48 km'));
      expect(text, contains('only a roadside stop'));
    });

    test(
      'the rule holds wherever the timetable doubles back, and only there',
      () {
        final towns = [
          for (final s in index.stops.values)
            if (!s.roadside) s,
        ];
        for (final a in towns) {
          for (final b in towns) {
            if (a.id == b.id) continue;
            for (final j in index.journeys(a.id, b.id).take(2)) {
              final early = getOffEarlier(index, j);
              if (early == null) continue;
              // Never a change that isn't there, a place behind, or no saving.
              expect(j.changes, greaterThan(0));
              expect(early.savesKm, greaterThanOrEqualTo(20));
              expect(early.to.id, b.id);
              expect(early.remainingKm, lessThanOrEqualTo(60));
              expect(
                early.remainingKm,
                lessThan(index.roadKm(early.hub.id, early.to.id)!),
                reason: '${a.town} → ${b.town}',
              );
            }
          }
        }
        // A direct bus, or a change on a straight road, has nothing to skip.
        for (final j in index.journeys(home.id, kalpa.id)) {
          expect(getOffEarlier(index, j), isNull);
        }
      },
    );
  });

  group('boardingOptions', () {
    test('from Chitkul: the bus right there comes first, no taxi', () {
      final first = boardingOptions(index, chitkul, home).first;
      expect(first.trip.service.id, 'hrtc-chitkul-chd-194');
      expect(first.isAway, isFalse);
      expect(first.taxi, isNull);
    });

    test('each bus once, from its nearest stop', () {
      final options = boardingOptions(index, sangla, home);
      final ids = options.map((o) => o.trip.service.id).toList();
      expect(ids.toSet().length, ids.length);
      // The Peo buses are met at Karcham, not by going up to Peo.
      final peoBus = options.singleWhere(
        (o) => o.trip.service.id == 'hrtc-peo-chd-182',
      );
      expect(peoBus.boardAt.id, 'karcham');
      expect(peoBus.roadKm, 18);
      expect(peoBus.taxi, isNotNull);
    });

    test('from Kalpa: the shuttle down to Peo, not only a taxi', () {
      final bus = boardingOptions(
        index,
        kalpa,
        home,
      ).singleWhere((o) => o.trip.service.id == 'hrtc-peo-chd-179');
      expect(bus.boardAt.id, 'reckong-peo');
      final ride = bus.localRide!;
      expect(ride.from.id, 'kalpa');
      expect(ride.arrives, lessThanOrEqualTo(bus.trip.departs - 20));
      final legs = legsFor(bus, kalpa);
      expect(legs.map((l) => l.to), ['Reckong Peo', 'Chandigarh']);
      expect(legs.first.mode, isNot(TripLegMode.cab));

      // The 6 AM leaves before the first shuttle: only a taxi makes it.
      final early = boardingOptions(
        index,
        kalpa,
        home,
      ).singleWhere((o) => o.trip.service.id == 'hrtc-peo-chd-219');
      expect(early.localRide, isNull);
      expect(legsFor(early, kalpa).first.mode, TripLegMode.cab);
    });

    test('nothing for places the timetable does not link', () {
      expect(boardingOptions(index, home, home), isEmpty);
      expect(
        boardingOptions(
          index,
          index.stop('dharamshala')!,
          kalpa,
          maxTaxiKm: 50,
        ),
        isEmpty,
      );
    });
  });

  test(
    'the bus from Chitkul also stops at Rakcham, Sangla, Karcham, Tapri',
    () {
      final bus = boardingOptions(index, chitkul, home).first.trip;
      expect(alsoStopsAt(index, bus).map((t) => t.from.id), [
        'rakcham',
        'sangla',
        'karcham',
        'tapri',
      ]);
    },
  );

  group('skippableHub', () {
    test('Chitkul and Sangla: no need for the taxi to Reckong Peo', () {
      for (final from in [chitkul, sangla]) {
        final skip = skippableHub(index, from, home)!;
        expect(skip.hub.id, 'reckong-peo');
        expect(skip.instead.trip.service.id, 'hrtc-chitkul-chd-194');
        expect(skip.instead.roadKm, 0);
        expect(skip.saves!.$1, greaterThan(0));
      }
      expect(skippableHub(index, chitkul, home)!.hubKm, 66);
      expect(skippableHub(index, sangla, home)!.hubKm, 42);
    });

    test('from Kalpa, Peo is on the way: nothing to skip', () {
      expect(skippableHub(index, kalpa, home, hub: peo), isNull);
      expect(skippableHub(index, peo, home), isNull);
    });

    test('a bus only travel guides know is no reason to skip a stand', () {
      final guidesOnly = TransitIndex(
        stops: index.stops.values.toList(),
        services: [
          for (final s in index.services)
            if (s.id != 'hrtc-chitkul-chd-194') s,
        ],
      );
      final skip = skippableHub(guidesOnly, sangla, home);
      // Karcham, for a bus on sale, is fine; the 7 AM from Sangla isn't it.
      expect(skip?.instead.trip.service.approximate, isNot(isTrue));
    });
  });

  group('the trip', () {
    test('the way home starts where the last day ends, not at the base', () {
      final plan = _kinnaur();
      expect(returnStartFor(plan, index)?.id, 'chitkul');
      final legs = suggestedTravelLegs(index, plan);
      expect(legs.back.single.from, 'Chitkul');
      expect(legs.back.single.departs, '15:30');
    });

    test('a saved way home from Kalpa moves to the bus from Chitkul', () {
      final plan = _kinnaur(
        back: index.recommended('kalpa', 'chandigarh-isbt-43')!.toTripLegs(),
      );
      final fixed = returnFromLastTown(plan, index: index);
      expect(fixed.returnJourney.single.from, 'Chitkul');
      expect(fixed.returnJourney.single.fareInr, 923);
    });

    test('ending in Kalpa, the way home is not from Sangla 50 km back', () {
      final december = index.forMonth(12);
      final plan = _kinnaur(
        back: december
            .recommended('sangla', 'chandigarh-isbt-43')!
            .toTripLegs(),
      );
      final ends = plan.copyWith(
        days: [
          plan.days.first,
          TripDayPlan(
            dayNumber: 2,
            title: 'Kalpa',
            stops: [_stop('Narayan-Nagini Temple', _kalpa)],
          ),
        ],
      );
      expect(plan.returnJourney.first.from, 'Sangla');
      final fixed = returnFromLastTown(ends, index: december);
      expect(fixed.returnJourney.first.from, 'Kalpa');
      expect(fixed.returnJourney.last.to, 'Chandigarh');
      // Time to get from one to the other.
      expect(fixed.returnJourney, hasLength(2));
      final [shuttle, bus] = fixed.returnJourney;
      expect(shuttle.to, bus.from);
      expect(
        bus.departsMinutes! - shuttle.departsMinutes!,
        greaterThanOrEqualTo(shuttle.durationMinutes!),
      );
    });

    test('the last day says to go home from there, not back to Kalpa', () {
      final plan = _kinnaur();
      final bases = dayBasesFor(plan, 1, index);
      final notes = transitNotesForDay(
        TripDayPlan(
          dayNumber: 2,
          title: 'Sangla and Chitkul',
          stops: [
            _stop('Sangla', sangla.location),
            _stop('Chitkul village', _chitkul),
          ],
        ),
        index,
        startFrom: sangla,
        base: bases.sleepAt,
        home: homeAfterDay(plan, 1, index),
      );
      expect(notes.last.warning, isFalse);
      expect(notes.last.text, contains('at 3:30 PM straight to Chandigarh'));
      expect(notes.last.text, contains('No need to go to Reckong Peo'));
    });

    test('only the last day heads home, and never by bus in their own car', () {
      final plan = _kinnaur();
      expect(homeAfterDay(plan, 0, index), isNull);
      expect(homeAfterDay(plan, 1, index)?.id, 'chandigarh-isbt-43');
      expect(
        homeAfterDay(plan.copyWith(ownCar: const OwnCar()), 1, index),
        isNull,
      );
    });
  });

  testWidgets('the card fits a small phone with large text', (t) async {
    t.view.physicalSize = const Size(320, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final start in [chitkul, kalpa, sangla]) {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: BoardingPointsSection(
                  key: ValueKey(start.id),
                  index: index,
                  towns: [kalpa, sangla, chitkul],
                  start: start,
                  home: home,
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull, reason: start.id);
    }
  });

  testWidgets('the card: change town, see the advice, pick a bus', (t) async {
    List<TripLeg>? chosen;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BoardingPointsSection(
              index: index,
              towns: [kalpa, sangla, chitkul],
              start: chitkul,
              home: home,
              onChoose: (legs) => chosen = legs,
            ),
          ),
        ),
      ),
    );
    expect(find.text('No need to go to Reckong Peo'), findsOneWidget);
    Finder onBus(String stop, String words) => find.descendant(
      of: find.byKey(ValueKey('board-hrtc-chitkul-chd-194-$stop')),
      matching: find.textContaining(words),
    );
    expect(onBus('chitkul', '3:30 PM → 7:00 AM (+1)'), findsOneWidget);
    expect(onBus('chitkul', '· ₹923'), findsOneWidget);
    expect(find.textContaining('Sangla ≈ 5:05 PM'), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, 'Sangla'));
    await t.pumpAndSettle();
    expect(onBus('sangla', '≈ 5:05 PM → 7:00 AM (+1)'), findsOneWidget);
    expect(onBus('sangla', '· up to ₹923'), findsOneWidget);
    expect(find.textContaining('Time not confirmed'), findsWidgets);

    await t.tap(
      find.byKey(const ValueKey('board-hrtc-chitkul-chd-194-sangla')),
    );
    expect(chosen!.single.from, 'Sangla');
    expect(chosen!.single.departs, '17:05');

    // A bus that needs a taxi first saves the taxi too.
    await t.ensureVisible(find.textContaining('Show all'));
    await t.tap(find.textContaining('Show all'));
    await t.pumpAndSettle();
    final viaKarcham = find.byKey(
      const ValueKey('board-hrtc-peo-chd-182-karcham'),
    );
    await t.ensureVisible(viaKarcham);
    await t.tap(viaKarcham);
    expect(chosen!.map((l) => l.mode), [TripLegMode.cab, TripLegMode.bus]);
  });
}
