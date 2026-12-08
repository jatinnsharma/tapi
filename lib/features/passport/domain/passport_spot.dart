import 'package:latlong2/latlong.dart';

import 'passport_event.dart';

/// Share of a city's spots that upgrades its stamp to an Explorer visa.
const defaultExplorerShare = 0.7;

/// Spot geofences are 50 to 200 m.
const minSpotRadiusM = 50.0;
const maxSpotRadiusM = 200.0;

/// A visit named like a spot counts for it this far away, because place
/// coordinates from different maps rarely agree to the metre.
const spotNameMatchMaxMeters = 2000.0;

/// How rare a stamp is.
enum StampRarity {
  common,
  rare,
  legendary;

  static StampRarity parse(String? value) => switch (value) {
    'rare' => StampRarity.rare,
    'legendary' => StampRarity.legendary,
    _ => StampRarity.common,
  };

  String get label => switch (this) {
    StampRarity.common => 'Common',
    StampRarity.rare => 'Rare',
    StampRarity.legendary => 'Legendary',
  };
}

/// A sub-place inside a city (a ghat, a temple, a fort): the small seals
/// around a city's main stamp. Country → state → city → spot.
class PassportSpot {
  const PassportSpot({
    required this.id,
    required this.cityId,
    required this.name,
    required this.kind,
    required this.latitude,
    required this.longitude,
    this.radiusM = 150,
    this.rarity = StampRarity.common,
    this.aliases = const [],
    this.checkInKeySha256,
  });

  final String id;

  /// The parent city (an id in `india_cities.json`).
  final String cityId;
  final String name;

  /// ghat, temple, fort, palace, tomb, garden, observatory, village, lake…
  final String kind;
  final double latitude;
  final double longitude;

  /// Geofence radius in metres, 50 to 200.
  final double radiusM;
  final StampRarity rarity;

  /// Other names people (and maps) use for it.
  final List<String> aliases;

  /// Partner spots only: SHA-256 of "<id>:<key>" for the QR code or NFC tag
  /// on site (see `checkInKeyHash`). Null where there is no check-in.
  final String? checkInKeySha256;

  bool get hasCheckIn => checkInKeySha256 != null;

  LatLng get location => LatLng(latitude, longitude);

  /// Whether [placeName] is this spot's name or one of its aliases,
  /// ignoring case and punctuation.
  bool matchesName(String placeName) {
    final wanted = normalizePlaceName(placeName);
    if (wanted.isEmpty) return false;
    if (normalizePlaceName(name) == wanted) return true;
    return aliases.any((alias) => normalizePlaceName(alias) == wanted);
  }

  factory PassportSpot.fromJson(Map<String, dynamic> json) => PassportSpot(
    id: json['id'] as String,
    cityId: json['cityId'] as String,
    name: json['name'] as String,
    kind: json['kind'] as String? ?? 'spot',
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    radiusM: ((json['radiusM'] as num?)?.toDouble() ?? 150).clamp(
      minSpotRadiusM,
      maxSpotRadiusM,
    ),
    rarity: StampRarity.parse(json['rarity'] as String?),
    aliases: [
      for (final alias in json['aliases'] as List<dynamic>? ?? const [])
        alias as String,
    ],
    checkInKeySha256: json['checkInKeySha256'] as String?,
  );
}

/// "Dashashwamedh  Ghat!" → "dashashwamedh ghat".
String normalizePlaceName(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Every spot the passport knows, and the rules for completing a city.
class PassportCatalog {
  const PassportCatalog({
    this.spots = const [],
    this.explorerShare = defaultExplorerShare,
    this.cityRarity = const {},
    this.events = const [],
  });

  static const empty = PassportCatalog();

  final List<PassportSpot> spots;

  /// Share of a city's spots needed for its Explorer visa (0.7 = 70%).
  final double explorerShare;

  /// Rarity of a city stamp, by city id; cities not listed are common.
  final Map<String, StampRarity> cityRarity;

  /// Seasonal and festival stamps.
  final List<PassportEvent> events;

  List<PassportEvent> eventsOf(String cityId) => [
    for (final event in events)
      if (event.cityId == cityId) event,
  ];

  PassportSpot? spotById(String id) {
    for (final spot in spots) {
      if (spot.id == id) return spot;
    }
    return null;
  }

  List<PassportSpot> spotsOf(String cityId) => [
    for (final spot in spots)
      if (spot.cityId == cityId) spot,
  ];

  StampRarity rarityOfCity(String cityId) =>
      cityRarity[cityId] ?? StampRarity.common;

  factory PassportCatalog.fromJson(Map<String, dynamic> json) {
    final share = (json['explorerShare'] as num?)?.toDouble();
    final rarities = json['cityRarity'] as Map<String, dynamic>? ?? const {};
    return PassportCatalog(
      spots: [
        for (final spot in json['spots'] as List<dynamic>? ?? const [])
          PassportSpot.fromJson(spot as Map<String, dynamic>),
      ],
      explorerShare: share == null || share <= 0 || share > 1
          ? defaultExplorerShare
          : share,
      cityRarity: {
        for (final entry in rarities.entries)
          entry.key: StampRarity.parse(entry.value as String?),
      },
      events: [
        for (final event in json['events'] as List<dynamic>? ?? const [])
          PassportEvent.fromJson(event as Map<String, dynamic>),
      ],
    );
  }
}

/// The spots a visit to [name] at [at] could be for, nearest first. A spot
/// named like the visit within [spotNameMatchMaxMeters] settles it alone;
/// otherwise every spot whose geofence the visit is inside. More than one
/// means overlapping geofences (neighbouring ghats): ask the user.
List<PassportSpot> spotCandidates(
  LatLng at,
  String name,
  List<PassportSpot> spots,
) {
  const distance = Distance();
  final inside = <({PassportSpot spot, double meters})>[];
  PassportSpot? named;
  var namedMeters = double.infinity;
  for (final spot in spots) {
    final meters = distance(at, spot.location);
    if (meters <= spotNameMatchMaxMeters &&
        spot.matchesName(name) &&
        meters < namedMeters) {
      named = spot;
      namedMeters = meters;
    }
    if (meters <= spot.radiusM) inside.add((spot: spot, meters: meters));
  }
  if (named != null) return [named];
  inside.sort((a, b) => a.meters.compareTo(b.meters));
  return [for (final candidate in inside) candidate.spot];
}

/// The spot a visit to [name] at [at] stamps, or null: the only candidate,
/// or the nearest where geofences overlap (see [spotCandidates]).
PassportSpot? resolveSpot(LatLng at, String name, List<PassportSpot> spots) {
  final candidates = spotCandidates(at, name, spots);
  return candidates.isEmpty ? null : candidates.first;
}
