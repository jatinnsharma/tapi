import 'package:latlong2/latlong.dart';

// Which roads and ferries into a place are shut on a date. Leh has no road in
// from outside for months every winter, the Andamans never have one, and the
// Alibaug ferry stops for the monsoon. The list is bundled
// (assets/data/travel_areas.json), each entry with its source, and says
// "check" for the months in which a road opens or shuts.

/// Whether a way in can be used on a date, best first.
enum WayState {
  open,

  /// Open, but snow or rain can shut it for days.
  slow,

  /// Opens or shuts around this time of year: check before counting on it.
  maybe,

  /// Usually shut, or reported shut.
  shut,

  /// There is no road at all (islands).
  none;

  bool get usable => index <= slow.index;
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

Set<int> _months(Object? raw) => {
  for (final m in raw as List<dynamic>? ?? const []) (m as num).toInt(),
};

/// The last news read about a road or temple being shut.
class ShutReport {
  const ShutReport({required this.on, required this.text});

  final DateTime on;
  final String text;

  /// How long after it was read the report still says something, in the
  /// months when the road may open or shut.
  static const holdsFor = Duration(days: 45);

  bool coversDay(DateTime day) =>
      !day.isBefore(on) && day.difference(on) <= holdsFor;

  static ShutReport? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final on = DateTime.tryParse(json['on'] as String? ?? '');
    if (on == null) return null;
    return ShutReport(on: on, text: json['text'] as String? ?? 'shut');
  }

  /// "reported on 23 December 2026: shut by snow".
  String get asText =>
      'reported on ${on.day} ${_monthNames[on.month - 1]} ${on.year}: $text';
}

/// One road, ferry or ship into an area.
class AreaGate {
  const AreaGate({
    required this.name,
    this.by = 'road',
    this.shut = const {},
    this.maybe = const {},
    this.slow = const {},
    this.reopens,
    this.report,
    this.note,
    this.instead,
    this.from,
    this.source,
  });

  final String name;

  /// "road", "ferry" or "ship".
  final String by;
  final Set<int> shut;
  final Set<int> maybe;
  final Set<int> slow;

  /// "around May".
  final String? reopens;
  final ShutReport? report;
  final String? note;

  /// What to do when it's shut ("go through Shimla and Kinnaur").
  final String? instead;

  /// Only matters to someone starting in this box, [south, west, north,
  /// east] (Poonch, for the Mughal Road); null for everyone.
  final List<double>? from;
  final String? source;

  bool get isRoad => by == 'road';

  bool mattersFrom(LatLng start) {
    final box = from;
    return box == null ||
        (start.latitude >= box[0] &&
            start.longitude >= box[1] &&
            start.latitude <= box[2] &&
            start.longitude <= box[3]);
  }

  WayState stateOn(DateTime day) {
    if (shut.contains(day.month)) return WayState.shut;
    if (maybe.contains(day.month)) {
      return report?.coversDay(day) ?? false ? WayState.shut : WayState.maybe;
    }
    return slow.contains(day.month) ? WayState.slow : WayState.open;
  }

  /// "Manali–Leh road: usually shut in December, usually reopens
  /// around May."
  String describe(DateTime day) {
    final month = _monthNames[day.month - 1];
    final again = reopens == null ? '' : ', usually reopens $reopens';
    final use = instead == null ? '' : ' Instead, $instead.';
    final said = report?.coversDay(day) ?? false ? report : null;
    return switch (stateOn(day)) {
      WayState.shut when said != null => '$name: ${said.asText}$again.$use',
      WayState.shut => '$name: usually shut in $month$again.$use',
      WayState.maybe => '$name: opens or shuts around $month, so check first.',
      WayState.slow =>
        '$name: open, but it can shut for days in $month.'
            '${note == null ? '' : ' $note'}',
      _ => '$name${note == null ? '' : ': $note'}',
    };
  }

  factory AreaGate.fromJson(Map<String, dynamic> json) => AreaGate(
    name: json['name'] as String,
    by: json['by'] as String? ?? 'road',
    shut: _months(json['shut']),
    maybe: _months(json['maybe']),
    slow: _months(json['slow']),
    reopens: json['reopens'] as String?,
    report: ShutReport.fromJson(json['report']),
    note: json['note'] as String?,
    instead: json['instead'] as String?,
    from: (json['from'] as List<dynamic>?)
        ?.map((v) => (v as num).toDouble())
        .toList(),
    source: json['source'] as String?,
  );
}

/// A part of India with only a few ways in.
class TravelArea {
  const TravelArea({
    required this.id,
    required this.name,
    required this.outline,
    this.gates = const [],
    this.busMonths,
    this.busMaybe = const {},
    this.busNote,
    this.altitudeM,
    this.restDays = 0,
    this.restNote,
    this.spareDayMonths = const {},
    this.spareDayNote,
    this.permit,
    this.sources = const {},
  });

  final String id;
  final String name;
  final List<LatLng> outline;
  final List<AreaGate> gates;

  /// Months buses from outside run; null when they run whenever a road is
  /// open.
  final Set<int>? busMonths;
  final Set<int> busMaybe;
  final String? busNote;

  /// Roughly how high its main town is.
  final int? altitudeM;

  /// Days to rest on arrival before going higher.
  final int restDays;
  final String? restNote;

  /// When a flight or road is often cancelled.
  final Set<int> spareDayMonths;
  final String? spareDayNote;
  final String? permit;
  final Set<String> sources;

  bool contains(LatLng p) {
    var inside = false;
    for (var i = 0, j = outline.length - 1; i < outline.length; j = i++) {
      final a = outline[i];
      final b = outline[j];
      if ((a.latitude > p.latitude) != (b.latitude > p.latitude) &&
          p.longitude <
              (b.longitude - a.longitude) *
                      (p.latitude - a.latitude) /
                      (b.latitude - a.latitude) +
                  a.longitude) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// The best of its roads on [day] for someone coming from [start].
  WayState roadsOn(DateTime day, LatLng start) {
    var best = WayState.none;
    for (final gate in gates) {
      if (!gate.isRoad || !gate.mattersFrom(start)) continue;
      final state = gate.stateOn(day);
      if (state.index < best.index) best = state;
    }
    return best;
  }

  factory TravelArea.fromJson(Map<String, dynamic> json) {
    final gates = [
      for (final g in json['gates'] as List<dynamic>? ?? const [])
        AreaGate.fromJson(g as Map<String, dynamic>),
    ];
    return TravelArea(
      id: json['id'] as String,
      name: json['name'] as String,
      outline: [
        for (final p in json['outline'] as List<dynamic>)
          LatLng(
            ((p as List<dynamic>)[0] as num).toDouble(),
            (p[1] as num).toDouble(),
          ),
      ],
      gates: gates,
      busMonths: json['busMonths'] == null ? null : _months(json['busMonths']),
      busMaybe: _months(json['busMaybe']),
      busNote: json['busNote'] as String?,
      altitudeM: (json['altitudeM'] as num?)?.toInt(),
      restDays: (json['restDays'] as num?)?.toInt() ?? 0,
      restNote: json['restNote'] as String?,
      spareDayMonths: _months(json['spareDayMonths']),
      spareDayNote: json['spareDayNote'] as String?,
      permit: json['permit'] as String?,
      sources: {
        for (final key in ['busSource', 'restSource', 'permitSource'])
          if (json[key] case final String s) s,
        for (final g in gates) ?g.source,
      },
    );
  }
}

/// A temple or lake that shuts for part of the year.
class ClosedPlace {
  const ClosedPlace({
    required this.name,
    required this.at,
    required this.km,
    required this.gate,
    this.names = const [],
    this.altitudeM,
  });

  final String name;
  final LatLng at;

  /// How near counts as going there.
  final double km;

  /// Other words for it in a stop's or trip's name.
  final List<String> names;

  /// When it shuts, in the same terms as a road.
  final AreaGate gate;
  final int? altitudeM;

  static const _distance = Distance();

  bool isAt(LatLng p) => _distance.as(LengthUnit.Meter, at, p) / 1000 <= km;

  bool isNamed(String text) {
    final t = text.toLowerCase();
    return names.any(t.contains);
  }

  factory ClosedPlace.fromJson(Map<String, dynamic> json) {
    final at = json['at'] as List<dynamic>;
    return ClosedPlace(
      name: json['name'] as String,
      at: LatLng((at[0] as num).toDouble(), (at[1] as num).toDouble()),
      km: (json['km'] as num).toDouble(),
      names: [
        for (final n in json['names'] as List<dynamic>? ?? const []) '$n',
      ],
      gate: AreaGate.fromJson(json),
      altitudeM: (json['altitudeM'] as num?)?.toInt(),
    );
  }
}

/// How two places are joined by road on a date.
class RoadCheck {
  const RoadCheck({
    this.state = WayState.open,
    this.buses = WayState.open,
    this.blockedBy,
    this.notes = const [],
    this.other = const [],
  });

  final WayState state;

  /// Whether buses run between them: never better than the road.
  final WayState buses;

  /// The area whose roads are the problem, when [state] isn't open.
  final TravelArea? blockedBy;

  /// Each road or ferry that is shut, doubtful or slow, in words.
  final List<String> notes;

  /// Ships, where there's no road.
  final List<String> other;

  bool get usable => state.usable;

  /// No road to count on: shut, or none at all.
  bool get cutOff => state == WayState.shut || state == WayState.none;
}

/// Every area with few ways in, and the places that shut for a season.
class TravelAreas {
  const TravelAreas({
    this.areas = const [],
    this.closedPlaces = const [],
    this.statePermits = const [],
    this.checkedOn,
  });

  static const empty = TravelAreas();

  final List<TravelArea> areas;
  final List<ClosedPlace> closedPlaces;
  final List<({Set<String> states, String text})> statePermits;
  final String? checkedOn;

  /// The smallest area [p] is in (Zanskar before Ladakh).
  TravelArea? at(LatLng p) {
    TravelArea? best;
    for (final area in areas) {
      if (!area.contains(p)) continue;
      if (best == null || _size(area) < _size(best)) best = area;
    }
    return best;
  }

  /// Every area [p] is in, smallest first.
  List<TravelArea> allAt(LatLng p) =>
      areas.where((a) => a.contains(p)).toList()
        ..sort((a, b) => _size(a).compareTo(_size(b)));

  static double _size(TravelArea area) {
    final lats = area.outline.map((p) => p.latitude);
    final lngs = area.outline.map((p) => p.longitude);
    double span(Iterable<double> v) =>
        v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
    return span(lats) * span(lngs);
  }

  /// The road between [from] and [to] on [day]: the worst of the areas the
  /// journey has to get into or out of.
  RoadCheck roadBetween(LatLng from, LatLng to, DateTime day) {
    var state = WayState.open;
    var buses = WayState.open;
    TravelArea? blockedBy;
    final notes = <String>[];
    final other = <String>[];
    for (final area in areas) {
      final toInside = area.contains(to);
      if (area.contains(from) == toInside) continue;
      // The end outside the area: which of its roads are any use.
      final outside = toInside ? from : to;
      final here = area.roadsOn(day, outside);
      if (here.index > state.index) {
        state = here;
        blockedBy = area;
      }
      var busHere = here;
      final months = area.busMonths;
      if (months != null && !months.contains(day.month)) {
        final then = area.busMaybe.contains(day.month)
            ? WayState.maybe
            : WayState.shut;
        if (then.index > busHere.index) busHere = then;
      }
      if (busHere.index > buses.index) buses = busHere;
      for (final gate in area.gates) {
        if (!gate.mattersFrom(outside)) continue;
        if (gate.by == 'ship') {
          other.add(gate.describe(day));
        } else if (gate.stateOn(day) != WayState.open) {
          notes.add(gate.describe(day));
        }
      }
    }
    return RoadCheck(
      state: state,
      buses: buses,
      blockedBy: blockedBy,
      notes: notes,
      other: other,
    );
  }

  /// Two or three words for a card about [p] in the month of [day]: "Closed
  /// in Dec" for a temple shut for the season, "Road shut in Dec" where no
  /// road goes in then, "No buses in Dec" where only cars and flights do.
  /// Null when nothing is known against it.
  String? seasonNote(LatLng p, DateTime day) {
    final month = _monthNames[day.month - 1].substring(0, 3);
    if (closedPlaces.any(
      (c) => c.isAt(p) && c.gate.stateOn(day) == WayState.shut,
    )) {
      return 'Closed in $month';
    }
    final roadShut = areas.any((area) {
      if (!area.contains(p)) return false;
      final roads = area.gates.where((g) => g.isRoad && g.from == null);
      return roads.isNotEmpty &&
          roads.every((g) => g.stateOn(day) == WayState.shut);
    });
    if (roadShut) return 'Road shut in $month';
    final noBuses = areas.any(
      (area) =>
          area.contains(p) &&
          !(area.busMonths?.contains(day.month) ?? true) &&
          !area.busMaybe.contains(day.month),
    );
    return noBuses ? 'No buses in $month' : null;
  }

  /// Whether the boat [from] → [to] is stopped for the season on [day].
  bool ferryShut(LatLng from, LatLng to, DateTime day) => areas.any(
    (a) =>
        a.contains(from) != a.contains(to) &&
        a.gates.any((g) => g.by == 'ferry' && g.stateOn(day) == WayState.shut),
  );

  /// The permit someone from elsewhere needs for [state] ("Nagaland"), or
  /// for the area [p] is in.
  List<String> permitsFor({LatLng? at, String? state}) => [
    if (at != null)
      for (final area in allAt(at)) ?area.permit,
    if (state != null)
      for (final p in statePermits)
        for (final s in p.states)
          if (state.toLowerCase().contains(s.toLowerCase()))
            p.text.replaceAll('{state}', s),
  ];

  factory TravelAreas.fromJson(Map<String, dynamic> json) => TravelAreas(
    checkedOn: json['checkedOn'] as String?,
    areas: [
      for (final a in json['areas'] as List<dynamic>? ?? const [])
        TravelArea.fromJson(a as Map<String, dynamic>),
    ],
    closedPlaces: [
      for (final p in json['closedPlaces'] as List<dynamic>? ?? const [])
        ClosedPlace.fromJson(p as Map<String, dynamic>),
    ],
    statePermits: [
      for (final p in json['statePermits'] as List<dynamic>? ?? const [])
        (
          states: {
            for (final s
                in (p as Map<String, dynamic>)['states'] as List<dynamic>)
              '$s',
          },
          text: p['text'] as String,
        ),
    ],
  );
}
