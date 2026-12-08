import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';

TripStop _stop(String id, {TripLeg? leg}) => TripStop(
  id: id,
  placeName: 'Place $id',
  description: '',
  timeSlot: 'Morning',
  durationMinutes: 60,
  latitude: 31.54,
  longitude: 78.25,
  category: 'nature',
  legFromPrevious: leg,
);

void main() {
  group('clock helpers', () {
    test('parseClock reads 24 hour and AM/PM times', () {
      expect(parseClock('17:50'), 17 * 60 + 50);
      expect(parseClock('5:50 PM'), 17 * 60 + 50);
      expect(parseClock('5:50pm'), 17 * 60 + 50);
      expect(parseClock('12:15 AM'), 15);
      expect(parseClock('12:15 p.m.'), 12 * 60 + 15);
      expect(parseClock('09.30'), 9 * 60 + 30);
    });

    test('parseClock rejects nonsense', () {
      expect(parseClock(null), isNull);
      expect(parseClock('morning'), isNull);
      expect(parseClock('25:00'), isNull);
      expect(parseClock('13:00 PM'), isNull);
      expect(parseClock('10:75'), isNull);
    });

    test('formatClock marks later days', () {
      expect(formatClock(17 * 60 + 50), '5:50 PM');
      expect(formatClock(0), '12:00 AM');
      expect(formatClock(1440 + 6 * 60 + 35), '6:35 AM (+1)');
    });

    test('formatDuration', () {
      expect(formatDuration(30), '30 min');
      expect(formatDuration(240), '4h');
      expect(formatDuration(765), '12h 45m');
    });
  });

  group('TripLeg', () {
    test('summary shows times, operator, duration and fare', () {
      const leg = TripLeg(
        mode: TripLegMode.bus,
        departs: '17:50',
        durationMinutes: 765,
        operator: 'HRTC',
        serviceName: 'Himmani Deluxe',
        fareInr: 953,
      );
      expect(
        leg.summary,
        'Bus 5:50 PM → 6:35 AM (+1) · HRTC Himmani Deluxe · 12h 45m · ₹953',
      );
    });

    test('tryParse accepts the loose values an AI writes', () {
      final leg = TripLeg.tryParse({
        'mode': 'HRTC bus',
        'departs': '9:30 AM',
        'durationMinutes': '150',
        'operator': 'HRTC',
        'from': 'Reckong Peo',
        'to': 'Sangla',
      })!;
      expect(leg.mode, TripLegMode.bus);
      expect(leg.departs, '09:30');
      expect(leg.durationMinutes, 150);
      expect(leg.from, 'Reckong Peo');
      expect(TripLeg.tryParse({'mode': 'taxi'})!.mode, TripLegMode.cab);
      expect(TripLeg.tryParse({'mode': 'shared jeep'})!.mode, TripLegMode.sharedJeep);
      expect(TripLeg.tryParse('15 min walk'), isNull);
    });

    test('survives a JSON round trip', () {
      const leg = TripLeg(
        mode: TripLegMode.sharedJeep,
        from: 'Sangla',
        to: 'Chitkul',
        departs: '08:00',
        durationMinutes: 60,
        boardingPoint: 'Sangla bus stand',
        fareInr: 55,
        approximate: true,
        afterStopId: 'a',
      );
      final back = TripLeg.tryParse(leg.toJson())!;
      expect(back.toJson(), leg.toJson());
    });
  });

  group('trips with legs', () {
    test('a stop keeps its leg through JSON', () {
      final stop = _stop(
        'b',
        leg: const TripLeg(mode: TripLegMode.bus, departs: '09:30'),
      );
      final back = TripStop.fromJson(stop.toJson());
      expect(back.legFromPrevious?.departs, '09:30');
    });

    test('a plan keeps its journeys there and back', () {
      final plan = TripPlan(
        id: 't',
        title: 'Kalpa',
        destination: 'Kalpa',
        daysCount: 3,
        createdAt: DateTime(2026, 12, 8),
        days: const [],
        travelingFrom: 'Chandigarh',
        gettingThere: const [
          TripLeg(mode: TripLegMode.bus, from: 'Chandigarh', to: 'Reckong Peo'),
          TripLeg(mode: TripLegMode.sharedJeep, from: 'Reckong Peo', to: 'Kalpa'),
        ],
        returnJourney: const [
          TripLeg(mode: TripLegMode.bus, from: 'Kalpa', to: 'Chandigarh'),
        ],
      );
      final back = TripPlan.fromJson(plan.toJson());
      expect(back.gettingThere.map((l) => l.to), ['Reckong Peo', 'Kalpa']);
      expect(back.returnJourney.single.to, 'Chandigarh');
    });

    test('trips saved before legs existed still load', () {
      final plan = TripPlan.fromJson({
        'id': 'old',
        'destination': 'Shimla',
        'days': [
          {
            'dayNumber': 1,
            'stops': [
              {'id': 's1', 'placeName': 'Ridge', 'travelTimeFromPrevious': '10 min walk'},
            ],
          },
        ],
      });
      expect(plan.gettingThere, isEmpty);
      expect(plan.days.single.stops.single.legFromPrevious, isNull);
    });

    test('a leg is hidden once its stop no longer follows the same one', () {
      final day = TripDayPlan(
        dayNumber: 1,
        title: 'Day 1',
        stops: [
          _stop('a'),
          _stop('b', leg: const TripLeg(mode: TripLegMode.bus, departs: '09:30')),
        ],
      ).withLegsAnchored();
      expect(day.legInto(1)?.departs, '09:30');

      final reordered = day.copyWith(stops: day.stops.reversed.toList());
      expect(reordered.legInto(0), isNull);
      expect(reordered.legInto(1), isNull);
    });
  });
}
