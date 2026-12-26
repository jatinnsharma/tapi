import 'package:latlong2/latlong.dart';

import 'trip_party.dart';

/// Travel companion style.
enum TripCompanion {
  solo('Solo', 'Self discovery & independence'),
  friends('Friends', 'Excitement, nightlife & fun'),
  couple('Couple', 'Romantic & scenic vibes'),
  family('Family', 'Kid & elder friendly pace');

  const TripCompanion(this.label, this.description);
  final String label;
  final String description;
}

/// Travel pacing.
enum TripPace {
  relaxed('Relaxed', '1-2 highlights a day, lots of leisure'),
  moderate('Balanced', '3-4 stops a day with good food breaks'),
  packed('Packed', 'Maximize sights from sunrise to night');

  const TripPace(this.label, this.description);
  final String label;
  final String description;
}

/// Budget tiers.
enum TripBudget {
  budget('Budget', 'Hostels, local street eats, public transport'),
  moderate('Moderate', 'Comfortable stays, good cafes, cabs'),
  luxury('Luxury', 'Heritage hotels, fine dining, private tours');

  const TripBudget(this.label, this.description);
  final String label;
  final String description;

  /// Typical 2026 price of a room for a night, low and high, in rupees:
  /// the stay line of the budget estimate.
  (int, int) get roomNightInr => switch (this) {
    TripBudget.budget => (800, 1800),
    TripBudget.moderate => (2500, 5000),
    TripBudget.luxury => (8000, 20000),
  };

  /// Food and getting around for one person for a day, low and high (the
  /// food and local transport lines of the budget estimate).
  (int, int) get dailySpendPerPersonInr => switch (this) {
    TripBudget.budget => (400 + 200, 700 + 500),
    TripBudget.moderate => (900 + 600, 1600 + 1500),
    TripBudget.luxury => (2500 + 2500, 5000 + 5000),
  };

  /// A hotel night per person, two to a room.
  (int, int) get hotelNightPerPersonInr {
    final (low, high) = roomNightInr;
    return ((low / 2).round(), (high / 2).round());
  }
}

/// How much walking the traveller is happy with. Sets how far apart two
/// stops can be before the plan says to take a cab, and steers the AI.
enum WalkingLevel {
  little('A little', 'Short walks only; cabs between places', 0.5),
  some('Some', 'Up to a few km a day on easy paths', 1.0),
  lots('Lots', 'Long walks and hikes are fine', 2.0);

  const WalkingLevel(this.label, this.description, this.walkKm);
  final String label;
  final String description;

  /// The longest hop between stops worth walking.
  final double walkKm;

  static WalkingLevel parse(String? raw) => WalkingLevel.values.firstWhere(
    (w) => w.name == raw,
    orElse: () => WalkingLevel.some,
  );
}

/// What the group eats. Shapes the food advice and, with the AI, the
/// places it picks to eat.
enum FoodPreference {
  veg('Veg'),
  jain('Jain'),
  nonVeg('Non-veg');

  const FoodPreference(this.label);
  final String label;

  static FoodPreference? parse(String? raw) =>
      FoodPreference.values.where((f) => f.name == raw).firstOrNull;
}

/// The longest trip the planner makes.
const maxTripDays = 10;

/// Structured user input to generate a trip plan.
class PlannerInput {
  const PlannerInput({
    required this.destination,
    this.cityId,
    this.destinationCoordinates,
    required this.daysCount,
    this.companion = TripCompanion.friends,
    this.pace = TripPace.moderate,
    this.budget = TripBudget.moderate,
    this.interests = const [],
    this.travelingFrom,
    this.startDate,
    this.language = 'en',
    this.walking = WalkingLevel.some,
    this.travellers,
    this.budgetPerPersonInr,
    this.food,
    this.eldersOrKids = false,
    this.ownCar = false,
    this.childAges = const [],
    this.seniors = 0,
    this.leaveAfter,
    this.homeBy,
    this.mustVisit = const [],
    this.starters = const [],
    this.meetPlace,
  });

  final String destination;
  final String? cityId;
  final LatLng? destinationCoordinates;
  final int daysCount;
  final TripCompanion companion;
  final TripPace pace;
  final TripBudget budget;
  final List<String> interests;
  final String? travelingFrom;
  final DateTime? startDate;
  final String language; // 'en' or 'hi'
  final WalkingLevel walking;

  /// How many people are going, when the traveller said.
  final int? travellers;

  /// The traveller's own ₹ budget for one person, for the whole trip,
  /// when they gave one.
  final int? budgetPerPersonInr;
  final FoodPreference? food;

  /// Elders or small children are coming: fewer stops, less walking.
  final bool eldersOrKids;

  /// Going in their own car: no bus or train to plan around.
  final bool ownCar;

  /// Ages of the children among [travellers], when given.
  final List<int> childAges;

  /// People 60 or older among [travellers].
  final int seniors;

  /// The earliest they can leave home, minutes after midnight, when given.
  final int? leaveAfter;

  /// When they must be home, minutes after midnight of the last day (past
  /// 1440 for the next morning), when given.
  final int? homeBy;

  /// Places they must see, as they named them.
  final List<String> mustVisit;

  /// Everyone who starts from a different city, the one planning first;
  /// empty when all start from [travelingFrom].
  final List<TripStarter> starters;

  /// Where they come together. The journey from there is planned as one, so
  /// [travelingFrom] is this place, unless they meet at the destination.
  final MeetPlace? meetPlace;

  /// [leaveAfter] and [homeBy] when they apply to the rides planned: not when
  /// those start in someone else's city.
  int? get rideAfter => meetsAway(starters, meetPlace) ? null : leaveAfter;
  int? get rideHomeBy => meetsAway(starters, meetPlace) ? null : homeBy;

  PlannerInput copyWith({
    String? destination,
    String? cityId,
    int? daysCount,
    TripCompanion? companion,
    TripBudget? budget,
    String? travelingFrom,
    DateTime? startDate,
    int? travellers,
    int? budgetPerPersonInr,
    FoodPreference? food,
  }) => PlannerInput(
    destination: destination ?? this.destination,
    cityId: cityId ?? this.cityId,
    destinationCoordinates: destinationCoordinates,
    daysCount: daysCount ?? this.daysCount,
    companion: companion ?? this.companion,
    pace: pace,
    budget: budget ?? this.budget,
    interests: interests,
    travelingFrom: travelingFrom ?? this.travelingFrom,
    startDate: startDate ?? this.startDate,
    language: language,
    walking: walking,
    travellers: travellers ?? this.travellers,
    budgetPerPersonInr: budgetPerPersonInr ?? this.budgetPerPersonInr,
    food: food ?? this.food,
    eldersOrKids: eldersOrKids,
    ownCar: ownCar,
    childAges: childAges,
    seniors: seniors,
    leaveAfter: leaveAfter,
    homeBy: homeBy,
    mustVisit: mustVisit,
    starters: starters,
    meetPlace: meetPlace,
  );

  Map<String, dynamic> toJson() => {
    'destination': destination,
    'cityId': cityId,
    'daysCount': daysCount,
    'companion': companion.name,
    'pace': pace.name,
    'budget': budget.name,
    'interests': interests,
    'travelingFrom': travelingFrom,
    'startDate': startDate?.toIso8601String(),
    'language': language,
    'walking': walking.name,
    'travellers': travellers,
    'budgetPerPersonInr': budgetPerPersonInr,
    'food': food?.name,
    'eldersOrKids': eldersOrKids,
    'ownCar': ownCar,
    if (childAges.isNotEmpty) 'childAges': childAges,
    if (seniors > 0) 'seniors': seniors,
    if (leaveAfter != null) 'leaveAfter': leaveAfter,
    if (homeBy != null) 'homeBy': homeBy,
    if (mustVisit.isNotEmpty) 'mustVisit': mustVisit,
    if (starters.isNotEmpty)
      'starters': [for (final s in starters) s.toJson()],
    if (meetPlace != null) 'meetPlace': meetPlace!.toJson(),
  };
}
