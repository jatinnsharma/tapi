/// Scooter and motorbike hire in a town, from the bundled data.
class RentalOption {
  const RentalOption({
    required this.kind,
    required this.label,
    required this.perDayLow,
    required this.perDayHigh,
  });

  /// "scooter" or "motorbike".
  final String kind;

  /// "Scooter (Activa, Access, NTorq)".
  final String label;
  final int perDayLow;
  final int perDayHigh;

  /// Two people to a scooter or motorbike.
  static int vehiclesFor(int people) => (people / 2).ceil();

  static RentalOption? fromJson(Object? json) {
    if (json is! Map) return null;
    final range = json['perDayInr'];
    if (range is! List || range.length != 2) return null;
    final (low, high) = (range[0], range[1]);
    if (low is! num || high is! num) return null;
    return RentalOption(
      kind: json['kind'] as String? ?? 'scooter',
      label: json['label'] as String? ?? 'Scooter',
      perDayLow: low.toInt(),
      perDayHigh: high.toInt(),
    );
  }
}

class TownRentals {
  const TownRentals({
    required this.town,
    required this.options,
    this.notes = const [],
    required this.source,
  });

  /// The timetable stop id ("manali").
  final String town;
  final List<RentalOption> options;
  final List<String> notes;
  final String source;
}

class RentalCatalog {
  const RentalCatalog(this.towns, {this.checkedOn, this.disclaimer});
  const RentalCatalog.empty()
    : towns = const [],
      checkedOn = null,
      disclaimer = null;

  final List<TownRentals> towns;
  final String? checkedOn;
  final String? disclaimer;

  TownRentals? forTown(String? stopId) {
    for (final t in towns) {
      if (t.town == stopId) return t;
    }
    return null;
  }

  factory RentalCatalog.fromJson(Map<String, dynamic> json) => RentalCatalog(
    [
      for (final t in json['towns'] as List<dynamic>? ?? const [])
        if (t is Map && t['town'] is String)
          TownRentals(
            town: t['town'] as String,
            options: [
              for (final o in t['options'] as List<dynamic>? ?? const [])
                ?RentalOption.fromJson(o),
            ],
            notes: [
              for (final n in t['notes'] as List<dynamic>? ?? const [])
                n.toString(),
            ],
            source: t['source'] as String? ?? '',
          ),
    ],
    checkedOn: json['checkedOn'] as String?,
    disclaimer: json['disclaimer'] as String?,
  );
}
