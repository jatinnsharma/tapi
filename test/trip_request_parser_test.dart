import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_request_parser.dart';

void main() {
  // A Thursday.
  final today = DateTime(2026, 12, 10);
  TripRequest parse(String text) => parseTripRequest(text, today: today);

  group('parseTripRequest', () {
    test('the audit case: kal se 3 din Kasol, 4 log, budget 8k per head', () {
      final r = parse('kal se 3 din Kasol, 4 log, budget 8k per head');
      expect(r.destination, 'Kasol');
      expect(r.days, 3);
      expect(r.startDate, DateTime(2026, 12, 11));
      expect(r.travellers, 4);
      expect(r.budgetPerPersonInr, 8000);
      expect(r.budgetTotalInr, isNull);
      expect(r.companion, TripCompanion.friends);
      expect(r.from, isNull);
      expect(r.summary, [
        'Kasol',
        '3 days',
        'from Fri 11 Dec',
        '4 people',
        '₹8,000 each',
      ]);
    });

    test('"X se Y" is where from and where to', () {
      final r = parse('Delhi se Manali 2 nights, couple, veg');
      expect(r.from, 'Delhi');
      expect(r.destination, 'Manali');
      expect(r.days, 3, reason: '2 nights is 3 days');
      expect(r.companion, TripCompanion.couple);
      expect(r.travellers, 2);
      expect(r.food, FoodPreference.veg);
    });

    test('"Delhi to Manali this weekend"', () {
      final r = parse('Delhi to Manali this weekend');
      expect(r.from, 'Delhi');
      expect(r.destination, 'Manali');
      expect(r.startDate, DateTime(2026, 12, 12));
      expect(r.days, 2);
    });

    test('a ₹ budget without "per head" is for everyone', () {
      final r = parse('Goa 4 log 40k total');
      expect(r.destination, 'Goa');
      expect(r.travellers, 4);
      expect(r.budgetTotalInr, 40000);
      expect(r.budgetPerPersonInr, isNull);
      expect(r.perPersonInr, 10000);
      expect(r.summary, contains('₹40,000 in total'));
    });

    test('solo with a ₹ figure and Indian digit grouping', () {
      final r = parse('Jaipur 2 din solo, budget ₹15,000');
      expect(r.destination, 'Jaipur');
      expect(r.days, 2);
      expect(r.companion, TripCompanion.solo);
      expect(r.travellers, 1);
      expect(r.budgetTotalInr, 15000);
      expect(r.perPersonInr, 15000);
    });

    test('"3-4 din" is days, not 3 April', () {
      final r = parse('3-4 din Goa trip with friends');
      expect(r.destination, 'Goa');
      expect(r.days, 4);
      expect(r.startDate, isNull);
      expect(r.companion, TripCompanion.friends);
    });

    test('a date, a starting point and a place with "and" in it', () {
      final r = parse('Kalpa and Chitkul from Chandigarh, 18 dec, 2 people');
      expect(r.destination, 'Kalpa and Chitkul');
      expect(r.from, 'Chandigarh');
      expect(r.startDate, DateTime(2026, 12, 18));
      expect(r.travellers, 2);
    });

    test('parso, hum 3, non veg', () {
      final r = parse('parso se 5 din spiti, non veg, hum 3');
      expect(r.destination, 'Spiti');
      expect(r.startDate, DateTime(2026, 12, 12));
      expect(r.days, 5);
      expect(r.travellers, 3);
      expect(r.food, FoodPreference.nonVeg);
    });

    test('weekdays, dd/mm dates, a week and family', () {
      final friday = parse('friday se 2 din rishikesh, family, jain');
      expect(friday.startDate, DateTime(2026, 12, 11));
      expect(friday.destination, 'Rishikesh');
      expect(friday.companion, TripCompanion.family);
      expect(friday.food, FoodPreference.jain);

      final christmas = parse('25/12 se 3 din Shimla');
      expect(christmas.startDate, DateTime(2026, 12, 25));
      expect(christmas.destination, 'Shimla');

      // A date that's gone this year is next year's.
      expect(parse('5 jan Manali').startDate, DateTime(2027, 1, 5));

      expect(parse('Manali 1 week').days, 7);
      expect(parse('Ladakh 15 din').days, maxTripDays);
    });

    test('a plain place is left alone', () {
      for (final place in ['Varanasi', 'Rann of Kutch', 'Kalpa', 'North Goa']) {
        final r = parse(place);
        expect(r.destination, place);
        expect(r.foundDetails, isFalse, reason: place);
      }
    });
  });

  test('formatInr groups the Indian way', () {
    expect(formatInr(500), '₹500');
    expect(formatInr(8000), '₹8,000');
    expect(formatInr(120000), '₹1,20,000');
    expect(formatInr(10000000), '₹1,00,00,000');
  });

  group('applyTripRequest', () {
    test('fills the plan input from the text', () {
      final input = applyTripRequest(
        const PlannerInput(
          destination: 'kal se 3 din Kasol, 4 log, budget 8k per head',
          daysCount: 5,
          companion: TripCompanion.couple,
        ),
        today: today,
      );
      expect(input.destination, 'Kasol');
      expect(input.daysCount, 3);
      expect(input.startDate, DateTime(2026, 12, 11));
      expect(input.travellers, 4);
      expect(input.budgetPerPersonInr, 8000);
      // ₹8,000 for 3 days is about ₹2,700 a day: a budget trip.
      expect(input.budget, TripBudget.budget);
      expect(input.companion, TripCompanion.friends);
      expect(input.toJson()['travellers'], 4);
    });

    test('a city picked from the list is kept as it is', () {
      const picked = PlannerInput(
        destination: 'Kinnaur (Kalpa & Chitkul)',
        cityId: 'kinnaur',
        daysCount: 4,
      );
      expect(applyTripRequest(picked, today: today), same(picked));
    });
  });
}
