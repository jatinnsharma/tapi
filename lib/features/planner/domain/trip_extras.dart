import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../transit/domain/route_modes.dart' show TransportMode;
import 'planner_input.dart';
import 'trip_leg.dart';
import 'trip_plan.dart';

// Rule-based extras for a saved trip: a packing checklist, a rough budget,
// booking links and a season note. No AI involved, so they work offline and
// cost nothing.

// ---------------------------------------------------------------------------
// Season
// ---------------------------------------------------------------------------

enum IndiaSeason { winter, summer, monsoon, postMonsoon }

IndiaSeason seasonFor(DateTime date) => switch (date.month) {
  12 || 1 || 2 => IndiaSeason.winter,
  3 || 4 || 5 => IndiaSeason.summer,
  6 || 7 || 8 || 9 => IndiaSeason.monsoon,
  _ => IndiaSeason.postMonsoon,
};

/// A one-line heads-up about travelling in [date]'s season. Broad strokes:
/// India's climate varies a lot, so the forecast (when in range) is the real
/// guide. [hills]: the trip is in the Himalaya, where the plains' weather
/// says nothing. [rush] false leaves out the year-end crowds, for where
/// they're already told.
String seasonNote(DateTime date, {bool hills = false, bool rush = true}) {
  final note = hills ? _hillSeasonNote(date) : _seasonNote(date);
  return rush && isYearEndRush(date)
      ? '$note Christmas–New Year is the busiest week in the hills: hotels, '
            'buses and tours cost more and fill up, so book early.'
      : note;
}

/// 20 December to 2 January: the year-end holiday rush.
bool isYearEndRush(DateTime d) =>
    (d.month == 12 && d.day >= 20) || (d.month == 1 && d.day <= 2);

String _hillSeasonNote(DateTime date) => switch (seasonFor(date)) {
  IndiaSeason.winter =>
    'Winter in the hills: short sunny days, freezing nights, and snow that '
        'can hold up buses. Keep some spare time.',
  IndiaSeason.summer =>
    'Summer in the hills: mild days and cool nights. Bring a warm layer.',
  IndiaSeason.monsoon =>
    'Monsoon in the hills: rain and landslides can shut roads. Keep spare '
        'time in the plan.',
  IndiaSeason.postMonsoon =>
    'After the rains the hills are clear and green. Nights are already cold '
        'up high.',
};

String _seasonNote(DateTime date) => switch (seasonFor(date)) {
  IndiaSeason.winter => 'Winter: pleasant days in the plains, cold nights up north and foggy mornings that can delay the journey.',
  IndiaSeason.summer => 'Summer: hot afternoons across most of India, so plan sights for early morning and evening. Ideal for the hills.',
  IndiaSeason.monsoon => 'Monsoon: expect rain, lush green views and possible landslides on mountain roads. Keep spare time in the plan.',
  IndiaSeason.postMonsoon => 'Post-monsoon: one of the best times to travel, with clear skies and festivals like Dussehra and Diwali.',
};

// ---------------------------------------------------------------------------
// Packing
// ---------------------------------------------------------------------------

class PackingSection {
  const PackingSection(this.title, this.icon, this.items);

  final String title;
  final IconData icon;
  final List<String> items;
}

bool _hasInterest(TripPlan plan, String needle) =>
    plan.interests.any((i) => i.toLowerCase().contains(needle.toLowerCase()));

/// The checklist for [plan]. Items are stable strings, so the ones the user
/// ticked ([TripPlan.packingChecked]) still match after the list is rebuilt.
/// [maxAltitudeM], the highest the trip goes, adds what the mountains need.
List<PackingSection> packingListFor(TripPlan plan, {int? maxAltitudeM}) {
  final season = plan.startDate == null ? null : seasonFor(plan.startDate!);
  final nights = plan.daysCount;
  final high = (maxAltitudeM ?? 0) >= 2500;

  final clothes = <String>[
    '${nights + 1} sets of comfortable clothes',
    'Comfortable walking shoes',
    'Sleepwear',
    if (season == IndiaSeason.winter) ...[
      'Warm jacket or sweater',
      'Thermals for the nights',
    ],
    if (season == IndiaSeason.summer) ...[
      'Light cotton clothes',
      'Sun hat or cap',
    ],
    if (season == IndiaSeason.monsoon) ...[
      'Umbrella or rain jacket',
      'Quick-dry clothes and sandals',
    ],
    if (_hasInterest(plan, 'spiritual') || _hasInterest(plan, 'heritage'))
      'Modest clothes covering shoulders and knees (temples)',
    if (_hasInterest(plan, 'spiritual')) 'Socks for temple floors',
    if (_hasInterest(plan, 'adventure') || _hasInterest(plan, 'nature'))
      'Trekking shoes and a light backpack',
    if (high) ...[
      'Warm layers even in summer (nights are cold above 2,500 m)',
      'Woollen cap and gloves',
    ],
    if (high && season == IndiaSeason.winter)
      'Snow-proof boots with good grip',
    if (high && season != IndiaSeason.winter) 'Shoes with good grip',
    if (high) 'Raincoat or poncho (mountain weather turns fast)',
  ];

  final health = <String>[
    'Personal medicines',
    'Basic first-aid kit',
    'ORS sachets',
    'Hand sanitiser and wet wipes',
    'Sunscreen',
    if (season == IndiaSeason.monsoon || season == IndiaSeason.postMonsoon)
      'Mosquito repellent',
    if (plan.companion == TripCompanion.family || plan.childAges.isNotEmpty)
      'Snacks and medicines for kids',
    if (plan.childAges.any((a) => a < 3)) 'Diapers, wipes and baby food',
    if (high) ...[
      'Sunglasses (strong sun at altitude)',
      'Lip balm and moisturiser (dry mountain air)',
    ],
    if ((maxAltitudeM ?? 0) >= 3000)
      'Altitude medicine only if your doctor advises it',
  ];

  final documents = <String>[
    'Government photo ID (Aadhaar / passport / driving licence)',
    if (high) 'ID handy on the road (bus boarding and hill checkposts)',
    if (plan.childAges.isNotEmpty)
      "Kids' age proof (birth certificate or Aadhaar) for child tickets",
    if (plan.ownCar != null) ...[
      'Driving licence, RC and car insurance papers',
      'PUC certificate and FASTag balance',
    ],
    'Tickets for the journey',
    'Hotel booking confirmations',
    'Some cash in small notes',
    'UPI app set up, plus a debit or credit card',
  ];

  final gadgets = <String>[
    'Phone charger',
    'Power bank',
    'Earphones',
    if (_hasInterest(plan, 'photo')) 'Camera, spare batteries and memory card',
    if (high || season == IndiaSeason.winter)
      'A second power bank (cold drains batteries fast)',
  ];

  final extras = <String>[
    'Reusable water bottle',
    'Small daypack',
    'Scarf or stole (sun, dust or temples)',
    if (plan.companion == TripCompanion.friends)
      'Card game or speaker for downtime',
  ];

  return [
    PackingSection('Clothes', Icons.checkroom_outlined, clothes),
    PackingSection('Health', Icons.medical_services_outlined, health),
    PackingSection('Documents & money', Icons.badge_outlined, documents),
    PackingSection('Gadgets', Icons.power_outlined, gadgets),
    PackingSection('Handy extras', Icons.backpack_outlined, extras),
  ];
}

// ---------------------------------------------------------------------------
// Budget
// ---------------------------------------------------------------------------

class BudgetLine {
  const BudgetLine(this.label, this.icon, this.low, this.high);

  final String label;
  final IconData icon;

  /// Rupees for the whole group and the whole trip.
  final int low;
  final int high;
}

/// Two people to a hired scooter or motorbike.
int rentalVehicles(int people) => (people / 2).ceil();

class BudgetEstimate {
  const BudgetEstimate(
    this.lines,
    this.travellers,
    this.nights, {
    this.travelIncluded = false,
    this.unpricedLegs = const [],
    this.targetPerPerson,
    this.days = 1,
    this.bufferPercent = 0,
    this.carCostsMissing = false,
  });

  final List<BudgetLine> lines;

  /// Days of the trip, for the cost per day.
  final int days;

  /// Money kept aside for surprises (a missed bus, a closed road, a doctor),
  /// as a share of the total: shown on top of it, not inside the lines.
  final int bufferPercent;

  /// Going by car, but without the car's mileage or the fuel price: the
  /// fuel isn't in the total yet.
  final bool carCostsMissing;
  final int travellers;

  /// Hotel nights: one fewer than the days (the last day ends with the
  /// journey home); none for a day trip.
  final int nights;

  /// The traveller's own ₹ budget per person, when they gave one.
  final int? targetPerPerson;

  /// Whether the buses there and back are in [lines].
  final bool travelIncluded;

  /// Legs of the journey there and back with no listed fare (the shuttle up
  /// to Kalpa, say), left out of the total.
  final List<TripLeg> unpricedLegs;

  int get low => lines.fold(0, (sum, l) => sum + l.low);
  int get high => lines.fold(0, (sum, l) => sum + l.high);
  int get perPersonLow => (low / travellers).round();
  int get perPersonHigh => (high / travellers).round();

  /// The buffer on top of the total, rounded to ₹100.
  int get bufferLow => _round100(low * bufferPercent / 100);
  int get bufferHigh => _round100(high * bufferPercent / 100);

  /// What to plan for: the total and the buffer.
  int get withBufferLow => low + bufferLow;
  int get withBufferHigh => high + bufferHigh;

  /// Per person per day, before the buffer.
  int get perPersonPerDayLow => (perPersonLow / math.max(days, 1)).round();
  int get perPersonPerDayHigh => (perPersonHigh / math.max(days, 1)).round();

  static int _round100(double v) => (v / 100).round() * 100;

  /// How far the likely cost per person is over [targetPerPerson]: 0 when
  /// even the high end fits, null without a target. Uses the middle of the
  /// range, as prices are rough.
  int? get overTargetBy {
    final target = targetPerPerson;
    if (target == null) return null;
    if (perPersonHigh <= target) return 0;
    final likely = ((perPersonLow + perPersonHigh) / 2).round();
    return likely <= target ? 0 : likely - target;
  }

  /// One line comparing the estimate with the traveller's budget, or null.
  String? get targetNote {
    final target = targetPerPerson;
    final over = overTargetBy;
    if (target == null || over == null) return null;
    final what = travelIncluded ? '' : ' (travel there not included)';
    if (over == 0) {
      return 'Fits your budget of ${formatRupees(target)} per person$what.';
    }
    return 'About ${formatRupees(over)} per person over your '
        '${formatRupees(target)}$what. Cheaper stays or fewer cabs would '
        'close the gap.';
  }
}

/// Big cities and beach hubs where stays and cabs cost more.
const _pricierDestinations = {
  'mumbai',
  'new delhi',
  'delhi',
  'bengaluru',
  'bangalore',
  'goa',
  'gurugram',
  'hyderabad',
  'chennai',
  'pune',
  'kolkata',
  'udaipur',
  'leh',
};

/// Per-person fares of the saved journey there and back
/// ([TripPlan.gettingThere], [TripPlan.returnJourney]) where they're
/// listed, and the legs without one.
({int perPerson, List<TripLeg> unpriced}) travelFares(TripPlan plan) {
  var total = 0;
  final unpriced = <TripLeg>[];
  for (final leg in [...plan.gettingThere, ...plan.returnJourney]) {
    final fare = leg.fareInr;
    if (fare == null) {
      // Walks cost nothing; anything else is a gap in the total.
      if (leg.mode != TripLegMode.walk) unpriced.add(leg);
    } else {
      total += fare;
    }
  }
  return (perPerson: total, unpriced: unpriced);
}

/// A rough range for [plan] in rupees. The buses there and back are in it
/// when the trip has a saved journey with fares ([travelFares]); otherwise
/// getting there is left out. Rates are typical 2026 prices per tier; it's
/// a planning aid, not a quote.
BudgetEstimate estimateBudget(TripPlan plan) {
  final people = plan.travellerCount;
  // Day 1 starts on arrival and the last day ends with the journey home, so
  // a 3-day trip has 2 hotel nights; a day trip has none. Food, cabs and
  // tickets are per day.
  final days = math.max(plan.daysCount, 1);
  final nights = days - 1;
  final perRoom = plan.peoplePerRoom;
  final rooms = (people / perRoom).ceil();
  // A room for three or four is a bigger room or extra beds: a little more
  // per room, less per person.
  final roomFactor = switch (perRoom) {
    3 => 1.2,
    4 => 1.35,
    _ => 1.0,
  };
  final tour = plan.tourPackage;
  final covered = tour?.covers ?? const <TourCovers>{};
  final car = plan.ownCar;
  final cabDays = math.max(0, days - (plan.localRental?.days ?? 0));
  final pricey = _pricierDestinations.contains(plan.destination.toLowerCase());
  final m = pricey ? 1.25 : 1.0;

  // [low, high] per room per night, per person per day, per group per day.
  final stay = plan.budget.roomNightInr;
  final (food, transport, entries) = switch (plan.budget) {
    TripBudget.budget => ((400, 700), (200, 500), (100, 300)),
    TripBudget.moderate => ((900, 1600), (600, 1500), (300, 800)),
    TripBudget.luxury => ((2500, 5000), (2500, 5000), (800, 2500)),
  };

  int r(double v) => (v / 100).round() * 100; // Round to the nearest ₹100.
  final fares = travelFares(plan);
  // Verified places carry their real fee (often free); the estimate only
  // covers the share of stops without one.
  final allStops = [for (final d in plan.days) ...d.stops];
  final knownFees = [
    for (final s in allStops)
      if (s.entryFeeInr != null) s.entryFeeInr!,
  ];
  final knownFeeTotal = knownFees.fold(0, (a, b) => a + b) * people;
  final unknownShare = allStops.isEmpty
      ? 1.0
      : (allStops.length - knownFees.length) / allStops.length;
  final hasJourney =
      plan.gettingThere.isNotEmpty || plan.returnJourney.isNotEmpty;

  // Meals the tour includes come off the food line (three a day).
  final mealShare = tour == null
      ? 1.0
      : (1 - tour.mealsIncluded / (3 * days)).clamp(0.0, 1.0);

  return BudgetEstimate(
    [
      if (tour != null)
        BudgetLine(
          '${tour.name ?? 'Tour package'} (incl. ${tour.gstPercent}% GST)',
          Icons.card_travel_outlined,
          tour.totalPerPersonInr * people,
          tour.totalPerPersonInr * people,
        ),
      if (car == null &&
          fares.perPerson > 0 &&
          !covered.contains(TourCovers.travel))
        BudgetLine(
          _journeyLabel(plan),
          _journeyIcon(plan),
          fares.perPerson * people,
          fares.perPerson * people,
        ),
      if (nights > 0 && !covered.contains(TourCovers.stay))
        BudgetLine(
          'Stay ($rooms room${rooms == 1 ? '' : 's'}'
          '${perRoom == 2 ? '' : ', $perRoom to a room'}, '
          '$nights night${nights == 1 ? '' : 's'})',
          Icons.hotel_outlined,
          r(stay.$1 * rooms * nights * m * roomFactor),
          r(stay.$2 * rooms * nights * m * roomFactor),
        ),
      if (mealShare > 0)
        BudgetLine(
          tour == null || tour.mealsIncluded == 0
              ? 'Food'
              : 'Food not in the tour (lunches, snacks, water)',
          Icons.restaurant_outlined,
          r(food.$1 * people * days * m * mealShare),
          r(food.$2 * people * days * m * mealShare),
        ),
      // Their own car: fuel, tolls and parking as they gave them. The car
      // is the local transport too.
      if (car != null) ...[
        if (car.fuelInr(days) case final fuel?)
          BudgetLine(
            'Fuel (${car.totalKm(days)} km'
            '${car.cars > 1 ? ', ${car.cars} cars' : ''})',
            Icons.local_gas_station_outlined,
            r(fuel.toDouble()),
            r(fuel.toDouble()),
          ),
        if ((car.tollsOneWayInr ?? 0) > 0)
          BudgetLine(
            'Tolls there and back',
            Icons.toll_outlined,
            car.tollsOneWayInr! * 2 * car.cars,
            car.tollsOneWayInr! * 2 * car.cars,
          ),
        if ((car.parkingPerDayInr ?? 0) > 0)
          BudgetLine(
            'Parking',
            Icons.local_parking_outlined,
            car.parkingPerDayInr! * days * car.cars,
            car.parkingPerDayInr! * days * car.cars,
          ),
      ],
      // Scooters hired there: two people to a scooter, fuel on top.
      if (car == null && plan.localRental != null)
        BudgetLine(
          '${plan.localRental!.label} hire in ${plan.localRental!.town} '
          '(${rentalVehicles(people)} × ${plan.localRental!.days} '
          'day${plan.localRental!.days == 1 ? '' : 's'}, fuel extra)',
          Icons.two_wheeler_outlined,
          plan.localRental!.perDayLow * plan.localRental!.days * rentalVehicles(people),
          plan.localRental!.perDayHigh * plan.localRental!.days * rentalVehicles(people),
        ),
      // Cabs and buses on the days without hired scooters.
      if (car == null &&
          cabDays > 0 &&
          !covered.contains(TourCovers.localTransport))
        BudgetLine(
          plan.localRental == null
              ? 'Local transport'
              : 'Local transport (other $cabDays day${cabDays == 1 ? '' : 's'})',
          Icons.local_taxi_outlined,
          r(transport.$1 * cabDays * m),
          r(transport.$2 * cabDays * m),
        ),
      if (!covered.contains(TourCovers.entries))
        BudgetLine(
        knownFees.isEmpty ? 'Entry tickets & activities' : 'Entry fees & activities',
        Icons.confirmation_number_outlined,
        knownFeeTotal + r(entries.$1 * people * days * unknownShare),
        knownFeeTotal + r(entries.$2 * people * days * unknownShare),
      ),
      if ((plan.extraPerPersonInr ?? 0) > 0)
        BudgetLine(
          'Shopping & personal',
          Icons.shopping_bag_outlined,
          plan.extraPerPersonInr! * people,
          plan.extraPerPersonInr! * people,
        ),
    ],
    people,
    nights,
    days: days,
    bufferPercent: plan.bufferShare,
    carCostsMissing: car != null && car.fuelInr(days) == null,
    travelIncluded:
        covered.contains(TourCovers.travel) ||
        (car != null && car.fuelInr(days) != null) ||
        (hasJourney && fares.perPerson > 0),
    unpricedLegs:
        car == null && hasJourney && !covered.contains(TourCovers.travel)
        ? fares.unpriced
        : const [],
    targetPerPerson: plan.budgetPerPersonInr,
  );
}

/// The tour and doing it yourself side by side, per person: the tour's
/// price with tax plus what it leaves out, against Tabi's own estimate for
/// the same days. Null without a tour.
({(int, int) tour, (int, int) diy, bool diyHasTravel})? tourVsDiy(
  TripPlan plan,
) {
  if (plan.tourPackage == null) return null;
  final withTour = estimateBudget(plan);
  final diy = estimateBudget(plan.copyWith(clearTourPackage: true));
  return (
    tour: (withTour.perPersonLow, withTour.perPersonHigh),
    diy: (diy.perPersonLow, diy.perPersonHigh),
    diyHasTravel: diy.travelIncluded,
  );
}

/// One line on which is cheaper: compares the middles of the ranges, and
/// calls them about the same within 10%.
String tourVerdict(({(int, int) tour, (int, int) diy, bool diyHasTravel}) c) {
  final tour = (c.tour.$1 + c.tour.$2) / 2;
  final diy = (c.diy.$1 + c.diy.$2) / 2;
  final travel = c.diyHasTravel ? '' : ' (before your fares there and back)';
  if ((tour - diy).abs() <= diy * 0.1) {
    return 'About the same$travel. The tour saves planning and comes with a '
        'group; on your own you choose the pace.';
  }
  final gap = formatRupees((tour - diy).abs().round());
  return tour < diy
      ? 'The tour is about $gap cheaper per person$travel.'
      : 'Going on your own is about $gap cheaper per person$travel, if you '
            'plan and book it yourself.';
}

/// The modes of the saved journey whose fares are in the total, e.g.
/// "Train + bus there & back"; only buses keeps "Buses there & back". A
/// leg without a fare isn't named (it's listed as not included).
String _journeyLabel(TripPlan plan) {
  final names = <String>[];
  for (final leg in [...plan.gettingThere, ...plan.returnJourney]) {
    if (leg.fareInr == null) continue;
    final name = switch (leg.mode) {
      TripLegMode.bus || TripLegMode.sharedJeep => 'bus',
      TripLegMode.train => 'train',
      TripLegMode.flight => 'flight',
      TripLegMode.cab => 'cab',
      _ => null,
    };
    if (name != null && !names.contains(name)) names.add(name);
  }
  if (names.isEmpty || (names.length == 1 && names.first == 'bus')) {
    return 'Buses there & back';
  }
  final joined = names.join(' + ');
  return '${joined[0].toUpperCase()}${joined.substring(1)} there & back';
}

IconData _journeyIcon(TripPlan plan) {
  final modes = {
    for (final leg in [...plan.gettingThere, ...plan.returnJourney])
      if (leg.fareInr != null) leg.mode,
  };
  if (modes.contains(TripLegMode.flight)) return Icons.flight_outlined;
  if (modes.contains(TripLegMode.train)) return Icons.train_outlined;
  return Icons.directions_bus_outlined;
}

/// "₹12,500" style.
String formatRupees(int amount) {
  final digits = amount.toString();
  if (digits.length <= 3) return '₹$digits';
  // Indian grouping: last three digits, then pairs (12,34,567).
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}

// ---------------------------------------------------------------------------
// Booking links
// ---------------------------------------------------------------------------

class BookingLink {
  const BookingLink(this.label, this.subtitle, this.icon, this.url);

  final String label;
  final String subtitle;
  final IconData icon;
  final Uri url;
}

/// HRTC's official site: timetables, the online booking portal and its
/// apps.
final hrtcUrl = Uri.https('hrtchp.com', '/');

/// Where to book stays and travel. These are searches on public sites, not
/// partner deals; the ecosystem screens stay off until they have real data.
/// [himachal] adds HRTC, the state bus service, first among the travel
/// links.
/// Booking sites for the trip. [modes] are the ways that really reach the
/// destination (from the route table); with them, no train or flight link
/// shows for a place no train or flight reaches. Null keeps every link.
List<BookingLink> bookingLinksFor(
  TripPlan plan, {
  bool himachal = false,
  List<TransportMode>? modes,
}) {
  bool has(TransportMode mode) => modes == null || modes.contains(mode);
  final dest = plan.destination;
  final from = plan.travelingFrom;
  final route = from == null ? 'to $dest' : 'from $from to $dest';
  return [
    BookingLink(
      'Hotels & stays',
      'Places to stay in $dest on Google Maps',
      Icons.hotel_outlined,
      Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': 'hotels in $dest',
      }),
    ),
    if (himachal)
      BookingLink(
        'HRTC buses',
        'Himachal Roadways timetables and booking',
        Icons.directions_bus_filled_outlined,
        hrtcUrl,
      ),
    if (has(TransportMode.train))
      BookingLink(
        'Trains',
        'Book on IRCTC',
        Icons.train_outlined,
        Uri.https('www.irctc.co.in', '/nget/train-search'),
      ),
    BookingLink(
      'Buses',
      'Search buses $route on redBus',
      Icons.directions_bus_outlined,
      Uri.https('www.redbus.in', '/'),
    ),
    if (has(TransportMode.flight))
      BookingLink(
        'Flights',
        'Flights $route on Google Flights',
        Icons.flight_outlined,
        Uri.https('www.google.com', '/travel/flights', {'q': 'flights $route'}),
      ),
  ];
}
