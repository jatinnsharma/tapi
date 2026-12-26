import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/day_transit_advice.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

TransitIndex _bundled() {
  final raw = File(TransitRepository.assetPath).readAsStringSync();
  return TransitIndex.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

const _kalpa = LatLng(31.5390, 78.2540);
const _peo = LatLng(31.5380, 78.2700);
const _chitkul = LatLng(31.3517, 78.4374);
const _varanasi = LatLng(25.3176, 82.9739);

TripStop _stop(String id, LatLng at) => TripStop(
  id: id,
  placeName: id,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: 90,
  latitude: at.latitude,
  longitude: at.longitude,
  category: 'nature',
);

TripDayPlan _day(List<TripStop> stops) =>
    TripDayPlan(dayNumber: 2, title: 'Day 2', stops: stops);

TripPlan _plan(String destination, List<TripDayPlan> days, {String? from}) =>
    TripPlan(
      id: 'trip',
      title: destination,
      destination: destination,
      daysCount: days.length,
      createdAt: DateTime(2026, 12, 8),
      days: days,
      travelingFrom: from,
    );

void main() {
  late TransitIndex index;
  setUp(() => index = _bundled());

  group('transitNotesForDay', () {
    test('a day in Kalpa needs no bus', () {
      final notes = transitNotesForDay(
        _day([_stop('Kalpa village', _kalpa), _stop('Suicide Point', _kalpa)]),
        index,
        base: index.stop('kalpa'),
      );
      expect(notes, isEmpty);
    });

    test('a trip down to Peo gives the bus and the last one back', () {
      final notes = transitNotesForDay(
        _day([_stop('Peo market', _peo)]),
        index,
        base: index.stop('kalpa'),
      );
      expect(notes, hasLength(2));
      expect(notes.first.text, startsWith('Kalpa → Reckong Peo:'));
      expect(notes.last.warning, isFalse);
      expect(notes.last.text, contains('6:00 PM'));
    });

    test('Chitkul as a day trip from Kalpa is flagged', () {
      final notes = transitNotesForDay(
        _day([_stop('Chitkul village', _chitkul)]),
        index,
        base: index.stop('kalpa'),
      );
      expect(notes.first.text, startsWith('Kalpa → Chitkul:'));
      expect(notes.last.warning, isTrue);
      expect(notes.last.text, contains('Stay the night in Chitkul'));
    });

    test('the last day names the ride home chosen for the trip', () {
      const bus = TripLeg(
        mode: TripLegMode.bus,
        from: 'Reckong Peo',
        to: 'Chandigarh',
        departs: '18:30',
        durationMinutes: 655,
        operator: 'HRTC',
        serviceName: 'Ordinary',
      );
      // The day ends in Reckong Peo, where the bus leaves.
      final there = transitNotesForDay(
        _day([_stop('Peo market', _peo)]),
        index,
        base: index.stop('kalpa'),
        home: index.stop('chandigarh-isbt-43'),
        wayHome: const [bus],
      );
      expect(
        there.last.text,
        'Going home: HRTC Ordinary from Reckong Peo at 6:30 PM.',
      );
      expect(there.where((n) => n.text.contains('11:30')), isEmpty);

      // It ends in Kalpa: when to go down for it.
      final above = transitNotesForDay(
        _day([_stop('Peo market', _peo), _stop('Kalpa village', _kalpa)]),
        index,
        base: index.stop('kalpa'),
        home: index.stop('chandigarh-isbt-43'),
        wayHome: const [bus],
      );
      expect(above.any((n) => n.warning), isFalse);
      expect(
        above[above.length - 2].text,
        allOf(startsWith('Kalpa → Reckong Peo: leave by'), contains('ride home')),
      );
      expect(above.last.text, startsWith('Going home: HRTC'));

      // A day in Kalpa alone still says how to get home.
      final still = transitNotesForDay(
        _day([_stop('Kalpa village', _kalpa)]),
        index,
        base: index.stop('kalpa'),
        wayHome: const [bus],
      );
      expect(still.single.text, contains('6:30 PM'));
    });

    test('a ride home nobody can get to in time is flagged', () {
      final notes = transitNotesForDay(
        _day([_stop('Chitkul village', _chitkul)]),
        index,
        base: index.stop('kalpa'),
        wayHome: const [
          TripLeg(
            mode: TripLegMode.bus,
            from: 'Reckong Peo',
            to: 'Chandigarh',
            departs: '11:30',
            durationMinutes: 655,
          ),
        ],
      );
      expect(notes.any((n) => n.warning && n.text.contains('plan a cab')), isTrue);
    });

    test('a change on the way home is named too', () {
      final notes = transitNotesForDay(
        _day([_stop('Kalpa village', _kalpa)]),
        index,
        base: index.stop('kalpa'),
        wayHome: const [
          TripLeg(mode: TripLegMode.cab, from: 'Kalpa', to: 'Reckong Peo'),
          TripLeg(
            mode: TripLegMode.bus,
            from: 'Reckong Peo',
            to: 'Chandigarh',
            departs: '18:30',
            operator: 'HRTC',
            approximate: true,
          ),
        ],
      );
      expect(
        notes.last.text,
        'Going home: a cab to Reckong Peo, then HRTC from Reckong Peo '
        'around 6:30 PM.',
      );
    });

    test('places with no buses nearby give no notes', () {
      final notes = transitNotesForDay(
        _day([_stop('Ghat', _varanasi)]),
        index,
        base: index.stop('kalpa'),
      );
      expect(notes, isEmpty);
    });
  });

  group('transitBaseFor', () {
    test('reads the destination name', () {
      final plan = _plan('Kinnaur (Kalpa & Chitkul)', [
        _day([_stop('Kalpa village', _kalpa)]),
      ]);
      expect(transitBaseFor(plan, index)?.id, 'kalpa');
    });

    test('ignores a same-name town far from the plan', () {
      final plan = _plan('Rampur', [
        _day([_stop('Rampur fort', const LatLng(28.8, 79.03))]),
      ]);
      expect(transitBaseFor(plan, index), isNull);
    });
  });

  test('suggestedTravelLegs fills the journey from Chandigarh', () {
    final plan = _plan(
      'Kalpa',
      [_day([_stop('Kalpa village', _kalpa)])],
      from: 'Chandigarh',
    );
    final legs = suggestedTravelLegs(index, plan);
    expect(legs.there.first.operator, 'HRTC');
    expect(legs.there.first.departs, '17:50');
    expect(legs.there.first.boardingPoint, 'ISBT Sector 43 (HRTC counters)');
    expect(legs.there.last.to, 'Kalpa');
    expect(legs.back.first.from, 'Kalpa');
  });

  group('planner', () {
    test('transitFor suggests the overnight Himmani and the way back', () {
      final transit = TripPlannerService.transitFor(
        index,
        const PlannerInput(
          destination: 'Kinnaur (Kalpa & Chitkul)',
          daysCount: 3,
          travelingFrom: 'Chandigarh',
        ),
        const LatLng(31.5385, 78.2562),
      );
      expect(transit.destination?.id, 'kalpa');
      expect(transit.there?.first.service.id, 'hrtc-chd-peo-himmani-1750');
      expect(transit.back?.first.service.id, 'hrtc-kalpa-chd-1530');
      expect(transit.arrivalTip, contains('7:30 AM'));
      expect(transit.arrivalTip, contains('overnight'));

      final prompt = TripPlannerService.transitPromptSection(transit);
      expect(prompt, contains('PUBLIC TRANSPORT'));
      expect(prompt, contains('17:50'));
      expect(prompt, contains('Never invent bus times'));
    });

    test('no timetable, no transit section', () {
      final transit = TripPlannerService.transitFor(
        index,
        const PlannerInput(destination: 'Varanasi', daysCount: 3),
        _varanasi,
      );
      expect(transit.there, isNull);
      expect(TripPlannerService.transitPromptSection(transit), isEmpty);
    });
  });

  group('verifyLegs', () {
    TripDayPlan dayWithLeg(TripLeg leg) => TripDayPlan(
      dayNumber: 2,
      title: 'Day 2',
      stops: [_stop('Peo market', _peo), _stop('Sangla', const LatLng(31.4257, 78.2617)).copyWith(legFromPrevious: leg)],
    );

    test('a bus in the timetable takes the timetable details', () {
      final day = TripPlannerService.verifyLegs(
        dayWithLeg(
          const TripLeg(
            mode: TripLegMode.bus,
            from: 'Recong Peo',
            to: 'Sangla',
            departs: '09:30',
          ),
        ),
        index,
      );
      final leg = day.stops.last.legFromPrevious!;
      expect(leg.durationMinutes, 150);
      expect(leg.boardingPoint, 'Reckong Peo bus stand');
      expect(leg.operator, 'HRTC');
    });

    test('a bus time the timetable lacks is marked to check', () {
      final day = TripPlannerService.verifyLegs(
        dayWithLeg(
          const TripLeg(
            mode: TripLegMode.bus,
            from: 'Reckong Peo',
            to: 'Sangla',
            departs: '11:11',
            durationMinutes: 120,
          ),
        ),
        index,
      );
      final leg = day.stops.last.legFromPrevious!;
      expect(leg.approximate, isTrue);
      expect(leg.summary, contains('check time locally'));
    });

    test('cabs pass through untouched', () {
      const cab = TripLeg(mode: TripLegMode.cab, durationMinutes: 40);
      final day = TripPlannerService.verifyLegs(dayWithLeg(cab), index);
      expect(day.stops.last.legFromPrevious!.approximate, isFalse);
    });
  });

  test('bookingLinksFor adds HRTC for Himachal trips only', () {
    final plan = _plan('Kalpa', const []);
    expect(
      bookingLinksFor(plan, himachal: true).map((l) => l.label),
      contains('HRTC buses'),
    );
    expect(
      bookingLinksFor(plan).map((l) => l.label),
      isNot(contains('HRTC buses')),
    );
  });
}
