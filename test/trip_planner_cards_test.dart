import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/places/data/place_catalog_repository.dart';
import 'package:real_world_exploration/features/places/domain/stop_grounding.dart';
import 'package:real_world_exploration/features/places/domain/verified_place.dart';
import 'package:real_world_exploration/features/planner/data/emergency_service.dart';
import 'package:real_world_exploration/features/planner/domain/before_you_go.dart';
import 'package:real_world_exploration/features/planner/domain/day_feasibility.dart';
import 'package:real_world_exploration/features/planner/domain/plan_quality.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/preferences/domain/preference_mapping.dart';
import 'package:real_world_exploration/features/preferences/domain/user_preferences.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

PlaceCatalog _catalog() => PlaceCatalog.fromJson(
  jsonDecode(File(PlaceCatalogRepository.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);

TransitIndex _index() => TransitIndex.fromJson(
  jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);

const _kalpa = LatLng(31.5390, 78.2548);
const _chitkul = LatLng(31.3517, 78.4374);
// In Kalpa, but over 400 m from every verified place.
const _kalpaCafe = LatLng(31.5350, 78.2500);
const _varanasi = LatLng(25.3176, 82.9739);

TripStop _stop(
  String id,
  LatLng at, {
  String? name,
  int minutes = 60,
  String? hours,
  String? placeId,
  int? fee,
  TripLeg? leg,
}) => TripStop(
  id: id,
  placeName: name ?? id,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: minutes,
  latitude: at.latitude,
  longitude: at.longitude,
  category: 'heritage',
  openingHours: hours,
  verifiedPlaceId: placeId,
  entryFeeInr: fee,
  legFromPrevious: leg,
);

TripDayPlan _day(List<TripStop> stops, {int n = 1, String? planB}) =>
    TripDayPlan(dayNumber: n, title: 'Day $n', stops: stops, planB: planB);

TripPlan _plan(
  List<TripDayPlan> days, {
  String destination = 'Kalpa',
  DateTime? start,
  String? from,
}) => TripPlan(
  id: 'p',
  title: destination,
  destination: destination,
  daysCount: days.length,
  startDate: start,
  createdAt: DateTime(2026, 12, 8),
  days: days,
  travelingFrom: from,
);

void main() {
  late PlaceCatalog catalog;
  late TransitIndex index;
  setUp(() {
    catalog = _catalog();
    index = _index();
  });

  group('Card 2: verified places', () {
    test('every place loads with a source', () {
      expect(catalog.places.length, greaterThanOrEqualTo(15));
      for (final p in catalog.places) {
        expect(p.source, isNotNull, reason: p.id);
        expect(index.stop(p.town), isNotNull, reason: '${p.id} town');
      }
    });

    test('matches the names the AI writes', () {
      expect(catalog.match('Kamru Fort, Sangla')?.id, 'sangla-kamru-fort');
      expect(catalog.match('Shree Bering Nag Ji Temple')?.id, 'sangla-bering-nag');
      expect(catalog.match('Mathi Temple Chitkul')?.id, 'chitkul-mathi-temple');
      expect(catalog.match('Suicide Point')?.id, 'kalpa-suicide-point');
      expect(catalog.match('Kalpa Monastery')?.id, 'kalpa-hu-bu-lan-kar');
    });

    test('a name far from the place, or unknown, is no match', () {
      expect(catalog.match('Kamru Fort', near: _varanasi), isNull);
      expect(catalog.match('Apple Cafe', near: const LatLng(31.3560, 78.4374)), isNull);
      // Unknown name right at a place: the place.
      expect(
        catalog.match('Old wooden temple', near: const LatLng(31.4225, 78.2615))?.id,
        'sangla-bering-nag',
      );
    });

    test('grounding takes the data and labels trust', () {
      final grounded = groundStop(
        _stop('a', _kalpa, name: 'Hu Bu Lan Kar monastery', minutes: 200, hours: 'Mo-Su 05:00-22:00'),
        catalog,
      );
      expect(grounded.placeName, 'Hu-Bu-Lan-Kar Monastery');
      expect(grounded.openingHours, 'Mo-Su 09:00-17:00');
      expect(grounded.durationMinutes, 60);
      expect(grounded.entryFeeInr, 0);
      expect(grounded.trust, StopTrust.approximate);
      expect(grounded.verifiedPlaceId, 'kalpa-hu-bu-lan-kar');

      final made = groundStop(_stop('b', _kalpaCafe, name: 'Sunset Cafe'), catalog);
      expect(made.trust, StopTrust.ai);
      // The same place with a map id is a real one, just not checked.
      final mapped = groundStop(
        _stop('d', _kalpaCafe, name: 'Sunset Cafe').copyWith(
          placeId: 'osm-node-1',
        ),
        catalog,
      );
      expect(mapped.trust, StopTrust.map);
      final elsewhere = groundStop(_stop('c', _varanasi, name: 'Assi Ghat'), catalog);
      expect(elsewhere.trust, isNull);
    });

    test('trust survives JSON', () {
      final stop = _stop('a', _kalpa).copyWith(trust: StopTrust.verified, entryFeeInr: 50);
      final back = TripStop.fromJson(stop.toJson());
      expect(back.trust, StopTrust.verified);
      expect(back.entryFeeInr, 50);
    });

    test('the prompt lists the places and the rule', () {
      final section = placesPromptSection(catalog.near(_kalpa, km: 10));
      expect(section, contains('Narayan-Nagini Temple'));
      expect(section, contains('hours Mo-Su 06:00-18:00'));
      expect(section, contains('use ONLY places from this list'));
      expect(placesPromptSection(const []), isEmpty);
    });
  });

  group('Card 1: feasibility', () {
    test('walking near, cab further, slower in the hills', () {
      expect(travelMinutes(_kalpa, _kalpa), 0);
      const near = LatLng(31.5430, 78.2548); // ~450 m
      expect(travelMinutes(_kalpa, near), lessThan(10));
      final plain = travelMinutes(_kalpa, const LatLng(31.5390, 78.3548));
      final hills = travelMinutes(_kalpa, const LatLng(31.5390, 78.3548), hills: true);
      expect(hills, greaterThan(plain));
    });

    test('a timed bus waits for its departure', () {
      final day = _day([
        _stop('a', _kalpa, minutes: 30),
        _stop(
          'b',
          _chitkul,
          leg: const TripLeg(mode: TripLegMode.bus, departs: '13:00', durationMinutes: 240),
        ),
      ]).withLegsAnchored();
      final s = scheduleDay(day);
      expect(s.stops[1].waitMinutes, 13 * 60 - (9 * 60 + 30 + stopBufferMinutes));
      expect(s.stops[1].arrive, 17 * 60);
    });

    test('too many hours for one day is flagged', () {
      final day = _day([
        for (var i = 0; i < 4; i++) _stop('s$i', _kalpa, minutes: 180),
      ]);
      final check = checkDay(day, const DayContext());
      expect(check.issues.map((i) => i.kind), contains(FeasibilityKind.tooLong));
    });

    test('a place closed on arrival is flagged', () {
      final day = _day([
        _stop('long', _kalpa, minutes: 480),
        _stop('m', _kalpa, name: 'Monastery', hours: 'Mo-Su 09:00-17:00'),
      ]);
      final check = checkDay(day, const DayContext());
      final closed = check.issues.where((i) => i.kind == FeasibilityKind.closed);
      expect(closed.single.stopId, 'm');
    });

    test('a big climb in one day and winter roads are flagged', () {
      final plan = _plan(
        [
          _day([
            _stop('c', _chitkul, name: 'Chitkul Village', placeId: 'chitkul-village'),
          ]).copyWith(sleepAt: 'Chitkul'),
        ],
        destination: 'Chitkul',
        start: DateTime(2026, 12, 14),
        from: 'Chandigarh',
      );
      final check = checkDay(
        plan.days.single,
        contextForDay(plan, 0, index: index, catalog: catalog),
      );
      final kinds = check.issues.map((i) => i.kind).toSet();
      expect(kinds, containsAll([FeasibilityKind.altitude, FeasibilityKind.season]));
    });

    test('reordering fixes a place that would be closed', () {
      final day = _day([
        _stop('long', _kalpa, minutes: 480),
        _stop('m', _kalpa, name: 'Monastery', hours: 'Mo-Su 09:00-17:00'),
      ]);
      final fix = autoFixDay(day, const DayContext());
      expect(fix.day.stops.first.id, 'm');
      expect(fix.movedOut, isEmpty);
      expect(fix.notes.single, contains('Reordered'));
      expect(checkDay(fix.day, const DayContext()).ok, isTrue);
    });

    test('a day that is too long gives up its least important stops', () {
      final day = _day([
        for (var i = 0; i < 4; i++) _stop('s$i', _kalpa, minutes: 240),
      ]);
      final fix = autoFixDay(day, const DayContext());
      expect(fix.day.stops, hasLength(2));
      expect(fix.movedOut, hasLength(2));
      expect(checkDay(fix.day, const DayContext()).ok, isTrue);
    });

    test('the plan finds a later day for moved stops', () {
      final plan = _plan([
        _day([for (var i = 0; i < 3; i++) _stop('a$i', _kalpa, minutes: 240)]),
        _day([_stop('b0', _kalpa, minutes: 60)], n: 2),
      ]);
      final fixed = autoFixPlan(plan);
      expect(fixed.days[0].stops, hasLength(2));
      expect(fixed.days[1].stops, hasLength(2));
      expect(fixed.days[1].dayTip, contains('from Day 1'));
    });

    test('running late moves what no longer fits', () {
      final day = _day([
        for (var i = 0; i < 3; i++) _stop('s$i', _kalpa, minutes: 160),
      ]);
      // Kalpa is in the hills: the day ends at dusk (towns run to 9 PM).
      const hills = DayContext(hills: true);
      final none = replanForDelay(day, hills, delayMinutes: 15);
      expect(none.drop, isEmpty);
      final late = replanForDelay(day, hills, delayMinutes: 120);
      expect(late.drop, hasLength(1));
      expect(late.keep, hasLength(2));
    });
  });

  group('Card 3: personalisation and budget', () {
    test('saved budget and walking reach the planner', () {
      const prefs = UserPreferences(budget: 'Luxury', walking: 'A little');
      expect(budgetFor(prefs), TripBudget.luxury);
      expect(walkingFor(prefs), WalkingLevel.little);
      expect(budgetFor(const UserPreferences()), isNull);
      expect(WalkingLevel.parse('lots').walkKm, 2.0);
      expect(WalkingLevel.parse(null), WalkingLevel.some);
    });

    test('walking is saved on the trip', () {
      final plan = _plan(const []).copyWith(walking: WalkingLevel.lots);
      expect(TripPlan.fromJson(plan.toJson()).walking, WalkingLevel.lots);
    });

    test('verified fees replace the entry estimate', () {
      final plan = _plan([
        _day([
          _stop('a', _kalpa, fee: 0),
          _stop('b', _kalpa, fee: 0),
        ]),
      ]);
      final line = estimateBudget(plan).lines.singleWhere(
        (l) => l.label.startsWith('Entry'),
      );
      expect(line.label, 'Entry fees & activities');
      expect(line.low, 0);
      expect(line.high, 0);
    });
  });

  group('Card 4: professional output', () {
    test('Before you go covers permits, cash, signal, roads and altitude', () {
      final plan = _plan(
        [
          _day([
            _stop('n', const LatLng(31.8810, 78.6280), name: 'Nako Lake', placeId: 'nako-lake'),
          ]).copyWith(sleepAt: 'Nako'),
        ],
        destination: 'Nako',
        start: DateTime(2026, 12, 20),
        from: 'Chandigarh',
      );
      final sections = {
        for (final s in beforeYouGo(plan, index: index, catalog: catalog))
          s.title: s.items.join(' '),
      };
      expect(sections['Permits & documents'], contains('Inner Line Permit'));
      expect(sections['Cash'], contains('Nako'));
      expect(sections['Phone signal'], contains('BSNL'));
      expect(sections['Roads & season'], contains('Nako Lake'));
      expect(sections['Altitude'], contains('3,'));
    });

    test('packing adds mountain gear above 2,500 m', () {
      final plan = _plan(const []);
      final high = packingListFor(plan, maxAltitudeM: 3450)
          .expand((s) => s.items)
          .toList();
      expect(high, contains('Woollen cap and gloves'));
      final low = packingListFor(plan).expand((s) => s.items).toList();
      expect(low, isNot(contains('Woollen cap and gloves')));
    });

    test('Plan B: the AI one first, else indoor places nearby', () {
      final plan = _plan([
        _day([_stop('s', _kalpa, name: 'Suicide Point', placeId: 'kalpa-suicide-point')]),
        _day([_stop('t', _kalpa)], n: 2, planB: 'Stay in and try the apple pie.'),
      ]);
      final generated = planBFor(plan, 0, index: index, catalog: catalog)!;
      expect(generated, contains('indoors'));
      expect(generated, contains('Narayan-Nagini Temple'));
      expect(planBFor(plan, 1, catalog: catalog), 'Stay in and try the apple pie.');
    });

    test('emergency: nearest of each kind, hospitals before clinics', () {
      const here = LatLng(31.54, 78.27);
      final places = parseEmergency([
        {'type': 'node', 'id': 1, 'lat': 31.541, 'lon': 78.27, 'tags': {'amenity': 'clinic', 'name': 'Village Clinic'}},
        {'type': 'node', 'id': 2, 'lat': 31.545, 'lon': 78.27, 'tags': {'amenity': 'hospital', 'name': 'Civil Hospital Reckong Peo', 'phone': '01786 222000'}},
        {'type': 'node', 'id': 3, 'lat': 31.6, 'lon': 78.27, 'tags': {'amenity': 'police'}},
        {'type': 'node', 'id': 4, 'lat': 31.54, 'lon': 78.28, 'tags': {'amenity': 'fuel', 'name': 'HP Petrol Pump'}},
      ], here);
      expect(places.map((p) => p.kind), ['hospital', 'police', 'fuel']);
      // The clinic is closer, but not 30% closer.
      expect(places.first.name, 'Village Clinic');
      expect(places[1].name, 'Police station');
    });
  });

  group('Card 5: quality metrics', () {
    test('legs in the timetable, failing days and invented places', () {
      final plan = _plan(
        [
          _day([
            _stop('a', _kalpa, name: 'Narayan-Nagini Temple', minutes: 60),
            _stop('b', _kalpaCafe, name: 'Sunset Cafe of Dreams', minutes: 60),
          ]),
        ],
        from: 'Chandigarh',
      ).copyWith(
        gettingThere: const [
          TripLeg(mode: TripLegMode.bus, from: 'Chandigarh', to: 'Reckong Peo', departs: '17:50', durationMinutes: 765),
          TripLeg(mode: TripLegMode.bus, from: 'Reckong Peo', to: 'Kalpa', departs: '11:11', durationMinutes: 30),
        ],
      );
      final q = measurePlan(plan, index: index, catalog: catalog);
      expect(q.timedLegs, 2);
      expect(q.verifiedLegs, 1);
      expect(q.legsVerifiedPct, 50);
      expect(q.coveredStops, 2);
      expect(q.invented, ['Sunset Cafe of Dreams']);
      expect(q.failingDays, 0);
    });

    test('a worse run than the baseline is a regression', () {
      const summary = QualitySummary([
        PlanQuality(
          destination: 'x',
          timedLegs: 4,
          verifiedLegs: 2,
          days: 3,
          failingDays: 2,
          coveredStops: 5,
          invented: ['a'],
        ),
      ]);
      expect(
        summary.regressionsAgainst({'legsVerifiedPct': 75, 'failingDays': 1, 'invented': 0}),
        hasLength(3),
      );
      expect(
        summary.regressionsAgainst({'legsVerifiedPct': 50, 'failingDays': 2, 'invented': 1}),
        isEmpty,
      );
      expect(summary.report(), contains('Legs verified: 50.0%'));
    });
  });
}
