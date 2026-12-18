// Fixes from the planner audit (PLANNER_AUDIT.md): days that follow the
// journeys there and home, evenings in towns, sunset on India's clock and
// honest arrival wording.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/places/data/place_catalog_repository.dart';
import 'package:real_world_exploration/features/places/domain/stop_grounding.dart';
import 'package:real_world_exploration/features/places/domain/verified_place.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/day_feasibility.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/before_you_go.dart';
import 'package:real_world_exploration/features/planner/domain/travel_seasons.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

const _shimla = LatLng(31.1048, 77.1734);
const _kalpa = LatLng(31.5390, 78.2548);

/// Both bundled place files, as the app loads them.
PlaceCatalog _catalog() => PlaceCatalog([
  for (final path in PlaceCatalogRepository.assetPaths)
    ...PlaceCatalog.fromJson(
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
    ).places,
]);

TransitIndex _index() => TransitIndex.fromJson(
  jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);

TripStop _stop(String id, LatLng at, {int minutes = 60}) => TripStop(
  id: id,
  placeName: id,
  description: '',
  timeSlot: 'Morning',
  durationMinutes: minutes,
  latitude: at.latitude,
  longitude: at.longitude,
  category: 'heritage',
);

TripDayPlan _day(List<TripStop> stops, {int n = 1}) =>
    TripDayPlan(dayNumber: n, title: 'Day $n', stops: stops);

TripPlan _plan(
  List<TripDayPlan> days, {
  List<TripLeg> there = const [],
  List<TripLeg> back = const [],
}) => TripPlan(
  id: 'p',
  title: 'Shimla',
  destination: 'Shimla',
  daysCount: days.length,
  createdAt: DateTime(2026, 12, 8),
  days: days,
  gettingThere: there,
  returnJourney: back,
);

void main() {
  group('journeys there and home', () {
    test('an overnight bus and the shuttle up get in at 7:30 AM', () {
      const legs = [
        TripLeg(mode: TripLegMode.bus, departs: '17:50', durationMinutes: 765),
        TripLeg(
          mode: TripLegMode.sharedJeep,
          departs: '07:00',
          durationMinutes: 30,
        ),
      ];
      expect(journeyArrival(legs), 7 * 60 + 30);
      expect(journeyArrival(const []), isNull);
    });

    test('after a night on the road, Day 1 starts after breakfast', () {
      expect(dayStartAfterArrival(7 * 60 + 30), 9 * 60 + 30);
      expect(dayStartAfterArrival(10 * 60 + 17), 11 * 60 + 17);
      // A 2-hour morning train is not a night on the road.
      expect(
        dayStartAfterArrival(7 * 60 + 50, journeyMinutes: 110),
        8 * 60 + 50,
      );
      expect(dayEndBeforeDeparture(15 * 60 + 30), 14 * 60 + 30);
      // A bus at 12:10 AM leaves the night after the last day.
      expect(dayEndBeforeDeparture(10), 1440 + 10 - 60);
    });

    test('Day 1 starts after the bus gets in', () {
      final plan = _plan(
        [
          _day([_stop('mall', _shimla), _stop('jakhoo', _shimla)]),
          _day([_stop('kufri', _shimla)], n: 2),
        ],
        there: const [
          TripLeg(mode: TripLegMode.bus, departs: '06:12', durationMinutes: 245),
        ],
      );
      final ctx = contextForDay(plan, 0);
      expect(ctx.notBefore, 11 * 60 + 17);
      final check = checkDay(plan.days.first, ctx);
      expect(check.schedule.stops.first.arrive, greaterThanOrEqualTo(677));
      // Only Day 1.
      expect(contextForDay(plan, 1).notBefore, isNull);
    });

    test('the last day ends in time for the bus home', () {
      final plan = _plan(
        [
          _day([
            for (var i = 0; i < 3; i++) _stop('s$i', _shimla, minutes: 150),
          ]),
        ],
        back: const [
          TripLeg(mode: TripLegMode.bus, departs: '15:30', durationMinutes: 245),
        ],
      );
      final ctx = contextForDay(plan, 0);
      expect(ctx.endBy, 14 * 60 + 30);
      final check = checkDay(plan.days.single, ctx);
      expect(check.endOfDay, 14 * 60 + 30);
      final tooLong = check.issues.firstWhere(
        (i) => i.kind == FeasibilityKind.tooLong,
      );
      expect(tooLong.message, contains('journey home'));
      // The fix keeps what fits before the bus.
      final fix = autoFixDay(plan.days.single, ctx);
      expect(checkDay(fix.day, ctx).ok, isTrue);
      expect(fix.day.stops.length, lessThan(3));
    });

    test('arriving at dusk in the hills leaves no time on Day 1', () {
      final ctx = DayContext(
        hills: true,
        notBefore: dayStartAfterArrival(17 * 60 + 30),
      );
      final check = checkDay(_day([_stop('monastery', _kalpa)]), ctx);
      final issue = check.issues.single;
      expect(issue.kind, FeasibilityKind.tooLong);
      expect(issue.message, contains('after the journey'));
    });
  });

  group('when a day ends', () {
    // 9:00 + 240 + 15 + 240 + 15 + 120 minutes: about 7:30 PM.
    final evening = _day([
      _stop('fort', _shimla, minutes: 240),
      _stop('museum', _shimla, minutes: 240),
      _stop('aarti', _shimla, minutes: 120),
    ]);

    test('towns and cities have evenings, until 9 PM', () {
      final check = checkDay(evening, const DayContext());
      expect(check.endOfDay, cityEveningEnd);
      expect(check.ok, isTrue);
    });

    test('in the hills, back before dark', () {
      final check = checkDay(evening, const DayContext(hills: true));
      expect(
        check.issues.map((i) => i.kind),
        contains(FeasibilityKind.tooLong),
      );
    });

    test('sunset is on India\'s clock, whatever the phone\'s', () {
      final check = checkDay(
        _day([_stop('kalpa', _kalpa)]),
        DayContext(date: DateTime(2026, 12, 18), hills: true),
      );
      // Kalpa in December: sunset a little after 5 PM, plus half an hour.
      expect(check.endOfDay, inInclusiveRange(17 * 60, 18 * 60 + 30));
    });
  });

  group('arrival wording', () {
    final index = _index();

    test('an overnight bus that arrives in the morning', () {
      final j = index.recommended('chandigarh-isbt-43', 'kalpa');
      final tip = TripTransit(there: j).arrivalTip!;
      expect(tip, contains('overnight'));
    });

    test('a journey of a day or more is not called overnight', () {
      final j = index.forMonth(1).recommended('chandigarh-isbt-43', 'kaza');
      if (j == null || j.totalMinutes < 20 * 60) return;
      final tip = TripTransit(there: j).arrivalTip!;
      expect(tip, isNot(contains('overnight')));
      expect(tip, contains('Day 1 is for resting'));
    });
  });

  group('weekly closures and aarti times (places_india.json)', () {
    final catalog = _catalog();

    test('every place says where its facts come from', () {
      final raw =
          jsonDecode(
                File(PlaceCatalogRepository.indiaAssetPath).readAsStringSync(),
              )
              as Map<String, dynamic>;
      expect(raw['checkedOn'], isNotNull);
      for (final p in raw['places'] as List<dynamic>) {
        final place = p as Map<String, dynamic>;
        expect(place['source'], isNotEmpty, reason: '${place['id']}');
        expect(place['approximate'], isA<bool>(), reason: '${place['id']}');
      }
    });

    test('the Taj Mahal on a Friday is closed; Agra Fort is open', () {
      const taj = LatLng(27.1751, 78.0421);
      const fort = LatLng(27.1795, 78.0211);
      final day = groundDay(
        _day([
          TripStop(
            id: 'taj',
            placeName: 'Taj Mahal',
            description: '',
            timeSlot: 'Morning',
            durationMinutes: 120,
            latitude: taj.latitude,
            longitude: taj.longitude,
            category: 'heritage',
          ),
          TripStop(
            id: 'fort',
            placeName: 'Agra Fort',
            description: '',
            timeSlot: 'Afternoon',
            durationMinutes: 90,
            latitude: fort.latitude,
            longitude: fort.longitude,
            category: 'heritage',
          ),
        ]),
        catalog,
      );
      // 11 December 2026 is a Friday.
      final friday = checkDay(
        day,
        DayContext(date: DateTime(2026, 12, 11), catalog: catalog),
      );
      final closed = friday.issues
          .where((i) => i.kind == FeasibilityKind.closed)
          .toList();
      expect(closed, hasLength(1));
      expect(closed.single.stopId, 'taj');

      final thursday = checkDay(
        day,
        DayContext(date: DateTime(2026, 12, 10), catalog: catalog),
      );
      expect(
        thursday.issues.where((i) => i.kind == FeasibilityKind.closed),
        isEmpty,
      );
    });

    test('the Red Fort is open on Mondays too (ASI order, Feb 2026)', () {
      final hours = catalog.match('Lal Qila')?.openingHours;
      expect(hours, startsWith('Mo-Su'));
      expect(hours, isNot(contains('off')));
    });
  });

  group('budget follows the trip', () {
    test('hotel nights are one fewer than the days; a day trip has none', () {
      final three = estimateBudget(_plan([_day([]), _day([], n: 2), _day([], n: 3)]));
      expect(three.nights, 2);
      expect(
        three.lines.map((l) => l.label),
        contains(startsWith('Stay (')),
      );
      final dayTrip = estimateBudget(_plan([_day([])]));
      expect(dayTrip.nights, 0);
      expect(
        dayTrip.lines.map((l) => l.label),
        isNot(contains(startsWith('Stay'))),
      );
    });

    test('the traveller\'s own ₹ budget is compared', () {
      final base = _plan([_day([]), _day([], n: 2)]).copyWith(travellers: 2);
      final roomy = estimateBudget(base.copyWith(budgetPerPersonInr: 50000));
      expect(roomy.overTargetBy, 0);
      expect(roomy.targetNote, startsWith('Fits your budget of ₹50,000'));

      final tight = estimateBudget(base.copyWith(budgetPerPersonInr: 500));
      expect(tight.overTargetBy, greaterThan(0));
      expect(tight.targetNote, contains('over your ₹500'));

      expect(estimateBudget(base).targetNote, isNull);
      expect(
        TripPlan.fromJson(
          base.copyWith(budgetPerPersonInr: 8000, food: FoodPreference.jain).toJson(),
        ).food,
        FoodPreference.jain,
      );
    });
  });

  test('the AI is told the dates, arrival, people, ₹ and food', () {
    final lines = tripFactsForPrompt(
      PlannerInput(
        destination: 'Kalpa',
        daysCount: 4,
        startDate: DateTime(2026, 12, 18),
        travellers: 2,
        budgetPerPersonInr: 12000,
        food: FoodPreference.veg,
      ),
      there: const [
        TripLeg(mode: TripLegMode.bus, departs: '17:50', durationMinutes: 765),
        TripLeg(
          mode: TripLegMode.sharedJeep,
          departs: '07:00',
          durationMinutes: 30,
        ),
      ],
      back: const [
        TripLeg(mode: TripLegMode.bus, departs: '15:30', durationMinutes: 600),
      ],
    ).join('\n');
    expect(lines, contains('Day 1 is Fri 18 Dec 2026'));
    expect(lines, contains('Mon 21 Dec'));
    expect(lines, contains('December'));
    expect(lines, contains('7:30 AM'));
    expect(lines, contains('3:30 PM'));
    expect(lines, contains('People: 2'));
    expect(lines, contains('₹12,000 per person'));
    expect(lines, contains('vegetarian'));
    expect(
      tripFactsForPrompt(const PlannerInput(destination: 'Kalpa', daysCount: 2)),
      isEmpty,
    );
  });

  group('seasons, altitude and local advice', () {
    final alerts = parseTravelSeasons(
      File(travelSeasonsAsset).readAsStringSync(),
    );
    List<String> ids(LatLng at, DateTime start, int days) => [
      for (final a in seasonAlertsFor(alerts, at, start, days)) a.id,
    ];
    const delhi = LatLng(28.6139, 77.209);
    const jaipur = LatLng(26.9124, 75.7873);

    test('fog, monsoon roads, heat and holiday rushes by place and date', () {
      expect(ids(delhi, DateTime(2026, 12, 20), 2), contains('fog-north-plains'));
      expect(ids(delhi, DateTime(2027, 3, 10), 2), isEmpty);
      expect(ids(_shimla, DateTime(2027, 8, 13), 3), [
        'landslides-western-himalaya',
        'independence-day',
      ]);
      expect(ids(_shimla, DateTime(2026, 12, 20), 2), isNot(contains('fog-north-plains')));
      expect(ids(jaipur, DateTime(2027, 5, 14), 2), contains('heat-north-west'));
      // The year-end rush wraps past 1 January.
      expect(ids(_kalpa, DateTime(2026, 12, 31), 2), contains('year-end-hills'));
      expect(ids(_kalpa, DateTime(2027, 1, 1), 1), contains('year-end-hills'));
      expect(ids(_kalpa, DateTime(2027, 1, 10), 2), isEmpty);
      for (final a in alerts) {
        expect(a.source, isNotEmpty, reason: a.id);
      }
    });

    test('going too high names towns to sleep in on the way', () {
      final index = _index();
      final kaza = index.matchStop('Kaza');
      expect(kaza, isNotNull);
      final stops = acclimatisationStops(kaza!, 350, index);
      expect(stops, isNotEmpty);
      for (final s in stops) {
        expect(s.altitudeM, lessThan(kaza.altitudeM!));
        expect(s.town, isNot(kaza.town));
      }
    });

    test('HRTC only comes up for HRTC journeys', () {
      final varanasi = _plan(
        [_day([])],
        there: const [
          TripLeg(
            mode: TripLegMode.train,
            departs: '06:00',
            durationMinutes: 480,
            operator: 'IRCTC',
          ),
        ],
      );
      final docs = beforeYouGo(varanasi)
          .firstWhere((s) => s.title == 'Permits & documents')
          .items
          .join(' ');
      expect(docs, isNot(contains('HRTC')));
      expect(docs, contains('Train tickets'));
    });
  });
}

