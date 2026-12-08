import 'package:latlong2/latlong.dart';

import '../../explore/domain/city.dart';
import '../../tracking/data/adventure_repository.dart';
import 'passport_check_in.dart';
import 'passport_event.dart';
import 'passport_spot.dart';

/// A visit counts toward a city's stamp when it is this close to the city.
const stampCityRadiusKm = 40.0;

/// The visa a city stamp shows.
enum VisaType {
  /// One trip there.
  tourist,

  /// Trips there on two or more different trips.
  resident,

  /// Most of the city's spots collected (see [PassportCatalog.explorerShare]).
  explorer;

  String get label => switch (this) {
    VisaType.tourist => 'Tourist visa',
    VisaType.resident => 'Resident visa',
    VisaType.explorer => 'Explorer visa',
  };

  /// The word printed on the stamp.
  String get stampWord => switch (this) {
    VisaType.tourist => 'TOURIST',
    VisaType.resident => 'RESIDENT',
    VisaType.explorer => 'EXPLORER',
  };
}

/// A spot's small seal, earned the first time a counted trip reached it.
class SpotStamp {
  const SpotStamp({
    required this.spot,
    required this.earnedAt,
    this.method = CheckInMethod.gps,
  });

  final PassportSpot spot;
  final DateTime earnedAt;

  /// The strongest way it was verified: a QR or NFC check-in on site beats
  /// GPS alone.
  final CheckInMethod method;
}

/// A city's passport stamp (the main visa): earned the first time a counted
/// trip reached a place in or near it, or any of its spots.
class PassportStamp {
  const PassportStamp({
    required this.city,
    required this.serial,
    required this.earnedAt,
    required this.placeNames,
    this.spots = const [],
    this.spotStamps = const [],
    this.eventStamps = const [],
    this.events = const [],
    this.tripCount = 1,
    this.rarity = StampRarity.common,
    this.explorerShare = defaultExplorerShare,
  });

  final City city;

  /// 1 for the first city stamped, 2 for the second, and so on.
  final int serial;

  /// When the first place there was reached.
  final DateTime earnedAt;

  /// Different places reached there, first first.
  final List<String> placeNames;

  /// Every spot the passport lists for this city, collected or not.
  final List<PassportSpot> spots;

  /// The spots collected, first first.
  final List<SpotStamp> spotStamps;

  /// Seasonal and festival stamps earned here, first first.
  final List<EventStamp> eventStamps;

  /// Every event the passport lists for this city, earned or not.
  final List<PassportEvent> events;

  /// Different counted trips that reached this city.
  final int tripCount;
  final StampRarity rarity;
  final double explorerShare;

  /// "No. 003".
  String get serialLabel => 'No. ${serial.toString().padLeft(3, '0')}';

  /// Spots needed for the Explorer visa; 0 when the city lists none.
  int get spotsNeededForExplorer {
    if (spots.isEmpty) return 0;
    // The epsilon keeps 10 × 0.7 at 7, not 7.000000000000001 → 8.
    final needed = (spots.length * explorerShare - 1e-9).ceil();
    return needed < 1 ? 1 : needed;
  }

  bool get isExplorer =>
      spots.isNotEmpty && spotStamps.length >= spotsNeededForExplorer;

  VisaType get visaType => isExplorer
      ? VisaType.explorer
      : tripCount >= 2
      ? VisaType.resident
      : VisaType.tourist;

  /// "5 / 12 spots", or null when the city lists no spots.
  String? get spotProgressLabel =>
      spots.isEmpty ? null : '${spotStamps.length} / ${spots.length} spots';

  /// The seal for [spotId], or null if it isn't collected yet.
  SpotStamp? stampFor(String spotId) {
    for (final stamp in spotStamps) {
      if (stamp.spot.id == spotId) return stamp;
    }
    return null;
  }

  EventStamp? eventStampFor(String eventId) {
    for (final stamp in eventStamps) {
      if (stamp.event.id == eventId) return stamp;
    }
    return null;
  }
}

/// One place reached, from a counted trip or a check-in.
typedef _Visit = ({
  LatLng at,
  String name,
  DateTime when,
  String trip,
  CheckInMethod method,
  PassportSpot? spot,
});

class _CityEntry {
  _CityEntry(this.city, this.first);

  final City city;
  final DateTime first;
  final names = <String>[];
  final trips = <String>{};
  final spots = <String, SpotStamp>{};
  final events = <String, EventStamp>{};
}

/// One stamp per city, in the order they were earned.
///
/// A visit inside a spot's geofence (or named like it, close by) earns that
/// spot's seal and its city's stamp, however far the spot is from the
/// city's centre. Any other visit goes to its nearest city within
/// [stampCityRadiusKm]; a visit far from every city earns nothing.
/// [checkIns] (QR or NFC at partner spots) count like visits to their spot,
/// each day as its own trip. A visit to a city while one of its events is
/// on earns that event's stamp.
List<PassportStamp> buildStamps(
  List<PlaceVisit> visits,
  List<City> cities, {
  PassportCatalog catalog = PassportCatalog.empty,
  List<SpotCheckIn> checkIns = const [],
}) {
  if (cities.isEmpty) return const [];
  const distance = Distance();
  final cityById = {for (final city in cities) city.id: city};
  final byCity = <String, _CityEntry>{};

  final all = <_Visit>[
    for (final visit in visits)
      (
        at: LatLng(visit.latitude, visit.longitude),
        name: visit.name,
        when: visit.reachedAt,
        trip: visit.adventureId,
        method: CheckInMethod.gps,
        spot: null,
      ),
    for (final checkIn in checkIns)
      if (catalog.spotById(checkIn.spotId) case final spot?)
        (
          at: spot.location,
          name: spot.name,
          when: checkIn.at,
          trip: 'check-in ${checkIn.at.year}-${checkIn.at.month}-'
              '${checkIn.at.day}',
          method: checkIn.method,
          spot: spot,
        ),
  ]..sort((a, b) => a.when.compareTo(b.when));

  for (final visit in all) {
    final spot = visit.spot ?? resolveSpot(visit.at, visit.name, catalog.spots);
    var city = spot == null ? null : cityById[spot.cityId];

    if (city == null) {
      var best = double.infinity;
      for (final candidate in cities) {
        final km = distance(visit.at, candidate.location) / 1000;
        if (km < best) {
          best = km;
          city = candidate;
        }
      }
      if (best > stampCityRadiusKm) city = null;
    }
    if (city == null) continue;

    final entry = byCity.putIfAbsent(
      city.id,
      () => _CityEntry(city!, visit.when),
    );
    if (!entry.names.contains(visit.name)) entry.names.add(visit.name);
    entry.trips.add(visit.trip);
    if (spot != null && spot.cityId == city.id) {
      final earned = entry.spots[spot.id];
      if (earned == null) {
        entry.spots[spot.id] = SpotStamp(
          spot: spot,
          earnedAt: visit.when,
          method: visit.method,
        );
      } else if (earned.method == CheckInMethod.gps &&
          visit.method != CheckInMethod.gps) {
        entry.spots[spot.id] = SpotStamp(
          spot: spot,
          earnedAt: earned.earnedAt,
          method: visit.method,
        );
      }
    }
    for (final event in catalog.eventsOf(city.id)) {
      if (event.isOn(visit.when)) {
        entry.events.putIfAbsent(
          event.id,
          () => EventStamp(event: event, earnedAt: visit.when),
        );
      }
    }
  }

  final entries = byCity.values.toList()
    ..sort((a, b) => a.first.compareTo(b.first));
  return [
    for (var i = 0; i < entries.length; i++)
      PassportStamp(
        city: entries[i].city,
        serial: i + 1,
        earnedAt: entries[i].first,
        placeNames: List.unmodifiable(entries[i].names),
        spots: catalog.spotsOf(entries[i].city.id),
        spotStamps: List.unmodifiable(entries[i].spots.values),
        eventStamps: List.unmodifiable(entries[i].events.values),
        events: catalog.eventsOf(entries[i].city.id),
        tripCount: entries[i].trips.length,
        rarity: catalog.rarityOfCity(entries[i].city.id),
        explorerShare: catalog.explorerShare,
      ),
  ];
}
