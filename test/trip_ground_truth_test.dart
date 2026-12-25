import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/notifications/domain/trip_alerts.dart';
import 'package:real_world_exploration/features/planner/data/stays_service.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/day_transit_advice.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:real_world_exploration/features/transit/domain/transit_report.dart';
import 'package:real_world_exploration/features/transit/domain/travel_weather.dart';
import 'package:real_world_exploration/features/weather/domain/sun_times.dart';
import 'package:real_world_exploration/features/weather/domain/weather_model.dart';

TransitIndex _bundled() {
  final raw = File(TransitRepository.assetPath).readAsStringSync();
  return TransitIndex.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

const _kalpa = LatLng(31.5390, 78.2540);
const _chitkul = LatLng(31.3517, 78.4374);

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

const _himmani = TripLeg(
  mode: TripLegMode.bus,
  from: 'Chandigarh',
  to: 'Reckong Peo',
  departs: '17:50',
  durationMinutes: 765,
  operator: 'HRTC',
  serviceName: 'Himmani Deluxe',
  boardingPoint: 'ISBT Sector 43 (HRTC counters)',
  fareInr: 953,
);
const _shuttle = TripLeg(
  mode: TripLegMode.sharedJeep,
  from: 'Reckong Peo',
  to: 'Kalpa',
  departs: '07:00',
  durationMinutes: 30,
);
const _back = TripLeg(
  mode: TripLegMode.bus,
  from: 'Kalpa',
  to: 'Chandigarh',
  departs: '15:30',
  durationMinutes: 780,
  operator: 'HRTC',
);

TripPlan _kalpaTrip({List<TripDayPlan>? days}) => TripPlan(
  id: 'kalpa',
  title: 'Kalpa',
  destination: 'Kalpa',
  daysCount: 3,
  startDate: DateTime(2026, 12, 14),
  createdAt: DateTime(2026, 12, 8),
  travelingFrom: 'Chandigarh',
  travellers: 2,
  gettingThere: const [_himmani, _shuttle],
  returnJourney: const [_back],
  days:
      days ??
      [
        TripDayPlan(dayNumber: 1, title: 'Kalpa', stops: [_stop('k', _kalpa)]),
        TripDayPlan(dayNumber: 2, title: 'Chitkul', stops: [_stop('c', _chitkul)]),
        TripDayPlan(dayNumber: 3, title: 'Back', stops: [_stop('k2', _kalpa)]),
      ],
);

void main() {
  late TransitIndex index;
  setUp(() => index = _bundled());

  group('1. bus fares in the budget', () {
    test('known fares are added for everyone; the rest are listed', () {
      final estimate = estimateBudget(_kalpaTrip());
      final buses = estimate.lines.singleWhere(
        (l) => l.label == 'Buses there & back',
      );
      expect(buses.low, 953 * 2);
      expect(estimate.travelIncluded, isTrue);
      expect(estimate.unpricedLegs.map((l) => l.to), ['Kalpa', 'Chandigarh']);
    });

    test('a trip with no saved journey leaves travel out', () {
      final plan = _kalpaTrip().copyWith(gettingThere: const [], returnJourney: const []);
      final estimate = estimateBudget(plan);
      expect(estimate.travelIncluded, isFalse);
      expect(estimate.lines.map((l) => l.label), isNot(contains('Buses there & back')));
    });
  });

  group('2. bus alerts', () {
    test('an overnight bus there leaves the day before the trip', () {
      expect(
        departureDayFor(const [_himmani, _shuttle], DateTime(2026, 12, 14)),
        DateTime(2026, 12, 13),
      );
    });

    test('legs after an overnight bus fall on the next morning', () {
      final timed = scheduleLegs(const [_himmani, _shuttle], DateTime(2026, 12, 13));
      expect(timed[0].departs, DateTime(2026, 12, 13, 17, 50));
      expect(timed[1].departs, DateTime(2026, 12, 14, 7, 0));
    });

    test('one alert per bus, earlier for long ones', () {
      final alerts = tripAlertsFor(_kalpaTrip(), DateTime(2026, 12, 1));
      expect(alerts.map((a) => a.at), [
        DateTime(2026, 12, 13, 16, 20), // 90 min before the 5:50 PM Himmani
        DateTime(2026, 12, 14, 6, 30), // 30 min before the shuttle
        DateTime(2026, 12, 16, 14, 0), // 90 min before the bus back
      ]);
      expect(alerts.first.body, contains('ISBT Sector 43'));
      expect(alerts.map((a) => a.id).toSet().length, alerts.length);
    });

    test('past buses get no alert; no dates, no alerts', () {
      expect(tripAlertsFor(_kalpaTrip(), DateTime(2026, 12, 15)).length, 1);
      final undated = TripPlan.fromJson({
        ..._kalpaTrip().toJson(),
        'startDate': null,
      });
      expect(tripAlertsFor(undated, DateTime(2026, 12, 1)), isEmpty);
    });
  });

  group('3. where you sleep', () {
    test('sleepAt survives JSON and can be cleared', () {
      const day = TripDayPlan(dayNumber: 2, title: 'x', stops: [], sleepAt: 'Chitkul');
      expect(TripDayPlan.fromJson(day.toJson()).sleepAt, 'Chitkul');
      expect(day.copyWith(clearSleepAt: true).sleepAt, isNull);
      expect(day.copyWith(title: 'y').sleepAt, 'Chitkul');
    });

    test('a night in Chitkul makes the next day start there', () {
      final plan = _kalpaTrip();
      final withNight = plan.copyWith(
        days: [
          plan.days[0],
          plan.days[1].copyWith(sleepAt: 'Chitkul'),
          plan.days[2],
        ],
      );
      final day2 = dayBasesFor(withNight, 1, index);
      expect(day2.startFrom?.id, 'kalpa');
      expect(day2.sleepAt?.id, 'chitkul');
      // Staying in Chitkul: no "too late to get back" warning.
      final notes = transitNotesForDay(
        withNight.days[1],
        index,
        base: day2.sleepAt,
        startFrom: day2.startFrom,
      );
      expect(notes.any((n) => n.warning), isFalse);

      final day3 = dayBasesFor(withNight, 2, index);
      expect(day3.startFrom?.id, 'chitkul');
      expect(day3.sleepAt?.id, 'kalpa');
    });

    test('sleep options are the stops near the trip, nearest first', () {
      final options = sleepOptionsFor(_kalpaTrip(), index);
      expect(options.first.id, 'kalpa');
      expect(options.map((s) => s.id), containsAll(['sangla', 'chitkul']));
      expect(options.map((s) => s.id), isNot(contains('chandigarh-isbt-43')));
    });
  });

  group('4. stays from OpenStreetMap', () {
    test('parses, skips nameless and repeated, documented ones first', () {
      final stays = parseStays([
        {'type': 'node', 'id': 1, 'lat': 31.54, 'lon': 78.25, 'tags': {'tourism': 'hotel', 'name': 'Hotel Kinner Villa'}},
        {'type': 'way', 'id': 2, 'center': {'lat': 31.54, 'lon': 78.26}, 'tags': {'tourism': 'guest_house', 'name': 'Apple Homestay', 'phone': '+91 98160 00000'}},
        {'type': 'node', 'id': 3, 'lat': 31.54, 'lon': 78.25, 'tags': {'tourism': 'hotel'}},
        {'type': 'node', 'id': 4, 'lat': 31.54, 'lon': 78.25, 'tags': {'tourism': 'hotel', 'name': 'hotel kinner villa'}},
      ]);
      expect(stays.map((s) => s.name), ['Apple Homestay', 'Hotel Kinner Villa']);
      expect(stays.first.kind, 'Homestay');
      expect(stays.first.id, 'way/2');
      expect(stays.last.kind, 'Hotel');
    });
  });

  group('5. taxi estimates', () {
    test('road distance follows the bus roads', () {
      // Kalpa–Peo 7, Peo–Karcham 24, Karcham–Chitkul 42 (OpenStreetMap).
      expect(index.roadKm('kalpa', 'chitkul'), 73);
      expect(index.roadKm('kalpa', 'kalpa'), 0);
    });

    test('estimate from the per-km rates, with a minimum', () {
      final t = index.taxiEstimate('kalpa', 'chitkul')!;
      expect(t.km, 73);
      expect(t.low, 2200);
      expect(t.high, 3300);
      expect(index.taxiEstimate('reckong-peo', 'kalpa')!.low, 250);
    });

    test('a day that needs a taxi says roughly what it costs', () {
      final notes = transitNotesForDay(
        TripDayPlan(dayNumber: 2, title: 'x', stops: [_stop('c', _chitkul)]),
        index,
        base: index.stop('kalpa'),
      );
      expect(notes.last.text, contains('₹2,200–₹3,300'));
    });
  });

  group('6. weather on bus days', () {
    test('snow on the day the bus there leaves is flagged', () {
      final warnings = travelWeatherWarnings(_kalpaTrip(), [
        DailyForecast(date: DateTime(2026, 12, 13), weatherCode: 75, maxTemp: 2, minTemp: -6),
        DailyForecast(date: DateTime(2026, 12, 15), weatherCode: 75, maxTemp: 2, minTemp: -6),
        DailyForecast(date: DateTime(2026, 12, 16), weatherCode: 1, maxTemp: 8, minTemp: -2),
      ]);
      expect(warnings, hasLength(1)); // The 15th has no bus; the 16th is clear.
      expect(warnings.single.snow, isTrue);
      expect(warnings.single.message, contains('Chandigarh → Reckong Peo'));
    });
  });

  group('7. cash and signal', () {
    test('stops carry their tips', () {
      final chitkul = index.stop('chitkul')!;
      expect(chitkul.tips.any((t) => t.isCash), isTrue);
      expect(chitkul.tips.map((t) => t.text).join(' '), contains('BSNL'));
    });

    test('the trip lists every town once, in order', () {
      final towns = tripTowns(_kalpaTrip(), index).map((s) => s.id).toList();
      expect(towns.first, 'chandigarh-isbt-43');
      expect(towns, containsAllInOrder(['reckong-peo', 'kalpa', 'chitkul']));
      expect(towns.toSet().length, towns.length);
    });
  });

  group('9. sunrise and sunset', () {
    test('matches known times in Delhi', () {
      final june = sunTimesFor(DateTime(2026, 6, 21), 28.6139, 77.2090)!;
      expect(june.sunrise.hour, 5);
      expect(june.sunrise.minute, inInclusiveRange(21, 25));
      expect(june.sunset.hour, 19);
      expect(june.sunset.minute, inInclusiveRange(20, 24));
    });

    test('Kalpa in December, with golden hour an hour before sunset', () {
      final sun = sunTimesFor(DateTime(2026, 12, 13), 31.539, 78.254)!;
      expect(sun.sunrise.hour, 7);
      expect(sun.sunset.hour, 17);
      expect(sun.eveningGoldenStart, sun.sunset.subtract(const Duration(hours: 1)));
    });

    test('no sunrise in the polar night', () {
      expect(sunTimesFor(DateTime(2026, 12, 21), 80, 0), isNull);
    });
  });

  group('10. more regions', () {
    test('Chandigarh to Manali has the morning Volvo', () {
      final volvo = index
          .trips('chandigarh-isbt-43', 'manali')
          .firstWhere((t) => t.service.id == 'hrtc-chd-manali-502');
      expect(formatClock(volvo.departs), '3:40 AM');
      expect(volvo.fareInr, 1121);
    });

    test('the Manali–Kaza bus runs only while the pass is open', () {
      expect(index.forMonth(7).trips('manali', 'kaza'), isNotEmpty);
      expect(index.forMonth(12).trips('manali', 'kaza'), isEmpty);
      // Kinnaur's buses run all year.
      expect(index.forMonth(12).trips('reckong-peo', 'kalpa'), isNotEmpty);
    });

    test('Dharamshala is reachable from Sector 43', () {
      expect(index.journeys('chandigarh-isbt-43', 'dharamshala'), isNotEmpty);
      expect(index.matchStop('McLeod Ganj')?.id, 'dharamshala');
    });
  });

  group('11. traveller reports', () {
    TransitReport r(String date, TransitReportStatus s, String uid, {String? actual}) =>
        TransitReport(
          serviceId: 'hrtc-peo-chitkul-0930',
          stopId: 'reckong-peo',
          date: date,
          scheduled: '09:30',
          status: s,
          uid: uid,
          actual: actual,
        );
    final today = DateTime(2026, 12, 14);

    test('the newest day and the most common report win', () {
      expect(
        summarizeReports([
          r('2026-12-14', TransitReportStatus.ran, 'a'),
          r('2026-12-14', TransitReportStatus.ran, 'b'),
          r('2026-12-13', TransitReportStatus.cancelled, 'c'),
        ], today: today),
        'Ran today (2 travellers)',
      );
    });

    test('a late bus shows when it left', () {
      expect(
        summarizeReports([
          r('2026-12-13', TransitReportStatus.late, 'a', actual: '10:05'),
        ], today: today),
        'Left at 10:05 AM yesterday (1 traveller)',
      );
      expect(summarizeReports(const [], today: today), isNull);
    });

    test('one document per traveller per bus per day, and a map round trip', () {
      final report = r('2026-12-14', TransitReportStatus.ran, 'uid123');
      expect(report.docId, 'hrtc-peo-chitkul-0930_reckong-peo_0930_2026-12-14_uid123');
      final back = TransitReport.fromMap(report.toMap())!;
      expect(back.status, TransitReportStatus.ran);
      expect(TransitReport.fromMap({'status': 'nope'}), isNull);
    });
  });
}
