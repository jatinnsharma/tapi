import 'package:latlong2/latlong.dart';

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
  };
}
