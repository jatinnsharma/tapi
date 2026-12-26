import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/planner/domain/meet_up.dart';
import 'package:real_world_exploration/features/transit/domain/flights.dart';
import 'package:real_world_exploration/features/transit/domain/travel_areas.dart';
import 'package:real_world_exploration/features/transit/domain/ways_there.dart';

Map<String, dynamic> _asset(String name) =>
    jsonDecode(File('assets/data/$name').readAsStringSync())
        as Map<String, dynamic>;

const _places = {
  'Leh': LatLng(34.1526, 77.5771),
  'Kargil': LatLng(34.557, 76.126),
  'Nubra': LatLng(34.6863, 77.5673),
  'Padum': LatLng(33.4680, 76.8840),
  'Srinagar': LatLng(34.0837, 74.7973),
  'Sonamarg': LatLng(34.3040, 75.2930),
  'Jammu': LatLng(32.7266, 74.8570),
  'Poonch': LatLng(33.7700, 74.0900),
  'Kishtwar': LatLng(33.3116, 75.7662),
  'Keylong': LatLng(32.5710, 77.0320),
  'Killar': LatLng(33.0830, 76.3900),
  'Manali': LatLng(32.2432, 77.1892),
  'Kaza': LatLng(32.2276, 78.0710),
  'Chandigarh': LatLng(30.7333, 76.7794),
  'Delhi': LatLng(28.6139, 77.2090),
  'Mumbai': LatLng(19.0760, 72.8777),
  'Bengaluru': LatLng(12.9716, 77.5946),
  'Kochi': LatLng(9.9312, 76.2673),
  'Munnar': LatLng(10.0889, 77.0595),
  'Goa': LatLng(15.4909, 73.8278),
  'Alibaug': LatLng(18.6414, 72.8722),
  'Port Blair': LatLng(11.6234, 92.7265),
  'Agatti': LatLng(10.8570, 72.1930),
  'Kedarnath': LatLng(30.7352, 79.0669),
  'Jaipur': LatLng(26.9124, 75.7873),
  'Kohima': LatLng(25.6751, 94.1086),
};

LatLng _at(String name) => _places[name]!;

void main() {
  final areas = TravelAreas.fromJson(_asset('travel_areas.json'));
  final flights = FlightNetwork.fromJson(_asset('flight_network.json'));

  WaysThere ways(String from, String to, DateTime day, {String? state}) =>
      waysThere(
        areas,
        flights,
        _at(from),
        _at(to),
        day,
        toName: to,
        toState: state,
      );

  group('Areas', () {
    test('towns fall in the right area', () {
      String? area(String p) => areas.at(_at(p))?.id;
      expect(area('Leh'), 'ladakh');
      expect(area('Kargil'), 'ladakh');
      expect(area('Nubra'), 'ladakh');
      expect(area('Padum'), 'zanskar');
      expect(area('Keylong'), 'lahaul');
      expect(area('Killar'), 'pangi');
      expect(area('Kaza'), 'spiti');
      expect(area('Srinagar'), 'kashmir');
      expect(area('Port Blair'), 'andaman');
      expect(area('Agatti'), 'lakshadweep');
      for (final p in [
        'Manali',
        'Jammu',
        'Kishtwar',
        'Poonch',
        'Delhi',
        'Kochi',
      ]) {
        expect(area(p), isNull, reason: p);
      }
      // Zanskar is part of Ladakh.
      expect(areas.allAt(_at('Padum')).map((a) => a.id), ['zanskar', 'ladakh']);
    });

    test(
      'every month is 1-12, never both shut and maybe, and has a source',
      () {
        for (final a in areas.areas) {
          for (final g in a.gates) {
            expect(
              {
                ...g.shut,
                ...g.maybe,
                ...g.slow,
              }.every((m) => m >= 1 && m <= 12),
              isTrue,
            );
            expect(g.shut.intersection(g.maybe), isEmpty, reason: g.name);
            expect(g.shut.intersection(g.slow), isEmpty, reason: g.name);
            if (g.shut.isNotEmpty || g.maybe.isNotEmpty || g.slow.isNotEmpty) {
              expect(g.source, startsWith('https://'), reason: g.name);
            }
          }
        }
      },
    );
  });

  group('Ladakh in winter', () {
    test('no bus and no road to count on in December; fly instead', () {
      final w = ways('Chandigarh', 'Leh', DateTime(2026, 12, 29));
      expect(w.busesRun, isFalse);
      expect(w.road.buses, WayState.shut);
      expect(w.road.usable, isFalse);
      expect(w.road.notes.join(' '), contains('Manali–Leh road: usually shut'));
      expect(
        w.road.notes.join(' '),
        contains('Zojila): reported on 23 December 2026: shut by snow'),
      );
      expect(w.flyFirst, isTrue);
      expect(w.restDays, 2);
      expect(w.spareDay, contains('spare day'));
    });

    test('Chandigarh flies direct on Tuesday, not on Wednesday', () {
      final tue = ways(
        'Chandigarh',
        'Leh',
        DateTime(2026, 12, 29),
      ).flights.first;
      expect(tue.route, 'Chandigarh → Leh');
      expect(tue.dayText(DateTime(2026, 12, 29)), contains('IndiGo 11:45'));
      expect(tue.dayText(DateTime(2026, 12, 29)), contains('Air India 10:20'));

      final wed = DateTime(2026, 12, 30);
      final onWed = ways('Chandigarh', 'Leh', wed).flights;
      expect(onWed.first.fliesOn(wed), isNot(isFalse));
      expect(onWed.first.route, isNot('Chandigarh → Leh'));
      final direct = onWed.where((f) => f.route == 'Chandigarh → Leh');
      for (final f in direct) {
        expect(f.dayText(wed), contains('only on Tue, Thu, Sat, not on Wed'));
      }
    });

    test('Kargil is reached through Leh, not by the shut Srinagar road', () {
      final w = ways('Srinagar', 'Kargil', DateTime(2027, 1, 12));
      expect(w.road.cutOff, isTrue);
      expect(w.flights.first.to.id, 'IXL');
    });

    test('in July the road and the bus are open', () {
      final w = ways('Chandigarh', 'Leh', DateTime(2027, 7, 6));
      expect(w.road.state, WayState.open);
      expect(w.busesRun, isTrue);
      expect(w.road.notes, isEmpty);
    });

    test('inside Ladakh nothing is cut off', () {
      expect(ways('Leh', 'Nubra', DateTime(2027, 1, 5)).road.usable, isTrue);
    });

    test('an old report does not shut the road next December', () {
      final w = ways('Srinagar', 'Leh', DateTime(2027, 12, 20));
      expect(w.road.state, WayState.maybe);
      expect(w.road.notes.join(' '), contains('check first'));
    });
  });

  group('Elsewhere in India', () {
    test('Spiti stays open through Kinnaur when the Manali side is shut', () {
      final w = ways('Chandigarh', 'Kaza', DateTime(2027, 1, 10));
      expect(w.road.state, WayState.slow);
      expect(w.busesRun, isTrue);
      expect(w.road.notes.join(' '), contains('go through Shimla and Kinnaur'));
    });

    test('islands never have a road, bus or train', () {
      for (final to in ['Port Blair', 'Agatti']) {
        final w = ways('Kochi', to, DateTime(2027, 5, 4));
        expect(w.road.state, WayState.none, reason: to);
        expect(w.busesRun, isFalse);
        expect(w.flights, isNotEmpty, reason: to);
        expect(w.road.other.join(), contains('Ship from'));
      }
    });

    test('the Mughal Road matters from Poonch, not from Delhi', () {
      final jan = DateTime(2027, 1, 10);
      expect(
        ways('Poonch', 'Srinagar', jan).road.notes.join(),
        contains('Mughal'),
      );
      expect(
        ways('Delhi', 'Srinagar', jan).road.notes.join(),
        isNot(contains('Mughal')),
      );
    });

    test('the Alibaug ferry stops for the monsoon; the road stays open', () {
      final w = ways('Mumbai', 'Alibaug', DateTime(2027, 7, 10));
      expect(w.road.usable, isTrue);
      expect(w.road.notes.join(), contains('Ferry from the Gateway of India'));
      expect(
        areas.ferryShut(_at('Mumbai'), _at('Alibaug'), DateTime(2027, 7, 10)),
        isTrue,
      );
      expect(
        areas.ferryShut(_at('Mumbai'), _at('Alibaug'), DateTime(2027, 1, 10)),
        isFalse,
      );
    });

    test('Kedarnath is shut in January and open in June', () {
      expect(
        ways('Delhi', 'Kedarnath', DateTime(2027, 1, 5)).closed,
        hasLength(1),
      );
      expect(ways('Delhi', 'Kedarnath', DateTime(2027, 6, 15)).closed, isEmpty);
    });

    test('Munnar from Bengaluru: Kochi or nearer, with nothing shut', () {
      final w = ways('Bengaluru', 'Munnar', DateTime(2027, 1, 5));
      expect(w.road.state, WayState.open);
      expect(w.hasNews, isFalse);
      expect(w.flights.map((f) => f.to.city), contains('Kochi'));
    });

    test('Nagaland needs a permit', () {
      final w = ways(
        'Delhi',
        'Kohima',
        DateTime(2027, 1, 5),
        state: 'Nagaland',
      );
      expect(w.permits.single, contains('Inner Line Permit for Nagaland'));
    });

    test('a short trip on open roads offers no flight', () {
      expect(ways('Delhi', 'Jaipur', DateTime(2027, 1, 5)).flights, isNotEmpty);
      expect(ways('Mumbai', 'Alibaug', DateTime(2027, 1, 5)).flights, isEmpty);
    });
  });

  group('Flight table', () {
    test('every route joins two airports in India', () {
      expect(flights.links.length, greaterThan(500));
      for (final l in flights.links) {
        expect(flights.airports[l.a], isNotNull);
        expect(flights.airports[l.b], isNotNull);
        expect(l.airlines, isNotEmpty);
      }
      for (final a in flights.airports.values) {
        expect(a.at.latitude, inInclusiveRange(6, 36), reason: a.id);
        expect(a.at.longitude, inInclusiveRange(68, 98), reason: a.id);
      }
    });

    test('finds an airport by its city', () {
      expect(flights.named('Leh')?.id, 'IXL');
      expect(flights.named('mumbai, Maharashtra')?.id, 'BOM');
      expect(flights.named('Kasol'), isNull);
    });
  });

  group('Meeting up', () {
    const names = ['Chandigarh', 'Mumbai'];
    final starters = [
      for (final n in names)
        TripStarter(
          city: n,
          latitude: _at(n).latitude,
          longitude: _at(n).longitude,
        ),
    ];
    MeetPlace place(String n) => MeetPlace(
      name: n,
      latitude: _at(n).latitude,
      longitude: _at(n).longitude,
    );
    List<MeetChoice> meet(String to, DateTime day) => suggestMeetPlaces(
      starters,
      place(to),
      day,
      areas: areas,
      flights: flights,
    );

    test('with no date, flights on some weekdays count', () {
      // Friday 25 December: the direct flight goes on other days.
      final c = suggestMeetPlaces(
        starters,
        place('Leh'),
        DateTime(2026, 12, 25),
        areas: areas,
        flights: flights,
        anyDay: true,
      ).firstWhere((m) => m.place.name == 'Chandigarh');
      expect(c.onward.flight!.direct, isTrue);
      expect(
        c.onward.flight!.dayText(c.onward.day),
        'Flies on Tue, Thu, Sat: pick one of those days.',
      );
    });

    test('the way back says its days, not every day', () {
      final back = waysThere(
        areas,
        flights,
        _at('Leh'),
        _at('Chandigarh'),
        DateTime(2027, 1, 2),
      );
      expect(back.flight!.route, 'Leh → Chandigarh');
      expect(
        back.flight!.dayText(back.day),
        'Flies on Sat in the last schedule checked.',
      );
    });

    test('a change on one ticket comes before one on two', () {
      final w = waysThere(
        areas,
        flights,
        _at('Chandigarh'),
        _at('Leh'),
        DateTime(2026, 12, 30),
      );
      final change = w.flights.firstWhere((f) => !f.direct);
      expect(change.route, 'Chandigarh → Delhi → Leh');
      expect(change.stops(w.day), 'Change in Delhi: Air India');
    });

    test('nobody goes further to meet than the whole way there', () {
      final names = [
        for (final m in meet('Manali', DateTime(2027, 1, 14))) m.place.name,
      ];
      expect(names, containsAll(['Manali', 'Chandigarh']));
      expect(names, isNot(contains('Jaipur')));
    });

    test('Chandigarh + Mumbai to Leh: Chandigarh on a Tuesday', () {
      final c = meet('Leh', DateTime(2026, 12, 29));
      final names = c.map((m) => m.place.name).toList();
      expect(c.length, inInclusiveRange(2, 3));
      expect(names, contains('Chandigarh'));
      expect(names, contains('Leh'));
      final chd = c.firstWhere((m) => m.place.name == 'Chandigarh');
      expect(chd.starters.first.alreadyThere, isTrue);
      expect(chd.starters.last.text, startsWith('Fly Mumbai'));
      expect(chd.onwardText, startsWith('Fly Chandigarh → Leh'));
    });

    test('on a Wednesday Delhi comes before Chandigarh', () {
      final c = meet('Leh', DateTime(2026, 12, 30));
      final names = c.map((m) => m.place.name).toList();
      expect(names, contains('Delhi'));
      if (names.contains('Chandigarh')) {
        expect(names.indexOf('Delhi'), lessThan(names.indexOf('Chandigarh')));
      }
    });

    test('every suggestion can be reached by everyone', () {
      for (final to in ['Leh', 'Goa', 'Manali', 'Munnar', 'Port Blair']) {
        for (final c in meet(to, DateTime(2027, 1, 14))) {
          expect(c.works, isTrue, reason: '$to via ${c.place.name}');
        }
      }
    });

    test('saves and reads back', () {
      final s = TripStarter.listFromJson(
        jsonDecode(jsonEncode([for (final s in starters) s.toJson()])),
      );
      expect(s.map((x) => x.city), names);
      expect(s.first.at, _at('Chandigarh'));
      expect(TripStarter.listFromJson(null), isEmpty);
      expect(MeetPlace.fromJson(place('Delhi').toJson())!.name, 'Delhi');
      expect(MeetPlace.fromJson(null), isNull);
    });
  });
}
