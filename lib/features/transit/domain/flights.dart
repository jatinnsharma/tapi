import 'package:latlong2/latlong.dart';

// Which Indian airports have direct flights to each other. From the airports'
// own route tables (assets/data/flight_network.json): it knows who flies
// where, but not times or fares, except where they were looked up by hand.

const _distance = Distance();

double straightKm(LatLng a, LatLng b) =>
    _distance.as(LengthUnit.Meter, a, b) / 1000;

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Tue, Thu, Sat".
String weekdayList(Iterable<int> days) =>
    (days.toList()..sort()).map((d) => _dayNames[d - 1]).join(', ');

class Airport {
  const Airport({
    required this.id,
    required this.city,
    required this.name,
    required this.at,
  });

  final String id;

  /// The city people know it by ("Kullu (Bhuntar)").
  final String city;
  final String name;
  final LatLng at;

  factory Airport.fromJson(Map<String, dynamic> json) => Airport(
    id: json['id'] as String,
    city: json['city'] as String,
    name: json['name'] as String,
    at: LatLng(
      (json['lat'] as num).toDouble(),
      (json['lng'] as num).toDouble(),
    ),
  );
}

/// A direct flight between two airports, both ways.
class FlightLink {
  const FlightLink({
    required this.a,
    required this.b,
    required this.airlines,
    this.sure = true,
    this.seasonal = false,
    this.daily = false,
    this.months,
    this.days = const {},
    this.departs = const {},
    this.minutes,
    this.checkedOn,
  });

  final String a;
  final String b;
  final List<String> airlines;

  /// Both airports list it, or it was looked up; otherwise only one does.
  final bool sure;

  /// Runs for part of the year, without saying which part.
  final bool seasonal;
  final bool daily;

  /// Months it runs; null for all year.
  final Set<int>? months;

  /// Weekdays each airline flies (1 = Monday), where known.
  final Map<String, Set<int>> days;

  /// When each airline leaves [a] for [b], where known.
  final Map<String, String> departs;
  final int? minutes;
  final String? checkedOn;

  bool runsIn(int month) => months == null || months!.contains(month);

  /// Weekdays any airline flies; null when they aren't known.
  Set<int>? get flyingDays {
    if (daily) return const {1, 2, 3, 4, 5, 6, 7};
    if (days.isEmpty || airlines.any((n) => !days.containsKey(n))) return null;
    return {for (final d in days.values) ...d};
  }

  /// Whether it flies on [day]'s weekday; null when that isn't known.
  bool? fliesOn(DateTime day) => flyingDays?.contains(day.weekday);

  /// The airlines to look at for [day].
  List<String> airlinesOn(DateTime day) => [
    for (final n in airlines)
      if (days[n]?.contains(day.weekday) ?? true) n,
  ];

  factory FlightLink.fromJson(Map<String, dynamic> json) => FlightLink(
    a: json['a'] as String,
    b: json['b'] as String,
    airlines: [for (final n in json['airlines'] as List<dynamic>) '$n'],
    sure: json['one'] == null,
    seasonal: json['seasonal'] != null,
    daily: json['daily'] as bool? ?? false,
    months: switch (json['months']) {
      final List<dynamic> m => {for (final v in m) (v as num).toInt()},
      _ => null,
    },
    days: {
      for (final e
          in (json['days'] as Map<String, dynamic>? ?? const {}).entries)
        e.key: {for (final d in e.value as List<dynamic>) (d as num).toInt()},
    },
    departs: {
      for (final e
          in (json['times'] as Map<String, dynamic>? ?? const {}).entries)
        e.key: '${e.value}',
    },
    minutes: (json['minutes'] as num?)?.toInt(),
    checkedOn: json['checked'] as String?,
  );
}

/// Flying from the airport near one place to the airport near another, with
/// at most one change.
class FlightWay {
  const FlightWay({
    required this.from,
    required this.to,
    required this.first,
    required this.fromKm,
    required this.toKm,
    this.fromHours = 0,
    this.toHours = 0,
    this.via,
    this.second,
    this.anyDay = false,
  });

  /// No date is chosen yet, so a flight on some days of the week will do.
  final bool anyDay;

  final Airport from;
  final Airport to;
  final Airport? via;
  final FlightLink first;
  final FlightLink? second;

  /// Straight-line km from the start to [from], and from [to] to the end.
  final double fromKm;
  final double toKm;

  /// Rough hours for those two by road or rail.
  final double fromHours;
  final double toHours;

  /// Rough hours from door to door.
  double get hours => fromHours + airHours + toHours;

  bool get direct => via == null;
  List<FlightLink> get links => [first, ?second];

  /// False when a leg is known not to fly on [day]; null when not known.
  bool? fliesOn(DateTime day) {
    if (anyDay) {
      if (links.any((l) => l.flyingDays == null)) return null;
      return links
          .map((l) => l.flyingDays!.toSet())
          .reduce((a, b) => a.intersection(b))
          .isNotEmpty;
    }
    var known = true;
    for (final link in links) {
      final flies = link.fliesOn(day);
      if (flies == false) return false;
      if (flies == null) known = false;
    }
    return known ? true : null;
  }

  bool get sure => links.every((l) => l.sure);

  /// Airlines that fly both legs of a change, so one ticket can cover it.
  List<String> get throughAirlines => second == null
      ? const []
      : [
          for (final a in first.airlines)
            if (second!.airlines.contains(a)) a,
        ];

  double get airKm => via == null
      ? straightKm(from.at, to.at)
      : straightKm(from.at, via!.at) + straightKm(via!.at, to.at);

  /// Hours from leaving for the airport to landing and getting out, roughly.
  double get airHours {
    double leg(double km) => km / 650 + 0.6;
    final flying = via == null
        ? (first.minutes == null
              ? leg(straightKm(from.at, to.at))
              : first.minutes! / 60)
        : leg(straightKm(from.at, via!.at)) + leg(straightKm(via!.at, to.at));
    // Two hours at the airport first, bags after, and a change.
    return 2 + flying + 0.7 + (direct ? 0 : 2.5);
  }

  /// "Chandigarh → Leh" or "Kochi → Delhi → Leh".
  String get route => [from.city, ?via?.city, to.city].join(' → ');

  /// "Direct: IndiGo" / "Change in Delhi".
  String stops(DateTime day) {
    String names(FlightLink l) {
      final on = anyDay ? l.airlines : l.airlinesOn(day);
      return (on.isEmpty ? l.airlines : on).join(', ');
    }

    if (direct) return 'Direct: ${names(first)}';
    final through = throughAirlines;
    return through.isEmpty
        ? 'Change in ${via!.city}: ${names(first)}, then ${names(second!)}. '
              'Two tickets, so leave plenty of time between.'
        : 'Change in ${via!.city}: ${through.join(' or ')}';
  }

  /// What's known about the day: "Flies Tue, Thu, Sat, not on Fri 1 Jan" or
  /// "check it flies on Fri".
  String dayText(DateTime day) {
    if (anyDay && !links.any((l) => l.seasonal)) {
      if (fliesOn(day) ?? false) {
        final days = links
            .map((l) => l.flyingDays!.toSet())
            .reduce((a, b) => a.intersection(b));
        return days.length == 7
            ? 'Flies every day in the last schedule checked.'
            : 'Flies on ${weekdayList(days)}: pick one of those days.';
      }
      return sure
          ? 'Check which days it flies.'
          : 'Listed by one airport only: check it still flies.';
    }
    final on = _dayNames[day.weekday - 1];
    for (final link in links) {
      if (link.fliesOn(day) == false) {
        final ends = '${_cityOf(link.a)}–${_cityOf(link.b)}';
        return '${direct ? 'Flies' : '$ends flies'} only on '
            '${weekdayList(link.flyingDays!)}, not on $on.';
      }
    }
    if (links.any((l) => l.seasonal)) {
      return 'Runs only part of the year: check it flies on your date.';
    }
    if (fliesOn(day) ?? false) {
      final times = [
        if (direct)
          for (final n in first.airlinesOn(day))
            if (first.departs[n] case final t? when first.a == from.id) '$n $t',
      ];
      if (times.isNotEmpty) return 'Flies on $on: ${times.join(', ')}.';
      return links.every((l) => l.flyingDays!.toSet().length == 7)
          ? 'Flies every day in the last schedule checked.'
          : 'Flies on $on in the last schedule checked.';
    }
    return sure
        ? 'Check which days it flies.'
        : 'Listed by one airport only: check it still flies.';
  }

  String _cityOf(String id) =>
      [from, ?via, to].firstWhere((a) => a.id == id).city;
}

class FlightNetwork {
  FlightNetwork({
    List<Airport> airports = const [],
    this.links = const [],
    this.asOf,
  }) : airports = {for (final a in airports) a.id: a} {
    for (final link in links) {
      (_from[link.a] ??= {})[link.b] = link;
      (_from[link.b] ??= {})[link.a] = link;
    }
  }

  static final empty = FlightNetwork();

  final Map<String, Airport> airports;
  final List<FlightLink> links;
  final DateTime? asOf;
  final Map<String, Map<String, FlightLink>> _from = {};

  bool get isEmpty => links.isEmpty;

  FlightLink? between(String a, String b) => _from[a]?[b];

  /// Airports with a direct flight to or from [id] in [month].
  List<Airport> directFrom(String id, int month) => [
    for (final e in (_from[id] ?? const <String, FlightLink>{}).entries)
      if (e.value.runsIn(month)) airports[e.key]!,
  ]..sort((a, b) => a.city.compareTo(b.city));

  /// The airport whose city is called [name], for finding a place with no
  /// internet.
  Airport? named(String name) {
    final wanted = name.split(',').first.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    return airports.values
        .where((a) => a.city.toLowerCase().split(' (').first == wanted)
        .firstOrNull;
  }

  /// An airport with this many direct routes is one people go further for.
  static const _bigRoutes = 30;
  bool isBig(String id) => (_from[id]?.length ?? 0) >= _bigRoutes;

  /// Airports with flights near [p] that [reachable] by road, nearest first:
  /// the nearest few, then the nearest big one.
  List<(Airport, double)> near(
    LatLng p, {
    double within = 300,
    int take = 3,
    bool Function(LatLng airport)? reachable,
  }) {
    final found = [
      for (final a in airports.values)
        if (straightKm(p, a.at) case final km when km <= within)
          if (reachable == null || reachable(a.at)) (a, km),
    ]..sort((x, y) => x.$2.compareTo(y.$2));
    final picked = found.take(take).toList();
    if (!picked.any((f) => isBig(f.$1.id))) {
      final big = found.where((f) => isBig(f.$1.id)).firstOrNull;
      if (big != null) picked.add(big);
    }
    return picked;
  }

  /// The best ways to fly from [from] to [to] on [day], quickest door to
  /// door first. A direct flight that skips that weekday comes last: going a
  /// day earlier or later may beat a change. [reachable] says whether the
  /// road between a place and an airport is open, [roadShut] that there's no
  /// other way, so an airport a long way round is still worth it.
  List<FlightWay> ways(
    LatLng from,
    LatLng to,
    DateTime day, {
    bool Function(LatLng place, LatLng airport)? reachable,
    double Function(LatLng a, LatLng b)? groundHours,
    bool roadShut = false,
    bool anyDay = false,
    int take = 3,
  }) {
    final starts = near(
      from,
      reachable: (a) => reachable?.call(from, a) ?? true,
    );
    final ends = near(to, reachable: (a) => reachable?.call(to, a) ?? true);
    double ground(LatLng a, LatLng b) =>
        groundHours?.call(a, b) ?? straightKm(a, b) * 1.3 / 45;

    final farthest = straightKm(from, to) * (roadShut ? 3 : 1);
    final found = <FlightWay>[];
    for (final (start, startKm) in starts) {
      for (final (end, endKm) in ends) {
        if (start.id == end.id) continue;
        // Going further to an airport than the whole trip is no help.
        if (startKm + endKm > farthest) continue;
        final startHours = ground(from, start.at);
        final endHours = ground(end.at, to);
        FlightWay? best;
        final link = between(start.id, end.id);
        if (link != null && link.runsIn(day.month)) {
          best = FlightWay(
            from: start,
            to: end,
            first: link,
            fromKm: startKm,
            toKm: endKm,
            fromHours: startHours,
            toHours: endHours,
            anyDay: anyDay,
          );
          found.add(best);
        }
        // A change too, when there's no direct flight that day.
        if (best != null && best.fliesOn(day) != false) continue;
        FlightWay? change;
        for (final e
            in (_from[start.id] ?? const <String, FlightLink>{}).entries) {
          final onward = between(e.key, end.id);
          if (onward == null || e.key == end.id) continue;
          if (!e.value.runsIn(day.month) || !onward.runsIn(day.month)) continue;
          final way = FlightWay(
            from: start,
            to: end,
            via: airports[e.key],
            first: e.value,
            second: onward,
            fromKm: startKm,
            toKm: endKm,
            fromHours: startHours,
            toHours: endHours,
            anyDay: anyDay,
          );
          if (way.fliesOn(day) == false) continue;
          if (change == null || _score(way, day) < _score(change, day)) {
            change = way;
          }
        }
        if (change != null) found.add(change);
      }
    }
    found.sort((x, y) => _score(x, day).compareTo(_score(y, day)));
    final flying = found.where((w) => w.fliesOn(day) != false).toList();
    final picked = <FlightWay>[];
    for (final way in flying) {
      if (picked.length >= take) break;
      // One with a change is enough, and none that take half a day more.
      if (!way.direct && picked.any((p) => !p.direct)) continue;
      if (picked.isNotEmpty && _score(way, day) > _score(picked.first, day) + 5)
        break;
      picked.add(way);
    }
    final otherDay = found
        .where((w) => w.direct && w.fliesOn(day) == false)
        .firstOrNull;
    if (otherDay != null &&
        (picked.isEmpty || _score(otherDay, day) < _score(picked.first, day))) {
      if (picked.length >= take) picked.removeLast();
      picked.add(otherDay);
    }
    return picked;
  }

  /// Hours, with something added for what isn't certain: a change on two
  /// tickets, on days that aren't known, or at an airport with few other
  /// flights to fall back on, can go wrong.
  double _score(FlightWay way, DateTime day) =>
      way.hours +
      (!way.direct && way.throughAirlines.isEmpty ? 1.5 : 0) +
      (way.via != null && !isBig(way.via!.id) ? 1 : 0) +
      (!way.direct && way.fliesOn(day) == null ? 1 : 0) +
      (way.sure ? 0 : 1) +
      (way.links.any((l) => l.seasonal) ? 1 : 0);

  factory FlightNetwork.fromJson(Map<String, dynamic> json) => FlightNetwork(
    asOf: DateTime.tryParse(json['asOf'] as String? ?? ''),
    airports: [
      for (final a in json['airports'] as List<dynamic>? ?? const [])
        Airport.fromJson(a as Map<String, dynamic>),
    ],
    links: [
      for (final l in json['links'] as List<dynamic>? ?? const [])
        FlightLink.fromJson(l as Map<String, dynamic>),
    ],
  );
}
