import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';

void main() {
  final raw = File('assets/data/route_modes.json').readAsStringSync();
  final catalog = parseRouteModes(raw);
  final day = DateTime(2026, 12, 26);

  test('Chandigarh → Varanasi: the Begampura from Ambala Cantt, 46 km away', () {
    final stations = nearbyStations(catalog, 'Chandigarh', 'Varanasi', day: day);
    final ambala = stations.firstWhere((s) => s.hub.id == 'UMB');
    expect(ambala.access.roadKm, 46);
    expect(ambala.access.roadMinutes, 60);
    final begampura = ambala.departures.single;
    expect(begampura.route.name, '12238 Begampura Express');
    expect(begampura.route.departs, '21:03');
    expect(begampura.arrives!.id, 'BSB');
    expect(begampura.totalMinutes, 927);
    expect(ambala.hub.facilities, isNotEmpty);
    expect(ambala.hub.facilitiesSource, isNotNull);
  });

  test('Chandigarh → Dharamshala: Jammu Mail and Malwa Express from Ambala', () {
    final stations = nearbyStations(catalog, 'chandigarh', 'dharamshala', day: day);
    final ambala = stations.firstWhere((s) => s.hub.id == 'UMB');
    expect(ambala.departures.map((d) => d.route.name), [
      '20433 Jammu Mail',
      '12919 Malwa Express',
    ]);
    expect(ambala.departures.first.arrives!.name, 'Pathankot Cantt station');
  });

  test('stations in town come first, then by distance', () {
    final stations = nearbyStations(catalog, 'Chandigarh', 'Shimla', day: day);
    final km = stations.map((s) => s.access.roadKm).toList();
    expect(km, [...km]..sort());
    // Chandigarh station has the Shatabdi to Kalka, then the toy train.
    final cdg = stations.firstWhere((s) => s.hub.id == 'CDG');
    final change = cdg.departures.firstWhere((d) => d.via != null);
    expect(change.via!.id, 'KLK');
    expect(change.then!.name, contains('toy train'));
    // 11:07 → Kalka 11:40, then the 5:45 AM toy train the next morning.
    expect(change.totalMinutes, greaterThan(18 * 60));
  });

  test('a combined journey through Ambala is offered too', () {
    final modes = availableModes(catalog, 'chandigarh', 'varanasi', day: day)!;
    final viaAmbala = modes.options.where(
      (o) => o.legs.any((l) => l.name == '12238 Begampura Express'),
    );
    expect(viaAmbala, isNotEmpty);
    expect(viaAmbala.first.legs.first.to, 'Ambala Cantt station');
  });

  test('unknown places or the same place: nothing', () {
    expect(nearbyStations(catalog, 'Nowhere', 'Varanasi'), isEmpty);
    expect(nearbyStations(catalog, 'Varanasi', 'Varanasi'), isEmpty);
  });

  test('every Ambala and Pathankot Cantt train names its sources', () {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    for (final r in json['routes'] as List<dynamic>) {
      final route = r as Map<String, dynamic>;
      if (route['from'] == 'UMB' || route['to'] == 'PTKC') {
        expect(route['source'], isNotNull, reason: route['id'] as String);
        expect(route['departs'], isNotNull, reason: route['id'] as String);
      }
    }
  });

  test('12-hour clock', () {
    expect(formatClock12('21:03'), '9:03 PM');
    expect(formatClock12('00:10'), '12:10 AM');
    expect(formatClock12('12:00'), '12:00 PM');
  });
}
