import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/config/service_area.dart';
import '../../places/domain/verified_place.dart';
import 'left_out_places.dart';
import 'planner_input.dart';
import 'trip_leg.dart';
import 'trip_money.dart';
import 'trip_party.dart';

export 'trip_money.dart';

class TripStop {
  const TripStop({
    required this.id,
    required this.placeName,
    required this.description,
    required this.timeSlot,
    required this.durationMinutes,
    this.travelTimeFromPrevious,
    required this.latitude,
    required this.longitude,
    required this.category,
    this.tip,
    this.isCompleted = false,
    this.placeId,
    this.xpReward,
    this.openingHours,
    this.legFromPrevious,
    this.verifiedPlaceId,
    this.trust,
    this.entryFeeInr,
  });

  final String id;
  final String placeName;
  final String description;
  final String timeSlot; // Morning, Afternoon, Evening, Night
  final int durationMinutes;
  final String? travelTimeFromPrevious;
  final double latitude;
  final double longitude;
  final String category;
  final String? tip;
  final bool isCompleted;

  /// The real place this stop is (a `locations` id such as `wiki-123`, an
  /// OSM search id, or a stable id made from the name and position). Trips
  /// started from the stop use it, so arriving counts as visiting that place.
  final String? placeId;

  /// XP for arriving; null means the default.
  final int? xpReward;

  /// Typical opening hours the AI suggested, in OpenStreetMap's format
  /// ("Tu-Su 09:30-17:00; Mo off"). Only an estimate: the stop card prefers
  /// OpenStreetMap's own hours when the place has them.
  final String? openingHours;

  /// How to get here from the previous stop when it's known in detail (a
  /// bus with its departure time, say). [travelTimeFromPrevious] stays as
  /// the short text for older trips and the AI's rough estimates.
  final TripLeg? legFromPrevious;

  /// The verified place this stop is ([PlaceCatalog]), when it matched one.
  final String? verifiedPlaceId;

  /// How sure the app is about this stop; null on trips made before trust
  /// labels (shown as nothing).
  final StopTrust? trust;

  /// Entry fee per person in rupees, from the verified data.
  final int? entryFeeInr;

  static const defaultXp = 50;

  LatLng get coordinates => LatLng(latitude, longitude);

  /// Whether the stop has a usable position in India. (Missing coordinates
  /// parse as 0, 0, which is outside.)
  bool get hasValidCoordinates =>
      latitude.isFinite &&
      longitude.isFinite &&
      ServiceArea.containsCoordinates(latitude, longitude);

  TripStop copyWith({
    String? id,
    String? placeName,
    String? description,
    String? timeSlot,
    int? durationMinutes,
    String? travelTimeFromPrevious,
    double? latitude,
    double? longitude,
    String? category,
    String? tip,
    bool? isCompleted,
    String? placeId,
    int? xpReward,
    String? openingHours,
    TripLeg? legFromPrevious,
    String? verifiedPlaceId,
    StopTrust? trust,
    int? entryFeeInr,
  }) {
    return TripStop(
      id: id ?? this.id,
      placeName: placeName ?? this.placeName,
      description: description ?? this.description,
      timeSlot: timeSlot ?? this.timeSlot,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      travelTimeFromPrevious:
          travelTimeFromPrevious ?? this.travelTimeFromPrevious,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      category: category ?? this.category,
      tip: tip ?? this.tip,
      isCompleted: isCompleted ?? this.isCompleted,
      placeId: placeId ?? this.placeId,
      xpReward: xpReward ?? this.xpReward,
      openingHours: openingHours ?? this.openingHours,
      legFromPrevious: legFromPrevious ?? this.legFromPrevious,
      verifiedPlaceId: verifiedPlaceId ?? this.verifiedPlaceId,
      trust: trust ?? this.trust,
      entryFeeInr: entryFeeInr ?? this.entryFeeInr,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'placeName': placeName,
    'description': description,
    'timeSlot': timeSlot,
    'durationMinutes': durationMinutes,
    'travelTimeFromPrevious': travelTimeFromPrevious,
    'latitude': latitude,
    'longitude': longitude,
    'category': category,
    'tip': tip,
    'isCompleted': isCompleted,
    'placeId': placeId,
    'xpReward': xpReward,
    'openingHours': openingHours,
    'legFromPrevious': legFromPrevious?.toJson(),
    'verifiedPlaceId': verifiedPlaceId,
    'trust': trust?.name,
    'entryFeeInr': entryFeeInr,
  };

  factory TripStop.fromJson(Map<String, dynamic> json) {
    return TripStop(
      id:
          json['id'] as String? ??
          'stop-${DateTime.now().microsecondsSinceEpoch}',
      placeName: json['placeName'] as String? ?? 'Scenic Spot',
      description: json['description'] as String? ?? '',
      timeSlot: json['timeSlot'] as String? ?? 'Morning',
      durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 60,
      travelTimeFromPrevious: json['travelTimeFromPrevious'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0,
      category: json['category'] as String? ?? 'attraction',
      tip: json['tip'] as String?,
      isCompleted: json['isCompleted'] as bool? ?? false,
      placeId: json['placeId'] as String?,
      xpReward: (json['xpReward'] as num?)?.toInt(),
      openingHours: (json['openingHours'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['openingHours'] as String).trim(),
      legFromPrevious: TripLeg.tryParse(json['legFromPrevious']),
      verifiedPlaceId: json['verifiedPlaceId'] as String?,
      trust: StopTrust.parse(json['trust'] as String?),
      entryFeeInr: (json['entryFeeInr'] as num?)?.toInt(),
    );
  }
}

class TripDayPlan {
  const TripDayPlan({
    required this.dayNumber,
    required this.title,
    this.theme,
    required this.stops,
    this.foodSuggestions = const [],
    this.dayTip,
    this.sleepAt,
    this.planB,
  });

  final int dayNumber;
  final String title;
  final String? theme;
  final List<TripStop> stops;
  final List<String> foodSuggestions;
  final String? dayTip;

  /// The town the traveller sleeps in after this day ("Chitkul"), when it
  /// isn't the trip's usual base. Bus advice plans the way back to it, and
  /// the next day starts from it.
  final String? sleepAt;

  /// What to do instead if it rains, the road closes or the bus is missed.
  final String? planB;

  /// The leg into stop [index], if it still follows the stop it was planned
  /// from (see [withLegsAnchored]).
  TripLeg? legInto(int index) {
    if (index < 0 || index >= stops.length) return null;
    final leg = stops[index].legFromPrevious;
    if (leg == null) return null;
    final anchor = index == 0 ? TripLeg.dayStart : stops[index - 1].id;
    return leg.afterStopId == null || leg.afterStopId == anchor ? leg : null;
  }

  /// Ties each stop's leg to the stop before it, so reordering later hides
  /// legs that no longer apply instead of showing the wrong bus.
  TripDayPlan withLegsAnchored() => copyWith(
    stops: [
      for (var i = 0; i < stops.length; i++)
        stops[i].legFromPrevious == null
            ? stops[i]
            : stops[i].copyWith(
                legFromPrevious: stops[i].legFromPrevious!.copyWith(
                  afterStopId: i == 0 ? TripLeg.dayStart : stops[i - 1].id,
                ),
              ),
    ],
  );

  TripDayPlan copyWith({
    int? dayNumber,
    String? title,
    String? theme,
    List<TripStop>? stops,
    List<String>? foodSuggestions,
    String? dayTip,
    String? sleepAt,
    bool clearSleepAt = false,
    String? planB,
  }) {
    return TripDayPlan(
      dayNumber: dayNumber ?? this.dayNumber,
      title: title ?? this.title,
      theme: theme ?? this.theme,
      stops: stops ?? this.stops,
      foodSuggestions: foodSuggestions ?? this.foodSuggestions,
      dayTip: dayTip ?? this.dayTip,
      sleepAt: clearSleepAt ? null : sleepAt ?? this.sleepAt,
      planB: planB ?? this.planB,
    );
  }

  Map<String, dynamic> toJson() => {
    'dayNumber': dayNumber,
    'title': title,
    'theme': theme,
    'stops': stops.map((s) => s.toJson()).toList(),
    'foodSuggestions': foodSuggestions,
    'dayTip': dayTip,
    'sleepAt': sleepAt,
    'planB': planB,
  };

  factory TripDayPlan.fromJson(Map<String, dynamic> json) {
    return TripDayPlan(
      dayNumber: (json['dayNumber'] as num?)?.toInt() ?? 1,
      title: json['title'] as String? ?? 'Day 1 Highlights',
      theme: json['theme'] as String?,
      stops:
          (json['stops'] as List<dynamic>?)
              ?.map((s) => TripStop.fromJson(s as Map<String, dynamic>))
              .toList() ??
          const [],
      foodSuggestions:
          (json['foodSuggestions'] as List<dynamic>?)
              ?.map((f) => f.toString())
              .toList() ??
          const [],
      dayTip: json['dayTip'] as String?,
      sleepAt: (json['sleepAt'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['sleepAt'] as String).trim(),
      planB: (json['planB'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['planB'] as String).trim(),
    );
  }
}

/// What a group tour covers.
enum TourCovers {
  travel('Travel there and back'),
  stay('Hotel stay'),
  localTransport('Sightseeing transport'),
  entries('Entry fees');

  const TourCovers(this.label);
  final String label;
}

/// A group tour for the trip: its price per person (before tax), the tax,
/// what it covers and how many meals it includes.
class TourPackage {
  const TourPackage({
    required this.pricePerPersonInr,
    this.gstPercent = 5,
    this.covers = const {TourCovers.travel, TourCovers.stay, TourCovers.localTransport},
    this.mealsIncluded = 0,
    this.name,
    this.advancePerPersonInr,
  });

  final int pricePerPersonInr;
  final int gstPercent;
  final Set<TourCovers> covers;

  /// Meals in the package over the whole trip (breakfasts, dinners...).
  final int mealsIncluded;

  /// "Arrow Trips", as the traveller calls it.
  final String? name;

  /// The booking amount already paid per person, when they've booked.
  final int? advancePerPersonInr;

  /// What's still to pay per person, after the advance.
  int get leftToPayPerPersonInr =>
      math.max(0, totalPerPersonInr - (advancePerPersonInr ?? 0));

  /// Price with tax, per person.
  int get totalPerPersonInr =>
      (pricePerPersonInr * (100 + gstPercent) / 100).round();

  Map<String, dynamic> toJson() => {
    'price': pricePerPersonInr,
    'gst': gstPercent,
    'covers': [for (final c in covers) c.name],
    'meals': mealsIncluded,
    if (name != null) 'name': name,
    if (advancePerPersonInr != null) 'advance': advancePerPersonInr,
  };

  factory TourPackage.fromJson(Map<String, dynamic> j) => TourPackage(
    pricePerPersonInr: (j['price'] as num?)?.toInt() ?? 0,
    gstPercent: (j['gst'] as num?)?.toInt() ?? 5,
    covers: {
      for (final c in j['covers'] as List<dynamic>? ?? const [])
        for (final v in TourCovers.values)
          if (v.name == c) v,
    },
    mealsIncluded: (j['meals'] as num?)?.toInt() ?? 0,
    name: j['name'] as String?,
    advancePerPersonInr: (j['advance'] as num?)?.toInt(),
  );
}

/// Going in the group's own car: what the drive costs. Every number is the
/// traveller's own (their car's mileage, today's fuel price, the tolls on
/// their route), except the road distance, which comes from the bundled
/// route data when it's known.
class OwnCar {
  const OwnCar({
    this.kmOneWay,
    this.kmPerLitre,
    this.fuelPerLitreInr,
    this.tollsOneWayInr,
    this.parkingPerDayInr,
    this.localKmPerDay,
    this.cars = 1,
  });

  final int? kmOneWay;
  final double? kmPerLitre;
  final int? fuelPerLitreInr;
  final int? tollsOneWayInr;
  final int? parkingPerDayInr;

  /// Driving around at the destination each day.
  final int? localKmPerDay;
  final int cars;

  /// Kilometres driven over a trip of [days] days: there, back and around.
  int totalKm(int days) => 2 * (kmOneWay ?? 0) + days * (localKmPerDay ?? 0);

  /// Fuel for the whole trip and every car, or null without the mileage and
  /// the price (or any distance).
  int? fuelInr(int days) {
    final kmpl = kmPerLitre, price = fuelPerLitreInr;
    final km = totalKm(days);
    if (kmpl == null || kmpl <= 0 || price == null || km == 0) return null;
    return (km / kmpl * price * cars).round();
  }

  Map<String, dynamic> toJson() => {
    if (kmOneWay != null) 'km': kmOneWay,
    if (kmPerLitre != null) 'kmpl': kmPerLitre,
    if (fuelPerLitreInr != null) 'fuel': fuelPerLitreInr,
    if (tollsOneWayInr != null) 'tolls': tollsOneWayInr,
    if (parkingPerDayInr != null) 'parking': parkingPerDayInr,
    if (localKmPerDay != null) 'localKm': localKmPerDay,
    'cars': cars,
  };

  factory OwnCar.fromJson(Map<String, dynamic> j) => OwnCar(
    kmOneWay: (j['km'] as num?)?.toInt(),
    kmPerLitre: (j['kmpl'] as num?)?.toDouble(),
    fuelPerLitreInr: (j['fuel'] as num?)?.toInt(),
    tollsOneWayInr: (j['tolls'] as num?)?.toInt(),
    parkingPerDayInr: (j['parking'] as num?)?.toInt(),
    localKmPerDay: (j['localKm'] as num?)?.toInt(),
    cars: (j['cars'] as num?)?.toInt() ?? 1,
  );
}

/// Scooters or motorbikes hired at a town for getting around there, as
/// chosen from the bundled rental data: a snapshot, so the budget needs no
/// data file.
class LocalRental {
  const LocalRental({
    required this.town,
    required this.label,
    required this.perDayLow,
    required this.perDayHigh,
    required this.days,
  });

  /// "Manali".
  final String town;

  /// "Scooter (Activa, Access, NTorq)".
  final String label;
  final int perDayLow;
  final int perDayHigh;

  /// Days of hire: the days the trip is based in [town].
  final int days;

  Map<String, dynamic> toJson() => {
    'town': town,
    'label': label,
    'low': perDayLow,
    'high': perDayHigh,
    'days': days,
  };

  static LocalRental? fromJson(Object? json) {
    if (json is! Map) return null;
    final low = (json['low'] as num?)?.toInt();
    final high = (json['high'] as num?)?.toInt();
    if (low == null || high == null) return null;
    return LocalRental(
      town: json['town'] as String? ?? '',
      label: json['label'] as String? ?? 'Scooter',
      perDayLow: low,
      perDayHigh: high,
      days: (json['days'] as num?)?.toInt() ?? 1,
    );
  }
}

class TripPlan {
  const TripPlan({
    required this.id,
    required this.title,
    required this.destination,
    this.cityId,
    required this.daysCount,
    this.companion = TripCompanion.friends,
    this.pace = TripPace.moderate,
    this.walking = WalkingLevel.some,
    this.budget = TripBudget.moderate,
    this.interests = const [],
    this.startDate,
    required this.createdAt,
    required this.days,
    this.overview,
    this.travelingFrom,
    this.travellers,
    this.budgetPerPersonInr,
    this.food,
    this.language,
    this.notInPlan = const [],
    this.packingChecked = const [],
    this.ownerUid,
    this.memberUids = const [],
    this.updatedAt,
    this.cloudSynced = false,
    this.gettingThere = const [],
    this.returnJourney = const [],
    this.roomSharing,
    this.tourPackage,
    this.childAges = const [],
    this.seniors = 0,
    this.ownCar,
    this.localRental,
    this.bufferPercent,
    this.extraPerPersonInr,
    this.groupNames = const [],
    this.expenses = const [],
    this.leaveAfter,
    this.homeBy,
    this.mustVisit = const [],
    this.starters = const [],
    this.meetPlace,
  });

  final String id;
  final String title;
  final String destination;
  final String? cityId;
  final int daysCount;
  final TripCompanion companion;
  final TripPace pace;

  /// How much the traveller likes to walk ([WalkingLevel.walkKm]).
  final WalkingLevel walking;
  final TripBudget budget;
  final List<String> interests;
  final DateTime? startDate;
  final DateTime createdAt;
  final List<TripDayPlan> days;
  final String? overview;
  final String? travelingFrom;

  /// How many people the budget estimate is for; null means the default for
  /// [companion] (see [travellerCount]).
  final int? travellers;

  /// The traveller's own ₹ budget per person for the whole trip, when they
  /// gave one: the estimate says whether the plan fits it.
  final int? budgetPerPersonInr;

  /// What the group eats, when they said.
  final FoodPreference? food;

  /// People to a hotel room (2, 3 or 4); null means two.
  final int? roomSharing;

  /// A group tour the traveller booked or is weighing up: what it costs and
  /// covers, so the budget shows only what's left to pay.
  final TourPackage? tourPackage;

  int get peoplePerRoom => (roomSharing ?? 2).clamp(1, 4);

  /// Ages of the children among [travellerCount] (under 18), when given.
  final List<int> childAges;

  /// People 60 or older among [travellerCount].
  final int seniors;

  /// Grown-ups: everyone who isn't a child.
  int get adults => math.max(travellerCount - childAges.length, 0);

  /// Going in their own car, with what the drive costs; null when not.
  final OwnCar? ownCar;

  /// Scooters or motorbikes hired there instead of cabs; null when not.
  final LocalRental? localRental;

  /// Money kept aside for surprises, as a share of the estimate (0, 10 or
  /// 15); null means 10.
  final int? bufferPercent;
  int get bufferShare => (bufferPercent ?? 10).clamp(0, 50);

  /// Shopping and personal spending per person, as the traveller plans it.
  final int? extraPerPersonInr;

  /// Names for splitting money ("Me", "Rahul"); expenses can add more.
  final List<String> groupNames;

  /// What the group has paid so far, and by whom.
  final List<TripExpense> expenses;

  /// The earliest the traveller can leave home, minutes after midnight;
  /// null for any time.
  final int? leaveAfter;

  /// When the traveller must be home, minutes after midnight of the last
  /// day (past 1440 for the next morning); null for any time.
  final int? homeBy;

  /// Places the traveller said they must see, as they named them.
  final List<String> mustVisit;

  /// Everyone who starts from a different city, the one planning first;
  /// empty when all start from [travelingFrom].
  final List<TripStarter> starters;

  /// Where they come together; [travelingFrom] is then this place, unless
  /// they meet at the destination.
  final MeetPlace? meetPlace;

  /// [leaveAfter] and [homeBy] when they apply to the rides planned: not when
  /// those start in someone else's city.
  int? get rideAfter => meetsAway(starters, meetPlace) ? null : leaveAfter;
  int? get rideHomeBy => meetsAway(starters, meetPlace) ? null : homeBy;

  /// The language the plan was written in: 'en', 'hinglish' or 'hi'.
  final String? language;

  /// Places near the destination the plan doesn't visit, with the reason.
  final List<LeftOutPlace> notInPlan;

  /// Packing checklist items the user has ticked off.
  final List<String> packingChecked;

  /// Who created the trip in the cloud and everyone who may see and edit it
  /// (the owner included). Empty until the trip is first synced while signed
  /// in.
  final String? ownerUid;
  final List<String> memberUids;

  /// When the plan was last changed on any device. On sync the newer copy
  /// wins.
  final DateTime? updatedAt;

  /// Whether this copy has been in the cloud at least once. A synced trip
  /// that's no longer in the cloud was deleted or unshared elsewhere.
  final bool cloudSynced;

  /// The suggested way from [travelingFrom] to the destination (e.g. HRTC
  /// Chandigarh → Reckong Peo, then the shuttle up to Kalpa), and back.
  /// Empty when no timetable covers the route. Saved with the trip so it
  /// works offline in the hills.
  final List<TripLeg> gettingThere;
  final List<TripLeg> returnJourney;

  int get travellerCount =>
      travellers ??
      switch (companion) {
        TripCompanion.solo => 1,
        TripCompanion.couple => 2,
        TripCompanion.friends => 2,
        TripCompanion.family => 4,
      };

  bool get isShared => memberUids.length > 1;

  bool isOwnedBy(String uid) => ownerUid == null || ownerUid == uid;

  DateTime get lastChanged => updatedAt ?? createdAt;

  int get totalStops => days.fold<int>(0, (sum, day) => sum + day.stops.length);

  TripPlan copyWith({
    String? id,
    String? title,
    String? destination,
    String? cityId,
    int? daysCount,
    TripCompanion? companion,
    TripPace? pace,
    WalkingLevel? walking,
    TripBudget? budget,
    List<String>? interests,
    DateTime? startDate,
    DateTime? createdAt,
    List<TripDayPlan>? days,
    String? overview,
    String? travelingFrom,
    int? travellers,
    int? budgetPerPersonInr,
    bool clearBudgetPerPerson = false,
    int? roomSharing,
    TourPackage? tourPackage,
    bool clearTourPackage = false,
    FoodPreference? food,
    String? language,
    List<LeftOutPlace>? notInPlan,
    List<String>? packingChecked,
    String? ownerUid,
    List<String>? memberUids,
    DateTime? updatedAt,
    bool? cloudSynced,
    List<TripLeg>? gettingThere,
    List<TripLeg>? returnJourney,
    List<int>? childAges,
    int? seniors,
    OwnCar? ownCar,
    bool clearOwnCar = false,
    LocalRental? localRental,
    bool clearLocalRental = false,
    int? bufferPercent,
    int? extraPerPersonInr,
    bool clearExtraPerPerson = false,
    List<String>? groupNames,
    List<TripExpense>? expenses,
    int? leaveAfter,
    int? homeBy,
    List<String>? mustVisit,
    List<TripStarter>? starters,
    MeetPlace? meetPlace,
    bool clearMeetPlace = false,
  }) {
    return TripPlan(
      id: id ?? this.id,
      title: title ?? this.title,
      destination: destination ?? this.destination,
      cityId: cityId ?? this.cityId,
      daysCount: daysCount ?? this.daysCount,
      companion: companion ?? this.companion,
      pace: pace ?? this.pace,
      walking: walking ?? this.walking,
      budget: budget ?? this.budget,
      interests: interests ?? this.interests,
      startDate: startDate ?? this.startDate,
      createdAt: createdAt ?? this.createdAt,
      days: days ?? this.days,
      overview: overview ?? this.overview,
      travelingFrom: travelingFrom ?? this.travelingFrom,
      travellers: travellers ?? this.travellers,
      roomSharing: roomSharing ?? this.roomSharing,
      tourPackage: clearTourPackage ? null : tourPackage ?? this.tourPackage,
      budgetPerPersonInr: clearBudgetPerPerson
          ? null
          : budgetPerPersonInr ?? this.budgetPerPersonInr,
      food: food ?? this.food,
      language: language ?? this.language,
      notInPlan: notInPlan ?? this.notInPlan,
      packingChecked: packingChecked ?? this.packingChecked,
      ownerUid: ownerUid ?? this.ownerUid,
      memberUids: memberUids ?? this.memberUids,
      updatedAt: updatedAt ?? this.updatedAt,
      cloudSynced: cloudSynced ?? this.cloudSynced,
      gettingThere: gettingThere ?? this.gettingThere,
      returnJourney: returnJourney ?? this.returnJourney,
      childAges: childAges ?? this.childAges,
      seniors: seniors ?? this.seniors,
      ownCar: clearOwnCar ? null : ownCar ?? this.ownCar,
      localRental: clearLocalRental ? null : localRental ?? this.localRental,
      bufferPercent: bufferPercent ?? this.bufferPercent,
      extraPerPersonInr: clearExtraPerPerson
          ? null
          : extraPerPersonInr ?? this.extraPerPersonInr,
      groupNames: groupNames ?? this.groupNames,
      expenses: expenses ?? this.expenses,
      leaveAfter: leaveAfter ?? this.leaveAfter,
      homeBy: homeBy ?? this.homeBy,
      mustVisit: mustVisit ?? this.mustVisit,
      starters: starters ?? this.starters,
      meetPlace: clearMeetPlace ? null : meetPlace ?? this.meetPlace,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'destination': destination,
    'cityId': cityId,
    'daysCount': daysCount,
    'companion': companion.name,
    'pace': pace.name,
    'walking': walking.name,
    'budget': budget.name,
    'interests': interests,
    'startDate': startDate?.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'days': days.map((d) => d.toJson()).toList(),
    'overview': overview,
    'travelingFrom': travelingFrom,
    'travellers': travellers,
    'budgetPerPersonInr': budgetPerPersonInr,
    'roomSharing': roomSharing,
    'tourPackage': tourPackage?.toJson(),
    'food': food?.name,
    'language': language,
    if (notInPlan.isNotEmpty)
      'notInPlan': [for (final p in notInPlan) p.toJson()],
    'packingChecked': packingChecked,
    'ownerUid': ownerUid,
    'memberUids': memberUids,
    'updatedAt': updatedAt?.toIso8601String(),
    'cloudSynced': cloudSynced,
    'gettingThere': [for (final l in gettingThere) l.toJson()],
    'returnJourney': [for (final l in returnJourney) l.toJson()],
    'childAges': childAges,
    'seniors': seniors,
    'ownCar': ownCar?.toJson(),
    'localRental': localRental?.toJson(),
    'bufferPercent': bufferPercent,
    'extraPerPersonInr': extraPerPersonInr,
    'groupNames': groupNames,
    'expenses': [for (final e in expenses) e.toJson()],
    if (leaveAfter != null) 'leaveAfter': leaveAfter,
    if (homeBy != null) 'homeBy': homeBy,
    if (mustVisit.isNotEmpty) 'mustVisit': mustVisit,
    if (starters.isNotEmpty)
      'starters': [for (final s in starters) s.toJson()],
    if (meetPlace != null) 'meetPlace': meetPlace!.toJson(),
  };

  factory TripPlan.fromJson(Map<String, dynamic> json) {
    return TripPlan(
      id: json['id'] as String,
      title: json['title'] as String? ?? 'Trip Itinerary',
      destination: json['destination'] as String? ?? 'India',
      cityId: json['cityId'] as String?,
      daysCount: (json['daysCount'] as num?)?.toInt() ?? 1,
      companion: TripCompanion.values.firstWhere(
        (c) => c.name == json['companion'],
        orElse: () => TripCompanion.friends,
      ),
      pace: TripPace.values.firstWhere(
        (p) => p.name == json['pace'],
        orElse: () => TripPace.moderate,
      ),
      walking: WalkingLevel.parse(json['walking'] as String?),
      budget: TripBudget.values.firstWhere(
        (b) => b.name == json['budget'],
        orElse: () => TripBudget.moderate,
      ),
      interests:
          (json['interests'] as List<dynamic>?)
              ?.map((i) => i.toString())
              .toList() ??
          const [],
      startDate: json['startDate'] != null
          ? DateTime.tryParse(json['startDate'] as String)
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
      days:
          (json['days'] as List<dynamic>?)
              ?.map((d) => TripDayPlan.fromJson(d as Map<String, dynamic>))
              .toList() ??
          const [],
      overview: json['overview'] as String?,
      travelingFrom: json['travelingFrom'] as String?,
      travellers: (json['travellers'] as num?)?.toInt(),
      budgetPerPersonInr: (json['budgetPerPersonInr'] as num?)?.toInt(),
      roomSharing: (json['roomSharing'] as num?)?.toInt(),
      tourPackage: json['tourPackage'] is Map
          ? TourPackage.fromJson(
              (json['tourPackage'] as Map).cast<String, dynamic>(),
            )
          : null,
      food: FoodPreference.parse(json['food'] as String?),
      language: json['language'] as String?,
      notInPlan: [
        for (final p in json['notInPlan'] as List<dynamic>? ?? const [])
          if (p is Map<String, dynamic>) LeftOutPlace.fromJson(p),
      ],
      packingChecked:
          (json['packingChecked'] as List<dynamic>?)
              ?.map((i) => i.toString())
              .toList() ??
          const [],
      ownerUid: json['ownerUid'] as String?,
      memberUids:
          (json['memberUids'] as List<dynamic>?)
              ?.map((i) => i.toString())
              .toList() ??
          const [],
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String)
          : null,
      cloudSynced: json['cloudSynced'] as bool? ?? false,
      gettingThere: TripLeg.listFromJson(json['gettingThere']),
      returnJourney: TripLeg.listFromJson(json['returnJourney']),
      childAges: [
        for (final a in json['childAges'] as List<dynamic>? ?? const [])
          if (a is num) a.toInt(),
      ],
      seniors: (json['seniors'] as num?)?.toInt() ?? 0,
      ownCar: json['ownCar'] is Map
          ? OwnCar.fromJson((json['ownCar'] as Map).cast<String, dynamic>())
          : null,
      localRental: LocalRental.fromJson(json['localRental']),
      bufferPercent: (json['bufferPercent'] as num?)?.toInt(),
      extraPerPersonInr: (json['extraPerPersonInr'] as num?)?.toInt(),
      groupNames: [
        for (final n in json['groupNames'] as List<dynamic>? ?? const [])
          n.toString(),
      ],
      expenses: TripExpense.listFromJson(json['expenses']),
      leaveAfter: (json['leaveAfter'] as num?)?.toInt(),
      homeBy: (json['homeBy'] as num?)?.toInt(),
      mustVisit: [
        for (final n in json['mustVisit'] as List<dynamic>? ?? const [])
          n.toString(),
      ],
      starters: TripStarter.listFromJson(json['starters']),
      meetPlace: MeetPlace.fromJson(json['meetPlace']),
    );
  }
}
