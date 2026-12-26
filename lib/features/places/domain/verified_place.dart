import 'package:latlong2/latlong.dart';

/// How sure the app is about a stop: from the verified place data, from
/// it but with approximate details, a place on the open map (OpenStreetMap
/// or Wikipedia) the app's data doesn't have, or an AI suggestion nobody
/// checked.
enum StopTrust {
  verified('Verified'),
  approximate('Approximate'),
  map('On the map'),
  ai('AI suggestion');

  const StopTrust(this.label);
  final String label;

  static StopTrust? parse(String? raw) {
    for (final t in StopTrust.values) {
      if (t.name == raw) return t;
    }
    return null;
  }
}

/// A place checked against public sources: where it is, when it's open,
/// what it costs, how long people spend there.
class VerifiedPlace {
  const VerifiedPlace({
    required this.id,
    required this.name,
    required this.town,
    required this.latitude,
    required this.longitude,
    required this.category,
    this.aliases = const [],
    this.altitudeM,
    this.openingHours,
    this.entryFeeInr,
    this.visitMinutes,
    this.bestMonths = const {},
    this.indoor = false,
    this.priority = 2,
    this.tip,
    this.permit,
    this.winterRisk,
    this.bookAhead,
    this.access,
    this.source,
    this.approximate = true,
  });

  final String id;
  final String name;

  /// The timetable stop it's next to ("kalpa"), for buses and stays.
  final String town;
  final double latitude;
  final double longitude;
  final String category;
  final List<String> aliases;
  final int? altitudeM;

  /// OpenStreetMap format: "Mo-Su 06:00-18:00", "24/7".
  final String? openingHours;
  final int? entryFeeInr;
  final int? visitMinutes;
  final Set<int> bestMonths;

  /// Under a roof: a Plan B for rain or snow.
  final bool indoor;

  /// 1 = a highlight, 3 = nice if there's time. The feasibility check drops
  /// the highest number first.
  final int priority;
  final String? tip;

  /// Who needs a permit and where to get it.
  final String? permit;

  /// What winter does to it ("snow can close the road December to March").
  final String? winterRisk;

  /// What to book before going, and where ("Sugam Darshan on
  /// shrikashivishwanath.org"), when the place has something to book.
  final String? bookAhead;

  /// Steps, slopes, ramps and wheelchairs: what getting around it is like
  /// for elders, small kids and wheelchair users.
  final String? access;
  final String? source;
  final bool approximate;

  LatLng get location => LatLng(latitude, longitude);

  StopTrust get trust => approximate ? StopTrust.approximate : StopTrust.verified;

  /// Months (1–12) the road or place is at risk in winter.
  static const winterMonths = {12, 1, 2, 3};

  bool riskyIn(int month) => winterRisk != null && winterMonths.contains(month);

  factory VerifiedPlace.fromJson(Map<String, dynamic> json) => VerifiedPlace(
    id: json['id'] as String,
    name: json['name'] as String,
    town: json['town'] as String? ?? '',
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    category: json['category'] as String? ?? 'place',
    aliases: [
      for (final a in json['aliases'] as List<dynamic>? ?? const [])
        a.toString().toLowerCase(),
    ],
    altitudeM: (json['altitudeM'] as num?)?.toInt(),
    openingHours: json['openingHours'] as String?,
    entryFeeInr: (json['entryFeeInr'] as num?)?.toInt(),
    visitMinutes: (json['visitMinutes'] as num?)?.toInt(),
    bestMonths: {
      for (final m in json['bestMonths'] as List<dynamic>? ?? const [])
        (m as num).toInt(),
    },
    indoor: json['indoor'] as bool? ?? false,
    priority: (json['priority'] as num?)?.toInt() ?? 2,
    tip: json['tip'] as String?,
    permit: json['permit'] as String?,
    winterRisk: json['winterRisk'] as String?,
    bookAhead: json['bookAhead'] as String?,
    access: json['access'] as String?,
    source: json['source'] as String?,
    approximate: json['approximate'] as bool? ?? true,
  );
}

/// The verified places, with matching for the AI's stop names.
class PlaceCatalog {
  PlaceCatalog(this.places, {this.checkedOn, this.disclaimer});

  factory PlaceCatalog.empty() => PlaceCatalog(const []);

  factory PlaceCatalog.fromJson(Map<String, dynamic> json) => PlaceCatalog(
    [
      for (final p in json['places'] as List<dynamic>? ?? const [])
        VerifiedPlace.fromJson(p as Map<String, dynamic>),
    ],
    checkedOn: json['checkedOn'] as String?,
    disclaimer: json['disclaimer'] as String?,
  );

  final List<VerifiedPlace> places;
  final String? checkedOn;
  final String? disclaimer;

  static const Distance _distance = Distance();

  bool get isEmpty => places.isEmpty;

  VerifiedPlace? byId(String? id) {
    if (id == null) return null;
    for (final p in places) {
      if (p.id == id) return p;
    }
    return null;
  }

  static String normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .replaceAll(RegExp(r'\b(the|of|ji|shri|shree|sri)\b'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// The place a stop is: same name or alias (or one containing the other,
  /// for "Kamru Fort, Sangla" and the like) within [maxKm] of [near] when a
  /// position is known. Without a name match, a place within 150 m of
  /// [near] counts as the same.
  VerifiedPlace? match(String name, {LatLng? near, double maxKm = 3}) {
    final q = normalize(name);
    bool close(VerifiedPlace p) =>
        near == null || _distance(near, p.location) <= maxKm * 1000;

    VerifiedPlace? best;
    var bestScore = 0;
    for (final p in places) {
      if (!close(p)) continue;
      for (final n in [p.name, ...p.aliases].map(normalize)) {
        if (n.isEmpty) continue;
        // Exact beats contained; among those, the longer name is the more
        // specific ("mathi temple chitkul" is the temple, not the village).
        final tier = n == q
            ? 3
            : (n.length >= 5 && (' $q '.contains(' $n ') || ' $n '.contains(' $q ')))
            ? 2
            : 0;
        final score = tier == 0 ? 0 : tier * 1000 + n.length;
        if (score > bestScore) {
          best = p;
          bestScore = score;
        }
      }
    }
    if (best != null) return best;

    if (near == null) return null;
    VerifiedPlace? closest;
    var closestM = 150.0;
    for (final p in places) {
      final m = _distance(near, p.location);
      if (m <= closestM) {
        closest = p;
        closestM = m;
      }
    }
    return closest;
  }

  /// Places within [km] of [point], highlights first.
  List<VerifiedPlace> near(LatLng point, {double km = 60}) {
    final list = [
      for (final p in places)
        if (_distance(point, p.location) <= km * 1000) p,
    ]..sort((a, b) => a.priority.compareTo(b.priority));
    return list;
  }

  /// One line per place for an AI prompt.
  static String describeForPrompt(VerifiedPlace p) {
    final parts = <String>[
      '${p.name} (${p.category}, ${p.latitude.toStringAsFixed(4)}, ${p.longitude.toStringAsFixed(4)}',
      if (p.altitudeM != null) '${p.altitudeM} m',
      if (p.openingHours != null) 'hours ${p.openingHours}',
      if (p.entryFeeInr != null) p.entryFeeInr == 0 ? 'free' : '₹${p.entryFeeInr}',
      if (p.visitMinutes != null) '~${p.visitMinutes} min',
    ];
    return '- ${parts.join(', ')})';
  }
}
