import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/places/data/trek_catalog_repository.dart';
import 'package:real_world_exploration/features/places/domain/verified_trek.dart';
import 'package:real_world_exploration/features/planner/domain/leave_planner.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/planner/domain/trip_treks.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

TripPlan _trip({
  int people = 4,
  int days = 4,
  String destination = 'Sangla',
  OwnCar? car,
  int? buffer,
  int? extra,
  List<int> childAges = const [],
  int seniors = 0,
  DateTime? start,
  List<TripDayPlan> plan = const [],
}) => TripPlan(
  id: 't',
  title: 'Kinnaur',
  destination: destination,
  daysCount: days,
  budget: TripBudget.budget,
  travellers: people,
  ownCar: car,
  bufferPercent: buffer,
  extraPerPersonInr: extra,
  childAges: childAges,
  seniors: seniors,
  startDate: start,
  createdAt: DateTime(2026, 12, 17),
  days: plan,
);

BudgetLine? _line(BudgetEstimate e, String start) =>
    e.lines.where((l) => l.label.startsWith(start)).firstOrNull;

TripExpense _paid(String by, int amount, [List<String> forWhom = const []]) =>
    TripExpense(
      id: '$by$amount',
      label: 'x',
      amountInr: amount,
      paidBy: by,
      sharedBy: forWhom,
      createdAt: DateTime(2026, 12, 17),
    );

void main() {
  group('budget', () {
    test('10% is kept aside by default, on top of the total', () {
      final e = estimateBudget(_trip());
      expect(e.bufferPercent, 10);
      expect(e.withBufferLow, e.low + e.bufferLow);
      expect(e.bufferLow, closeTo(e.low / 10, 50));
      expect(estimateBudget(_trip(buffer: 0)).withBufferHigh, e.high);
      expect(estimateBudget(_trip(buffer: 15)).bufferHigh,
          greaterThan(e.bufferHigh));
    });

    test('per person per day', () {
      final e = estimateBudget(_trip());
      expect(e.perPersonPerDayLow, (e.perPersonLow / 4).round());
    });

    test('shopping and personal: the amount each, for everyone', () {
      final e = estimateBudget(_trip(extra: 1500));
      expect(_line(e, 'Shopping')!.low, 6000);
      expect(_line(estimateBudget(_trip()), 'Shopping'), isNull);
    });

    test('own car: fuel, tolls and parking replace local cabs', () {
      const car = OwnCar(
        kmOneWay: 300,
        kmPerLitre: 15,
        fuelPerLitreInr: 100,
        tollsOneWayInr: 400,
        parkingPerDayInr: 100,
        localKmPerDay: 25,
      );
      final e = estimateBudget(_trip(car: car));
      // 600 km there and back + 4 × 25 around = 700 km at 15 km/l and ₹100.
      expect(_line(e, 'Fuel')!.label, 'Fuel (700 km)');
      expect(_line(e, 'Fuel')!.low, 4700);
      expect(_line(e, 'Tolls')!.low, 800);
      expect(_line(e, 'Parking')!.low, 400);
      expect(_line(e, 'Local transport'), isNull);
      expect(e.travelIncluded, isTrue);
      expect(e.carCostsMissing, isFalse);
    });

    test("own car without the mileage: says what's missing", () {
      final e = estimateBudget(_trip(car: const OwnCar(kmOneWay: 300)));
      expect(_line(e, 'Fuel'), isNull);
      expect(e.carCostsMissing, isTrue);
      expect(e.travelIncluded, isFalse);
    });

    test('a tour booking amount: what is left to pay', () {
      const tour = TourPackage(pricePerPersonInr: 10000, advancePerPersonInr: 3500);
      expect(tour.totalPerPersonInr, 10500);
      expect(tour.leftToPayPerPersonInr, 7000);
      expect(TourPackage.fromJson(tour.toJson()).advancePerPersonInr, 3500);
    });
  });

  group('who paid what', () {
    test('equal shares and the fewest payments to settle', () {
      final people = ['Me', 'Rahul', 'Amit'];
      final expenses = [_paid('Me', 3000), _paid('Rahul', 600)];
      final b = balances(people, expenses);
      expect(b, {'Me': 1800, 'Rahul': -600, 'Amit': -1200});
      expect(b.values.fold(0, (a, v) => a + v), 0);
      expect(settleUp(people, expenses), [
        const Settlement('Amit', 'Me', 1200),
        const Settlement('Rahul', 'Me', 600),
      ]);
    });

    test('a payment for some of the group only', () {
      final people = ['Me', 'Rahul', 'Amit'];
      final b = balances(people, [_paid('Me', 1000, ['Me', 'Rahul'])]);
      expect(b, {'Me': 500, 'Rahul': -500, 'Amit': 0});
    });

    test('uneven rupees still add up to zero', () {
      final b = balances(['A', 'B', 'C'], [_paid('A', 100)]);
      expect(b.values.fold(0, (a, v) => a + v), 0);
    });

    test('a payer not in the list joins the group', () {
      expect(groupPeople(['Me'], [_paid('Neha', 500)]), ['Me', 'Neha']);
      expect(settleUp(['Me'], [_paid('Neha', 500)]),
          [const Settlement('Me', 'Neha', 250)]);
    });
  });

  test('new trip fields survive saving', () {
    final plan = _trip(
      car: const OwnCar(kmOneWay: 230, kmPerLitre: 14.5, fuelPerLitreInr: 95),
      buffer: 15,
      extra: 1200,
      childAges: [4, 9],
      seniors: 1,
    ).copyWith(groupNames: ['Me', 'Rahul'], expenses: [_paid('Me', 900)]);
    final back = TripPlan.fromJson(
      jsonDecode(jsonEncode(plan.toJson())) as Map<String, dynamic>,
    );
    expect(back.ownCar!.kmPerLitre, 14.5);
    expect(back.ownCar!.fuelPerLitreInr, 95);
    expect(back.bufferPercent, 15);
    expect(back.extraPerPersonInr, 1200);
    expect(back.childAges, [4, 9]);
    expect(back.adults, 2);
    expect(back.seniors, 1);
    expect(back.groupNames, ['Me', 'Rahul']);
    expect(back.expenses.single.amountInr, 900);
    // Older trips have none of it.
    final old = TripPlan.fromJson({'id': 'o', 'days': []});
    expect(old.ownCar, isNull);
    expect(old.expenses, isEmpty);
    expect(old.bufferShare, 10);
  });

  test('packing: kids and the car', () {
    final items = [
      for (final s in packingListFor(
        _trip(childAges: [2], car: const OwnCar()),
      ))
        ...s.items,
    ];
    expect(items, contains('Diapers, wipes and baby food'));
    expect(items, contains('Driving licence, RC and car insurance papers'));
  });

  group('work week', () {
    test('an early Friday is when office ends on Fridays only', () {
      const week = WorkWeek(fridayEnd: 16 * 60);
      expect(week.officeEndOn(DateTime(2026, 12, 18)), 16 * 60); // Friday
      expect(week.officeEndOn(DateTime(2026, 12, 17)), 18 * 60 + 30);
      final back = WorkWeek.fromJson(week.toJson());
      expect(back.fridayEnd, 16 * 60);
      expect(back.copyWith(clearFridayEnd: true).fridayEnd, isNull);
    });

    test('your own holiday is a day off', () {
      final week = WorkWeek(holidays: {DateTime(2026, 12, 25)});
      expect(week.isWorkday(DateTime(2026, 12, 25)), isFalse);
      expect(week.isWorkday(DateTime(2026, 12, 24)), isTrue);
      expect(
        WorkWeek.fromJson(week.toJson()).holidays,
        {DateTime(2026, 12, 25)},
      );
    });
  });

  group('treks', () {
    final catalog = TrekCatalog.fromJson(
      jsonDecode(File(trekAssetPath).readAsStringSync())
          as Map<String, dynamic>,
    );
    final index = TransitIndex.fromJson(
      jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
          as Map<String, dynamic>,
    );

    test('every bundled trek loads, with a source and a known town', () {
      final raw = jsonDecode(File(trekAssetPath).readAsStringSync()) as Map;
      expect(catalog.treks.length, (raw['treks'] as List).length);
      for (final t in catalog.treks) {
        expect(t.source, isNotEmpty, reason: t.id);
        expect(t.bestMonths, isNotEmpty, reason: t.id);
        expect(index.stop(t.nearTown), isNotNull, reason: t.id);
        expect(t.km.$1, lessThanOrEqualTo(t.km.$2), reason: t.id);
      }
    });

    test('a Sangla trip in December: Sangla Kanda, out of season', () {
      final fits = treksForPlan(
        _trip(start: DateTime(2026, 12, 20)),
        catalog,
        index,
      );
      final kanda = fits.firstWhere((f) => f.trek.id == 'sangla-kanda');
      expect(kanda.inSeason, isFalse);
      expect(kanda.notes.first, startsWith('Out of season in December'));
    });

    test('hard treks warn a group with kids', () {
      final fits = treksForPlan(
        _trip(
          destination: 'Chitkul',
          childAges: [6],
          start: DateTime(2027, 9, 10),
        ),
        catalog,
        index,
      );
      final parikrama = fits.firstWhere(
        (f) => f.trek.id == 'kinnaur-kailash-parikrama',
      );
      expect(parikrama.notes, contains('Hard for children and people over 60.'));
      // In season and easier first.
      expect(fits.first.trek.difficulty, TrekDifficulty.moderate);
    });

    test('no towns, no treks', () {
      expect(treksForPlan(_trip(), catalog, null), isEmpty);
    });
  });
}
