/// How hard a trek is, as the guides grade it.
enum TrekDifficulty {
  easy('Easy'),
  moderate('Moderate'),
  difficult('Difficult');

  const TrekDifficulty(this.label);
  final String label;

  static TrekDifficulty parse(String? v) => values.firstWhere(
    (d) => d.name == v,
    orElse: () => TrekDifficulty.moderate,
  );
}

/// Whether to go with a guide.
enum TrekGuide {
  notNeeded('No guide needed'),
  recommended('A local guide helps'),
  needed('Go with a guide or a registered group');

  const TrekGuide(this.label);
  final String label;

  static TrekGuide parse(String? v) =>
      values.firstWhere((g) => g.name == v, orElse: () => TrekGuide.recommended);
}

/// A trek from the bundled data, with its sources. Numbers are ranges,
/// because guides disagree.
class VerifiedTrek {
  const VerifiedTrek({
    required this.id,
    required this.name,
    required this.nearTown,
    required this.start,
    required this.km,
    this.kmTotal = false,
    this.hoursUp,
    required this.days,
    this.startAltitudeM,
    required this.maxAltitudeM,
    required this.difficulty,
    required this.bestMonths,
    required this.guide,
    this.stay,
    this.tip,
    required this.source,
    this.approximate = true,
  });

  final String id;
  final String name;

  /// The transit stop the trek starts near ("sangla").
  final String nearTown;

  /// Where the walk starts, in words.
  final String start;

  /// Kilometres, low and high: one way, or the whole circuit when
  /// [kmTotal].
  final (int, int) km;
  final bool kmTotal;

  /// Hours of walking up, low and high, when the guides give them.
  final (int, int)? hoursUp;

  /// Days on the trail, low and high (1 = a day hike).
  final (int, int) days;
  final int? startAltitudeM;
  final int maxAltitudeM;
  final TrekDifficulty difficulty;
  final List<int> bestMonths;
  final TrekGuide guide;
  final String? stay;
  final String? tip;
  final String source;
  final bool approximate;

  bool inSeason(int month) => bestMonths.contains(month);

  static String _range((int, int) r) =>
      r.$1 == r.$2 ? '${r.$1}' : '${r.$1}–${r.$2}';

  /// "7 km one way · 3–5 h up · up to 2,870 m".
  String get summary => [
    '${_range(km)} km ${kmTotal ? 'in all' : 'one way'}',
    if (hoursUp case final h?) '${_range(h)} h up',
    if (days.$2 > 1) '${_range(days)} days',
    'up to ${_thousands(maxAltitudeM)} m',
  ].join(' · ');

  static String _thousands(int v) {
    final s = '$v';
    return s.length <= 3 ? s : '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}';
  }

  static (int, int)? _pair(Object? v) {
    if (v is! List || v.length != 2) return null;
    final a = v[0], b = v[1];
    if (a is! num || b is! num) return null;
    return (a.toInt(), b.toInt());
  }

  static VerifiedTrek? fromJson(Map<String, dynamic> j) {
    final km = _pair(j['km']);
    final days = _pair(j['days']);
    final max = (j['maxAltitudeM'] as num?)?.toInt();
    if (km == null || days == null || max == null) return null;
    return VerifiedTrek(
      id: j['id'] as String,
      name: j['name'] as String,
      nearTown: j['nearTown'] as String,
      start: j['start'] as String? ?? '',
      km: km,
      kmTotal: j['kmIs'] == 'total',
      hoursUp: _pair(j['hoursUp']),
      days: days,
      startAltitudeM: (j['startAltitudeM'] as num?)?.toInt(),
      maxAltitudeM: max,
      difficulty: TrekDifficulty.parse(j['difficulty'] as String?),
      bestMonths: [
        for (final m in j['bestMonths'] as List<dynamic>? ?? const [])
          if (m is num) m.toInt(),
      ],
      guide: TrekGuide.parse(j['guide'] as String?),
      stay: j['stay'] as String?,
      tip: j['tip'] as String?,
      source: j['source'] as String? ?? '',
      approximate: j['approximate'] as bool? ?? true,
    );
  }
}

class TrekCatalog {
  const TrekCatalog(this.treks, {this.checkedOn, this.disclaimer});
  const TrekCatalog.empty() : treks = const [], checkedOn = null, disclaimer = null;

  final List<VerifiedTrek> treks;
  final String? checkedOn;
  final String? disclaimer;

  factory TrekCatalog.fromJson(Map<String, dynamic> j) => TrekCatalog(
    [
      for (final t in j['treks'] as List<dynamic>? ?? const [])
        if (t is Map<String, dynamic>)
          if (VerifiedTrek.fromJson(t) case final trek?) trek,
    ],
    checkedOn: j['checkedOn'] as String?,
    disclaimer: j['disclaimer'] as String?,
  );

  /// Treks that start near any of [towns] (transit stop ids).
  List<VerifiedTrek> near(Iterable<String> towns) {
    final set = towns.toSet();
    return [
      for (final t in treks)
        if (set.contains(t.nearTown)) t,
    ];
  }
}
