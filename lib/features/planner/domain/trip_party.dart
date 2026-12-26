import 'package:latlong2/latlong.dart';

// Who starts from where, and where they meet. Saved with the trip.

/// One person (or a few together) and the city they start from.
class TripStarter {
  const TripStarter({
    required this.city,
    this.name,
    this.latitude,
    this.longitude,
  });

  /// "Rahul"; null shows the city instead.
  final String? name;
  final String city;

  /// Where [city] is, once found.
  final double? latitude;
  final double? longitude;

  LatLng? get at => latitude == null || longitude == null
      ? null
      : LatLng(latitude!, longitude!);

  /// "Rahul (Mumbai)" or "Mumbai".
  String get label => name == null || name!.isEmpty ? city : '$name ($city)';

  TripStarter copyWith({String? name, String? city, LatLng? at}) => TripStarter(
    name: name ?? this.name,
    city: city ?? this.city,
    latitude: at?.latitude ?? latitude,
    longitude: at?.longitude ?? longitude,
  );

  Map<String, dynamic> toJson() => {
    if (name != null) 'name': name,
    'city': city,
    if (latitude != null) 'lat': latitude,
    if (longitude != null) 'lng': longitude,
  };

  static List<TripStarter> listFromJson(Object? json) => [
    for (final s in json is List ? json : const [])
      if (s is Map && s['city'] is String)
        TripStarter(
          name: s['name'] as String?,
          city: s['city'] as String,
          latitude: (s['lat'] as num?)?.toDouble(),
          longitude: (s['lng'] as num?)?.toDouble(),
        ),
  ];
}

/// Where everyone comes together.
class MeetPlace {
  const MeetPlace({
    required this.name,
    required this.latitude,
    required this.longitude,
  });

  final String name;
  final double latitude;
  final double longitude;

  LatLng get at => LatLng(latitude, longitude);

  Map<String, dynamic> toJson() => {
    'name': name,
    'lat': latitude,
    'lng': longitude,
  };

  static MeetPlace? fromJson(Object? json) =>
      json is Map &&
          json['name'] is String &&
          json['lat'] is num &&
          json['lng'] is num
      ? MeetPlace(
          name: json['name'] as String,
          latitude: (json['lat'] as num).toDouble(),
          longitude: (json['lng'] as num).toDouble(),
        )
      : null;
}

/// Whether [starters] meet somewhere other than where the first of them (the
/// one planning) lives: the rides planned from [meet] then aren't from home,
/// so "leave home after" and "home by" don't apply to them.
bool meetsAway(List<TripStarter> starters, MeetPlace? meet) =>
    meet != null &&
    starters.isNotEmpty &&
    starters.first.city.trim().toLowerCase() != meet.name.trim().toLowerCase();
