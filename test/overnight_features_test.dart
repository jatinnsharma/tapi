import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/places/data/place_catalog_repository.dart';
import 'package:real_world_exploration/features/places/domain/verified_place.dart';
import 'package:real_world_exploration/features/planner/data/stays_service.dart';
import 'package:real_world_exploration/features/planner/domain/before_you_go.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/planner/presentation/stays_card.dart';
import 'package:real_world_exploration/features/transit/data/local_rentals_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/local_rentals.dart';
import 'package:real_world_exploration/features/transit/domain/ride_rules.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

PlaceCatalog _catalog() => PlaceCatalog([
  for (final path in PlaceCatalogRepository.assetPaths)
    ...PlaceCatalog.fromJson(
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
    ).places,
]);

TripPlan _trip({
  int people = 4,
  int days = 4,
  List<TripDayPlan> plan = const [],
  LocalRental? rental,
  DateTime? start,
  List<int> childAges = const [],
}) => TripPlan(
  id: 't',
  title: 'Trip',
  destination: 'Manali',
  daysCount: days,
  budget: TripBudget.budget,
  travellers: people,
  localRental: rental,
  startDate: start,
  childAges: childAges,
  createdAt: DateTime(2026, 12, 18),
  days: plan,
);

TripDayPlan _dayAt(VerifiedPlace p) => TripDayPlan(
  dayNumber: 1,
  title: 'Day 1',
  stops: [
    TripStop(
      id: p.id,
      placeName: p.name,
      description: '',
      timeSlot: 'Morning',
      durationMinutes: 60,
      latitude: p.latitude,
      longitude: p.longitude,
      category: p.category,
      verifiedPlaceId: p.id,
    ),
  ],
);

void main() {
  group('ride rules', () {
    test('one note per kind of ride, only where the operator rules are known', () {
      final rules = rideRulesFor(const [
        TripLeg(mode: TripLegMode.bus, operator: 'HRTC'),
        TripLeg(mode: TripLegMode.train),
        TripLeg(mode: TripLegMode.bus, operator: 'HRTC'),
        TripLeg(mode: TripLegMode.bus, operator: 'Private'),
        TripLeg(mode: TripLegMode.cab),
        TripLeg(mode: TripLegMode.flight),
      ]);
      expect(rules.map((r) => r.title), ['HRTC buses', 'Trains', 'Flights']);
      expect(trainRules.cancelling, contains('72 hours'));
      expect(hrtcRules.luggage, contains('30 kg'));
      for (final r in rules) {
        expect(r.source, isNotEmpty);
      }
    });

    test('no rides, no notes', () {
      expect(rideRulesFor(const []), isEmpty);
    });
  });

  group('book ahead and access', () {
    final catalog = _catalog();

    test('the Taj: tickets online, wheelchairs and battery buses', () {
      final taj = catalog.byId('agra-taj-mahal')!;
      final sections = {
        for (final s in beforeYouGo(_trip(plan: [_dayAt(taj)]), catalog: catalog))
          s.title: s.items,
      };
      expect(sections['Book ahead']!.single, startsWith('Taj Mahal: Tickets online'));
      expect(sections['Steps & access']!.single, contains('Wheelchairs'));
    });

    test('a place with nothing to book adds no section', () {
      final ghat = catalog.byId('varanasi-dashashwamedh-ghat')!;
      final titles = beforeYouGo(
        _trip(plan: [_dayAt(ghat)]),
        catalog: catalog,
      ).map((s) => s.title);
      expect(titles, isNot(contains('Book ahead')));
    });

    test('the Red Fort: open Mondays, Biennale pass until March 2027', () {
      final fort = catalog.byId('delhi-red-fort')!;
      expect(fort.openingHours, startsWith('Mo-Su'));
      expect(fort.bookAhead, contains('India Biennale pass'));
      expect(fort.bookAhead, contains('21 Mar 2027'));
    });

    test('every book-ahead or access note has a source', () {
      for (final p in catalog.places) {
        if (p.bookAhead != null || p.access != null) {
          expect(p.source, isNotNull, reason: p.id);
        }
      }
    });
  });

  group('scooter hire', () {
    const rental = LocalRental(
      town: 'Manali',
      label: 'Scooter',
      perDayLow: 500,
      perDayHigh: 800,
      days: 3,
    );

    test('two people to a scooter; cabs only for the other days', () {
      final e = estimateBudget(_trip(rental: rental));
      final hire = e.lines.firstWhere((l) => l.label.startsWith('Scooter hire'));
      // 4 people → 2 scooters × 3 days.
      expect(hire.low, 3000);
      expect(hire.high, 4800);
      expect(hire.label, contains('fuel extra'));
      final cabs = e.lines.firstWhere((l) => l.label.startsWith('Local transport'));
      expect(cabs.label, 'Local transport (other 1 day)');
      final plain = estimateBudget(_trip());
      expect(
        plain.lines.firstWhere((l) => l.label == 'Local transport').high,
        greaterThan(cabs.high),
      );
    });

    test('hire for the whole trip: no cab line', () {
      final e = estimateBudget(
        _trip(rental: const LocalRental(
          town: 'Manali',
          label: 'Scooter',
          perDayLow: 500,
          perDayHigh: 800,
          days: 4,
        )),
      );
      expect(e.lines.where((l) => l.label.startsWith('Local transport')), isEmpty);
    });

    test('saved with the trip', () {
      final back = TripPlan.fromJson(
        jsonDecode(jsonEncode(_trip(rental: rental).toJson()))
            as Map<String, dynamic>,
      );
      expect(back.localRental!.perDayHigh, 800);
      expect(back.localRental!.days, 3);
      expect(back.copyWith(clearLocalRental: true).localRental, isNull);
    });

    test('bundled rentals load, each town on the timetable, with sources', () {
      final catalog = RentalCatalog.fromJson(
        jsonDecode(File(localRentalsAssetPath).readAsStringSync())
            as Map<String, dynamic>,
      );
      final index = TransitIndex.fromJson(
        jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
            as Map<String, dynamic>,
      );
      expect(catalog.towns, isNotEmpty);
      for (final t in catalog.towns) {
        expect(index.stop(t.town), isNotNull, reason: t.town);
        expect(t.source, isNotEmpty);
        expect(t.options, isNotEmpty);
        for (final o in t.options) {
          expect(o.perDayLow, lessThanOrEqualTo(o.perDayHigh));
        }
      }
      expect(catalog.forTown('manali'), isNotNull);
      expect(catalog.forTown('chitkul'), isNull);
    });
  });

  group('stays', () {
    const town = (
      name: 'Sangla',
      point: LatLng(31.42, 78.26),
      altitudeM: 2680,
      nights: [0, 1],
    );

    test('price search: the nights there, grown-ups, kids and rooms', () {
      final url = priceSearchUrl(
        _trip(start: DateTime(2026, 12, 20), childAges: [4, 9]),
        town,
      );
      expect(url.host, 'www.booking.com');
      expect(url.queryParameters['ss'], 'Sangla, India');
      expect(url.queryParameters['checkin'], '2026-12-20');
      expect(url.queryParameters['checkout'], '2026-12-22');
      expect(url.queryParameters['group_adults'], '2');
      expect(url.queryParameters['group_children'], '2');
      expect(url.queryParametersAll['age'], ['4', '9']);
      expect(url.queryParameters['no_rooms'], '2');
    });

    test('cold nights: winter in a hill town', () {
      expect(coldNights(_trip(start: DateTime(2026, 12, 20)), [town]), isTrue);
      expect(coldNights(_trip(start: DateTime(2027, 6, 1)), [town]), isFalse);
      expect(coldNights(_trip(), [town]), isFalse);
    });

    test('the OpenStreetMap wheelchair tag', () {
      final stays = parseStays([
        {
          'type': 'node',
          'id': 1,
          'lat': 31.4,
          'lon': 78.2,
          'tags': {'name': 'Hotel A', 'tourism': 'hotel', 'wheelchair': 'yes'},
        },
        {
          'type': 'node',
          'id': 2,
          'lat': 31.4,
          'lon': 78.2,
          'tags': {'name': 'Hotel B', 'tourism': 'hotel'},
        },
      ]);
      final byName = {for (final s in stays) s.name: s};
      expect(byName['Hotel A']!.wheelchair, 'Wheelchair access');
      expect(byName['Hotel B']!.wheelchair, isNull);
    });
  });
}
