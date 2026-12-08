import '../../explore/domain/city.dart';
import 'passport_check_in.dart';
import 'passport_event.dart';
import 'passport_spot.dart';
import 'passport_stamp.dart';

/// One city stamp as friends see it, in the footprint doc: ids and dates
/// only. Rebuilt into a [PassportStamp] with the reader's own catalog.
class SharedStamp {
  const SharedStamp({
    required this.cityId,
    required this.earnedAt,
    this.tripCount = 1,
    this.spotIds = const [],
    this.eventIds = const [],
  });

  final String cityId;
  final DateTime earnedAt;
  final int tripCount;
  final List<String> spotIds;
  final List<String> eventIds;

  factory SharedStamp.of(PassportStamp stamp) => SharedStamp(
    cityId: stamp.city.id,
    earnedAt: stamp.earnedAt,
    tripCount: stamp.tripCount,
    spotIds: [for (final spot in stamp.spotStamps) spot.spot.id],
    eventIds: [for (final event in stamp.eventStamps) event.event.id],
  );

  Map<String, Object?> toMap() => {
    'cityId': cityId,
    'earnedAt': earnedAt.toIso8601String(),
    'trips': tripCount,
    'spots': spotIds,
    'events': eventIds,
  };

  /// Null for anything malformed: a friend's doc is never trusted to parse.
  static SharedStamp? fromMap(Object? map) {
    if (map is! Map) return null;
    final cityId = map['cityId'];
    final earnedAt = DateTime.tryParse(map['earnedAt'] as String? ?? '');
    if (cityId is! String || earnedAt == null) return null;
    final trips = map['trips'];
    return SharedStamp(
      cityId: cityId,
      earnedAt: earnedAt,
      tripCount: trips is int && trips > 0 ? trips : 1,
      spotIds: [
        for (final id in map['spots'] as List? ?? const [])
          if (id is String) id,
      ],
      eventIds: [
        for (final id in map['events'] as List? ?? const [])
          if (id is String) id,
      ],
    );
  }
}

/// A friend's passport, rebuilt from what they shared. Cities, spots and
/// events this app doesn't know are left out.
List<PassportStamp> stampsFromShared(
  List<SharedStamp> shared,
  List<City> cities,
  PassportCatalog catalog,
) {
  final cityById = {for (final city in cities) city.id: city};
  final ordered = [
    for (final stamp in shared)
      if (cityById.containsKey(stamp.cityId)) stamp,
  ]..sort((a, b) => a.earnedAt.compareTo(b.earnedAt));

  final seen = <String>{};
  final stamps = <PassportStamp>[];
  for (final stamp in ordered) {
    if (!seen.add(stamp.cityId)) continue;
    final city = cityById[stamp.cityId]!;
    final spots = catalog.spotsOf(city.id);
    final events = catalog.eventsOf(city.id);
    stamps.add(
      PassportStamp(
        city: city,
        serial: stamps.length + 1,
        earnedAt: stamp.earnedAt,
        placeNames: const [],
        spots: spots,
        // Dates of single spots aren't shared: the city's date stands in.
        spotStamps: [
          for (final spot in spots)
            if (stamp.spotIds.contains(spot.id))
              SpotStamp(
                spot: spot,
                earnedAt: stamp.earnedAt,
                method: CheckInMethod.gps,
              ),
        ],
        eventStamps: [
          for (final event in events)
            if (stamp.eventIds.contains(event.id))
              EventStamp(event: event, earnedAt: stamp.earnedAt),
        ],
        events: events,
        tripCount: stamp.tripCount,
        rarity: catalog.rarityOfCity(city.id),
        explorerShare: catalog.explorerShare,
      ),
    );
  }
  return stamps;
}

/// Two passports side by side.
class PassportComparison {
  const PassportComparison({
    required this.both,
    required this.onlyMine,
    required this.onlyTheirs,
    required this.mySpots,
    required this.theirSpots,
  });

  final List<City> both;
  final List<City> onlyMine;
  final List<City> onlyTheirs;
  final int mySpots;
  final int theirSpots;
}

PassportComparison comparePassports(
  List<PassportStamp> mine,
  List<PassportStamp> theirs,
) {
  final myIds = {for (final stamp in mine) stamp.city.id};
  final theirIds = {for (final stamp in theirs) stamp.city.id};
  int spots(List<PassportStamp> stamps) =>
      stamps.fold(0, (n, stamp) => n + stamp.spotStamps.length);
  return PassportComparison(
    both: [
      for (final stamp in mine)
        if (theirIds.contains(stamp.city.id)) stamp.city,
    ],
    onlyMine: [
      for (final stamp in mine)
        if (!theirIds.contains(stamp.city.id)) stamp.city,
    ],
    onlyTheirs: [
      for (final stamp in theirs)
        if (!myIds.contains(stamp.city.id)) stamp.city,
    ],
    mySpots: spots(mine),
    theirSpots: spots(theirs),
  );
}
