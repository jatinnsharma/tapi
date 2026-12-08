import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

TransitIndex _bundled() {
  final raw = File(TransitRepository.assetPath).readAsStringSync();
  return TransitIndex.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

void main() {
  late TransitIndex index;
  setUp(() => index = _bundled());

  group('bundled timetable', () {
    test('every service loads and calls only at known stops', () {
      final raw = jsonDecode(
        File(TransitRepository.assetPath).readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(index.services.length, (raw['services'] as List).length);
      for (final s in index.services) {
        expect(s.departures.isNotEmpty || s.frequency != null, isTrue,
            reason: '${s.id} never runs');
        for (var i = 1; i < s.calls.length; i++) {
          expect(s.calls[i].at, greaterThan(s.calls[i - 1].at),
              reason: '${s.id} goes back in time');
        }
      }
    });

    test('a service naming an unknown stop is left out', () {
      final broken = TransitIndex.fromJson({
        'stops': [
          {'id': 'a', 'name': 'A', 'latitude': 30.0, 'longitude': 76.0},
        ],
        'services': [
          {
            'id': 'x',
            'operator': 'HRTC',
            'calls': [
              {'stop': 'a', 'at': 0},
              {'stop': 'nowhere', 'at': 60},
            ],
            'departures': ['09:00'],
          },
        ],
      });
      expect(broken.services, isEmpty);
    });
  });

  group('matchStop', () {
    test('finds stops by name, alias and inside longer names', () {
      expect(index.matchStop('Recong Peo')?.id, 'reckong-peo');
      expect(index.matchStop('Chandigarh, Punjab')?.id, 'chandigarh-isbt-43');
      expect(index.matchStop('ISBT Sector 43')?.id, 'chandigarh-isbt-43');
      expect(index.matchStop('Kinnaur (Kalpa & Chitkul)')?.id, 'kalpa');
      expect(index.matchStop('Chhitkul')?.id, 'chitkul');
    });

    test('returns null for places it has no buses for', () {
      expect(index.matchStop('Varanasi'), isNull);
      expect(index.matchStop(''), isNull);
      expect(index.matchStop(null), isNull);
    });

    test('nearestStop respects the distance limit', () {
      expect(
        index.nearestStop(const LatLng(31.54, 78.255))?.id,
        'kalpa',
      );
      expect(index.nearestStop(const LatLng(25.3176, 82.9739)), isNull);
    });
  });

  group('trips', () {
    test('the 5:50 PM Himmani from Sector 43 reaches Peo at 6:35 AM', () {
      final himmani = index
          .trips('chandigarh-isbt-43', 'reckong-peo')
          .singleWhere((t) => t.service.id == 'hrtc-chd-peo-himmani-1750');
      expect(formatClock(himmani.departs), '5:50 PM');
      expect(formatClock(himmani.arrives), '6:35 AM (+1)');
      expect(himmani.fareInr, 953);
      expect(himmani.boardingPoint, 'ISBT Sector 43 (HRTC counters)');
    });

    test('a ride on part of a route has no fare and boards at the stop', () {
      final sangla = index
          .trips('reckong-peo', 'sangla')
          .firstWhere((t) => t.service.id == 'hrtc-peo-chitkul-0930');
      expect(sangla.durationMinutes, 150);
      expect(sangla.fareInr, isNull);
      final fromSangla = index
          .trips('sangla', 'chitkul')
          .firstWhere((t) => t.service.id == 'hrtc-peo-chitkul-0930');
      expect(fromSangla.boardingPoint, 'Sangla');
      expect(formatClock(fromSangla.departs), '12:00 PM');
    });

    test('the last shuttle up to Kalpa is the 6 PM run', () {
      final last = index.lastTrip('reckong-peo', 'kalpa')!;
      expect(last.isShuttle, isTrue);
      expect(formatClock(last.departs), '6:00 PM');
    });
  });

  group('journeys', () {
    test('Chandigarh to Kalpa: overnight bus, then the morning shuttle', () {
      final options = index.journeys('chandigarh-isbt-43', 'kalpa');
      final himmani = options.firstWhere(
        (j) => j.first.service.id == 'hrtc-chd-peo-himmani-1750',
      );
      expect(himmani.changes, 1);
      expect(himmani.last.to.id, 'kalpa');
      expect(formatClock(himmani.last.departs), '7:00 AM (+1)');
      expect(formatClock(himmani.arrives), '7:30 AM (+1)');
      // Both overnight HRTC buses stay listed, though they arrive together.
      expect(
        options.map((j) => j.first.service.id),
        containsAll(['hrtc-chd-peo-himmani-1750', 'hrtc-chd-peo-ordinary-1800']),
      );
    });

    test('Chitkul to Kalpa needs two changes and leaves at 6:30 AM', () {
      final options = index.journeys('chitkul', 'kalpa');
      expect(options, hasLength(1));
      final j = options.single;
      expect(j.changes, 2);
      expect(j.trips.map((t) => t.to.id), ['sangla', 'reckong-peo', 'kalpa']);
      expect(formatClock(j.departs), '6:30 AM');
      expect(formatClock(j.arrives), '3:30 PM');
    });

    test('a long detour is dropped when a direct bus exists', () {
      final options = index.journeys('chandigarh-isbt-43', 'reckong-peo');
      expect(options.every((j) => j.changes == 0), isTrue);
      expect(options.length, 6);
    });

    test('the suggested way to Kalpa is the overnight Himmani', () {
      final best = index.recommended('chandigarh-isbt-43', 'kalpa')!;
      expect(best.first.service.id, 'hrtc-chd-peo-himmani-1750');
    });

    test('the same journey twice comes back the same', () {
      final a = index.journeys('kalpa', 'chitkul');
      final b = index.journeys('kalpa', 'chitkul');
      expect(b.length, a.length);
      b.clear(); // A copy: clearing it leaves the cache alone.
      expect(index.journeys('kalpa', 'chitkul').length, a.length);
    });
  });

  test('describeForPrompt lists times, stops and fare', () {
    final himmani = index.services.firstWhere(
      (s) => s.id == 'hrtc-chd-peo-himmani-1750',
    );
    final line = index.describeForPrompt(himmani);
    expect(line, contains('17:50'));
    expect(line, contains('Chandigarh ISBT Sector 43'));
    expect(line, contains('Reckong Peo +12h 45m'));
    expect(line, contains('₹953'));
  });
}
