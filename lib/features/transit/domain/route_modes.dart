import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import '../../planner/domain/planner_input.dart' show TripBudget;
import 'drive_time.dart';

/// How a leg of a journey is travelled.
enum TransportMode {
  bus,
  train,
  flight,
  taxi,

  /// Shared jeeps and local shuttles: no online booking.
  jeep;

  static TransportMode parse(String? value) => switch (value) {
    'train' => TransportMode.train,
    'flight' => TransportMode.flight,
    'taxi' => TransportMode.taxi,
    'jeep' || 'shuttle' => TransportMode.jeep,
    _ => TransportMode.bus,
  };

  String get label => switch (this) {
    TransportMode.bus => 'Bus',
    TransportMode.train => 'Train',
    TransportMode.flight => 'Flight',
    TransportMode.taxi => 'Taxi',
    TransportMode.jeep => 'Shared jeep',
  };

  /// Trains and flights: run to a timetable between hubs.
  bool get scheduled =>
      this == TransportMode.train || this == TransportMode.flight;

  /// Plural for "No trains go to…".
  String get plural => switch (this) {
    TransportMode.bus => 'buses',
    TransportMode.train => 'trains',
    TransportMode.flight => 'flights',
    TransportMode.taxi => 'taxis',
    TransportMode.jeep => 'shared jeeps',
  };

  /// Worst leg decides a journey's comfort: 4 is best.
  int get comfort => switch (this) {
    TransportMode.flight => 4,
    TransportMode.train || TransportMode.taxi => 3,
    TransportMode.bus => 2,
    TransportMode.jeep => 1,
  };
}

enum HubKind { rail, air }

/// A railway station or airport.
class TravelHub {
  const TravelHub({
    required this.id,
    required this.name,
    required this.kind,
    required this.placeId,
    this.facilities = const [],
    this.facilitiesSource,
  });

  final String id;
  final String name;
  final HubKind kind;

  /// The town the hub is in (where an onward bus leaves from).
  final String placeId;

  /// What the station has (waiting rooms, food, cloak room, buses outside),
  /// from [facilitiesSource]; empty when no source says.
  final List<String> facilities;
  final String? facilitiesSource;

  factory TravelHub.fromJson(Map<String, dynamic> json) => TravelHub(
    id: json['id'] as String,
    name: json['name'] as String,
    kind: json['kind'] == 'air' ? HubKind.air : HubKind.rail,
    placeId: json['placeId'] as String,
    facilities: [
      for (final f in json['facilities'] as List<dynamic>? ?? const []) '$f',
    ],
    facilitiesSource: json['facilitiesSource'] as String?,
  );
}

/// The road from a place to one of its hubs.
class HubAccess {
  const HubAccess({
    required this.hubId,
    required this.roadKm,
    required this.roadMinutes,
    this.months,
  });

  final String hubId;
  final double roadKm;
  final int roadMinutes;

  /// Months the road is open (1–12); null for all year.
  final List<int>? months;

  bool openIn(int month) => months == null || months!.contains(month);

  factory HubAccess.fromJson(Map<String, dynamic> json) => HubAccess(
    hubId: json['hub'] as String,
    roadKm: (json['roadKm'] as num).toDouble(),
    roadMinutes: (json['roadMinutes'] as num).toInt(),
    months: (json['months'] as List<dynamic>?)
        ?.map((m) => (m as num).toInt())
        .toList(),
  );
}

/// A town or village with its nearest railheads and airports.
class TravelPlace {
  const TravelPlace({
    required this.id,
    required this.name,
    required this.state,
    required this.latitude,
    required this.longitude,
    this.railheads = const [],
    this.airports = const [],
    this.hilly = false,
    this.winterSnow = false,
    this.tip,
  });

  final String id;
  final String name;
  final String state;
  final double latitude;
  final double longitude;

  /// Nearest railway stations, nearest first.
  final List<HubAccess> railheads;

  /// Nearest airports, nearest first.
  final List<HubAccess> airports;
  final bool hilly;

  /// Winter snow often cancels transport here.
  final bool winterSnow;

  /// A local tip for getting there.
  final String? tip;

  LatLng get location => LatLng(latitude, longitude);

  List<HubAccess> get hubs => [...railheads, ...airports];

  factory TravelPlace.fromJson(Map<String, dynamic> json) {
    List<HubAccess> access(String key) => [
      for (final item in json[key] as List<dynamic>? ?? const [])
        HubAccess.fromJson(item as Map<String, dynamic>),
    ];
    return TravelPlace(
      id: json['id'] as String,
      name: json['name'] as String,
      state: json['state'] as String? ?? '',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      railheads: access('railheads'),
      airports: access('airports'),
      hilly: json['hilly'] as bool? ?? false,
      winterSnow: json['winterSnow'] as bool? ?? false,
      tip: json['tip'] as String?,
    );
  }
}

/// A train or flight between two hubs.
class HubRoute {
  const HubRoute({
    required this.id,
    required this.mode,
    required this.fromHub,
    required this.toHub,
    required this.operator,
    required this.name,
    required this.minutes,
    this.departs,
    this.approximate = true,
    this.validFrom,
    this.validUntil,
    this.winterSnow = false,
    this.weekdays,
    this.classes = const [],
  });

  final String id;
  final TransportMode mode;
  final String fromHub;
  final String toHub;

  /// Booking key: "IRCTC", "flight", "HRTC".
  final String operator;
  final String name;
  final int minutes;

  /// "07:40" when the service has a fixed time.
  final String? departs;
  final bool approximate;
  final DateTime? validFrom;
  final DateTime? validUntil;
  final bool winterSnow;

  /// Days of the week it runs (1 = Monday); null for every day.
  final Set<int>? weekdays;

  /// Train classes, cheapest first ("CC", "EC"; "SL", "3A", "2A").
  final List<String> classes;

  /// Whether it runs on [day] (by calendar day and weekday).
  bool runsOn(DateTime day) {
    final date = DateTime(day.year, day.month, day.day);
    if (validFrom case final from? when date.isBefore(from)) return false;
    if (validUntil case final until? when date.isAfter(until)) return false;
    if (weekdays case final days? when !days.contains(date.weekday)) {
      return false;
    }
    return true;
  }

  factory HubRoute.fromJson(Map<String, dynamic> json) => HubRoute(
    id: json['id'] as String,
    mode: TransportMode.parse(json['mode'] as String?),
    fromHub: json['from'] as String,
    toHub: json['to'] as String,
    operator: json['operator'] as String? ?? '',
    name: json['name'] as String? ?? '',
    minutes: (json['minutes'] as num).toInt(),
    departs: json['departs'] as String?,
    approximate: json['approximate'] as bool? ?? true,
    validFrom: DateTime.tryParse(json['validFrom'] as String? ?? ''),
    validUntil: DateTime.tryParse(json['validUntil'] as String? ?? ''),
    winterSnow: json['winterSnow'] as bool? ?? false,
    weekdays: switch (json['days']) {
      final List<dynamic> days => {for (final d in days) (d as num).toInt()},
      _ => null,
    },
    classes: [
      for (final c in json['classes'] as List<dynamic>? ?? const []) '$c',
    ],
  );
}

/// The route table: hubs, places and the trains and flights between hubs.
class RouteModesCatalog {
  const RouteModesCatalog({
    this.hubs = const [],
    this.places = const [],
    this.routes = const [],
    this.booking = const {},
    this.maxHubRoadKm = 200,
    this.taxiPerKmMin = 30,
    this.taxiPerKmMax = 45,
    this.taxiMinimum = 250,
    this.trainTip,
    this.roadKm = const {},
    this.winterRoadKm = const {},
    this.winterMonths = const {},
  });

  static const empty = RouteModesCatalog();

  /// How to get a train seat (booking window, waitlist, Tatkal), shown on
  /// train legs.
  final String? trainTip;

  final List<TravelHub> hubs;
  final List<TravelPlace> places;
  final List<HubRoute> routes;

  /// Booking site per operator ("HRTC", "IRCTC", "flight"); "bus" for
  /// other bus operators.
  final Map<String, String> booking;

  /// A hub further than this by road isn't worth a combined journey.
  final double maxHubRoadKm;
  final int taxiPerKmMin;
  final int taxiPerKmMax;
  final int taxiMinimum;

  /// Road kilometres between places, each pair once ("delhi" → "shimla").
  final Map<String, Map<String, int>> roadKm;

  /// The longer way in [winterMonths] for pairs whose road is then under
  /// snow (Manali–Kaza, round by Shimla and Kinnaur).
  final Map<String, Map<String, int>> winterRoadKm;
  final Set<int> winterMonths;

  /// The road between two places in [month], or null when it isn't listed.
  int? roadKmBetween(String a, String b, {int? month}) {
    int? look(Map<String, Map<String, int>> table) =>
        table[a]?[b] ?? table[b]?[a];
    return (winterMonths.contains(month) ? look(winterRoadKm) : null) ??
        look(roadKm);
  }

  TravelHub? hub(String id) {
    for (final hub in hubs) {
      if (hub.id == id) return hub;
    }
    return null;
  }

  TravelPlace? place(String id) {
    for (final place in places) {
      if (place.id == id) return place;
    }
    return null;
  }

  /// A place by id or name, ignoring case ("Kalpa", "reckong-peo"), or
  /// the first one named inside a longer text ("Kinnaur (Kalpa & Chitkul)"
  /// → Kalpa).
  TravelPlace? find(String idOrName) {
    final wanted = idOrName.trim().toLowerCase();
    for (final place in places) {
      if (place.id == wanted || place.name.toLowerCase() == wanted) {
        return place;
      }
    }
    String words(String text) =>
        text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final text = ' ${words(wanted)} ';
    TravelPlace? best;
    var bestAt = text.length;
    for (final place in places) {
      final at = text.indexOf(' ${words(place.name)} ');
      if (at >= 0 && at < bestAt) {
        best = place;
        bestAt = at;
      }
    }
    return best;
  }

  factory RouteModesCatalog.fromJson(Map<String, dynamic> json) {
    final taxi = json['taxi'] as Map<String, dynamic>? ?? const {};
    final booking = json['booking'] as Map<String, dynamic>? ?? const {};
    final roads = json['roads'] as Map<String, dynamic>? ?? const {};
    Map<String, Map<String, int>> kilometres(String key) => {
      for (final MapEntry(key: a, :value)
          in (roads[key] as Map<String, dynamic>? ?? const {}).entries)
        a: {
          for (final MapEntry(key: b, value: km)
              in (value as Map<String, dynamic>).entries)
            b: (km as num).toInt(),
        },
    };
    return RouteModesCatalog(
      hubs: [
        for (final hub in json['hubs'] as List<dynamic>? ?? const [])
          TravelHub.fromJson(hub as Map<String, dynamic>),
      ],
      places: [
        for (final place in json['places'] as List<dynamic>? ?? const [])
          TravelPlace.fromJson(place as Map<String, dynamic>),
      ],
      routes: [
        for (final route in json['routes'] as List<dynamic>? ?? const [])
          HubRoute.fromJson(route as Map<String, dynamic>),
      ],
      booking: {
        for (final entry in booking.entries)
          if (entry.value is String) entry.key: entry.value as String,
      },
      maxHubRoadKm: (json['maxHubRoadKm'] as num?)?.toDouble() ?? 200,
      taxiPerKmMin: (taxi['perKmMinInr'] as num?)?.toInt() ?? 30,
      taxiPerKmMax: (taxi['perKmMaxInr'] as num?)?.toInt() ?? 45,
      taxiMinimum: (taxi['minimumInr'] as num?)?.toInt() ?? 250,
      trainTip: (json['trainBooking'] as Map<String, dynamic>?)?['text']
          as String?,
      roadKm: kilometres('km'),
      winterRoadKm: kilometres('winterKm'),
      winterMonths: {
        for (final m in roads['winterMonths'] as List<dynamic>? ?? const [])
          (m as num).toInt(),
      },
    );
  }
}

/// A bus from the app's timetable, as far as this module needs it.
class BusRide {
  const BusRide({
    required this.minutes,
    required this.operator,
    required this.name,
    this.departs,
    this.fareInr,
    this.approximate = true,
    this.bookable = true,
  });

  final int minutes;
  final String operator;
  final String name;
  final String? departs;
  final int? fareInr;
  final bool approximate;

  /// False for shared jeeps and local shuttles (pay on board).
  final bool bookable;
}

/// Looks up the best bus between two places in the app's timetable. The
/// timetable (`transit_index.dart`) implements this; [NoBuses] stands in
/// where it isn't wired up yet. With [after] (minutes after midnight: when
/// the traveller can be at the bus stand), the bus must leave then or
/// later that day, else the first one the next day.
abstract interface class BusLookup {
  BusRide? bestBus(String fromPlaceId, String toPlaceId, {int? after});

  /// Whether the timetable knows both places, so "no buses" is a fact and
  /// not a gap in the data (Delhi → Varanasi has buses it doesn't list).
  bool covers(String fromPlaceId, String toPlaceId);
}

class NoBuses implements BusLookup {
  const NoBuses();

  @override
  BusRide? bestBus(String fromPlaceId, String toPlaceId, {int? after}) =>
      null;

  @override
  bool covers(String fromPlaceId, String toPlaceId) => false;
}

/// "07:40" → 460, or null.
int? clockMinutes(String? hhmm) {
  if (hhmm == null) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
  if (m == null) return null;
  return int.parse(m[1]!) * 60 + int.parse(m[2]!);
}

/// Time to get from a train or plane to the bus stand and onto a bus.
const connectionMinutes = 45;

/// One leg of a journey.
class JourneyLeg {
  const JourneyLeg({
    required this.mode,
    required this.from,
    required this.to,
    required this.minutes,
    this.operator,
    this.name,
    this.departs,
    this.fareInr,
    this.fareMaxInr,
    this.bookingUrl,
    this.approximate = true,
    this.snowRisk = false,
    this.roadKm,
    this.waitMinutes,
    this.classes = const [],
    this.bookingTip,
  });

  final TransportMode mode;
  final String from;
  final String to;
  final int minutes;
  final String? operator;
  final String? name;
  final String? departs;

  /// Fare, or the low end of a range (taxi).
  final int? fareInr;
  final int? fareMaxInr;

  /// Null: no online booking ("Pay on board" for buses and jeeps, arrange
  /// locally for taxis).
  final String? bookingUrl;

  /// Timing is approximate: "check time locally".
  final bool approximate;

  /// Winter snow often cancels this leg.
  final bool snowRisk;
  final double? roadKm;

  /// How long the traveller waits before this leg after the one before
  /// (a bus that leaves hours after the train gets in). Null when it's
  /// not known or the legs aren't timed.
  final int? waitMinutes;

  /// Train classes, cheapest first.
  final List<String> classes;

  /// How to get a seat (trains): book early, waitlist, Tatkal.
  final String? bookingTip;

  bool get payOnBoard =>
      bookingUrl == null &&
      (mode == TransportMode.bus || mode == TransportMode.jeep);

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'from': from,
    'to': to,
    'minutes': minutes,
    'operator': operator,
    'name': name,
    'departs': departs,
    'fareInr': fareInr,
    'fareMaxInr': fareMaxInr,
    'bookingUrl': bookingUrl,
    'approximate': approximate,
    'snowRisk': snowRisk,
    'roadKm': roadKm,
    'waitMinutes': waitMinutes,
    if (classes.isNotEmpty) 'classes': classes,
    if (bookingTip != null) 'bookingTip': bookingTip,
  };

  factory JourneyLeg.fromJson(Map<String, dynamic> json) => JourneyLeg(
    mode: TransportMode.parse(json['mode'] as String?),
    from: json['from'] as String? ?? '',
    to: json['to'] as String? ?? '',
    minutes: (json['minutes'] as num?)?.toInt() ?? 0,
    operator: json['operator'] as String?,
    name: json['name'] as String?,
    departs: json['departs'] as String?,
    fareInr: (json['fareInr'] as num?)?.toInt(),
    fareMaxInr: (json['fareMaxInr'] as num?)?.toInt(),
    bookingUrl: json['bookingUrl'] as String?,
    approximate: json['approximate'] as bool? ?? true,
    snowRisk: json['snowRisk'] as bool? ?? false,
    roadKm: (json['roadKm'] as num?)?.toDouble(),
    waitMinutes: (json['waitMinutes'] as num?)?.toInt(),
    classes: [
      for (final c in json['classes'] as List<dynamic>? ?? const []) '$c',
    ],
    bookingTip: json['bookingTip'] as String?,
  );
}

/// A whole way to get there, one or more legs.
class JourneyOption {
  const JourneyOption({required this.legs, this.suggested = false});

  final List<JourneyLeg> legs;
  final bool suggested;

  /// The mode the journey is known by: its longest train or flight, else
  /// its longest leg.
  TransportMode get mainMode {
    JourneyLeg? best;
    for (final leg in legs) {
      final scheduled = leg.mode.scheduled;
      final bestScheduled = best?.mode.scheduled ?? false;
      if (best == null ||
          (scheduled && !bestScheduled) ||
          (scheduled == bestScheduled && leg.minutes > best.minutes)) {
        best = leg;
      }
    }
    return best?.mode ?? TransportMode.taxi;
  }

  Set<TransportMode> get modes => {for (final leg in legs) leg.mode};

  int get totalMinutes => legs.fold(0, (sum, leg) => sum + leg.minutes);

  /// Sum of known fares; null when no leg has one.
  int? get totalFareInr {
    final known = [for (final leg in legs) ?leg.fareInr];
    return known.isEmpty ? null : known.fold<int>(0, (a, b) => a + b);
  }

  /// Upper end when a leg is a range (taxi); else the same as the total.
  int? get totalFareMaxInr {
    final known = [for (final leg in legs) ?(leg.fareMaxInr ?? leg.fareInr)];
    return known.isEmpty ? null : known.fold<int>(0, (a, b) => a + b);
  }

  /// Some legs have no listed fare.
  bool get fareIncomplete => legs.any((leg) => leg.fareInr == null);

  int get comfort => legs.map((leg) => leg.mode.comfort).fold(4, math.min);

  int get transfers => legs.length - 1;

  /// Minutes spent waiting between legs, where known.
  int get waitMinutes =>
      legs.fold(0, (sum, leg) => sum + (leg.waitMinutes ?? 0));

  /// Leaves at 4 PM or later and gets in the next morning (4 AM to noon):
  /// the night on board replaces a hotel night and no day goes on the
  /// road. False when the first leg has no time.
  bool get overnight {
    final start = legs.isEmpty ? null : clockMinutes(legs.first.departs);
    if (start == null || start < 16 * 60) return false;
    final arrives = start + totalMinutes + waitMinutes;
    return arrives >= 1440 + 4 * 60 && arrives <= 1440 + 12 * 60;
  }

  /// Fare per person, low and high: seats per head, a taxi shared by up to
  /// four (one car per four travellers). Null when a leg has no listed
  /// fare, so nothing is guessed.
  (int, int)? farePerPerson(int travellers) {
    if (legs.isEmpty || fareIncomplete) return null;
    final people = math.max(travellers, 1);
    final cars = (people / 4).ceil();
    var low = 0;
    var high = 0;
    for (final leg in legs) {
      final l = leg.fareInr!;
      final h = leg.fareMaxInr ?? l;
      if (leg.mode == TransportMode.taxi) {
        low += (l * cars / people).round();
        high += (h * cars / people).round();
      } else {
        low += l;
        high += h;
      }
    }
    return (low, high);
  }

  bool get hasWarnings => legs.any((leg) => leg.snowRisk || leg.approximate);

  /// "Flight to Chandigarh airport, then taxi".
  String get title {
    if (legs.length == 1) {
      final leg = legs.single;
      return '${leg.mode.label} to ${leg.to}';
    }
    final first = legs.first;
    final rest = [for (final leg in legs.skip(1)) leg.mode.label.toLowerCase()];
    return '${first.mode.label} to ${first.to}, then ${rest.join(', then ')}';
  }

  JourneyOption copyWith({bool? suggested}) =>
      JourneyOption(legs: legs, suggested: suggested ?? this.suggested);

  Map<String, Object?> toJson() => {
    'legs': [for (final leg in legs) leg.toJson()],
    'suggested': suggested,
  };

  factory JourneyOption.fromJson(Map<String, dynamic> json) => JourneyOption(
    legs: [
      for (final leg in json['legs'] as List<dynamic>? ?? const [])
        JourneyLeg.fromJson(leg as Map<String, dynamic>),
    ],
    suggested: json['suggested'] as bool? ?? false,
  );
}

enum JourneySort { fastest, cheapest, comfort }

/// Every way from [from] to [to] that exists, and the modes they use.
class TravelModes {
  const TravelModes({
    required this.from,
    required this.to,
    required this.options,
    required this.modes,
    this.why,
    this.tip,
  });

  final String from;
  final String to;

  /// Suggested first, then fastest.
  final List<JourneyOption> options;

  /// Only the modes that exist: what the chips show.
  final List<TransportMode> modes;

  /// One collapsed line on what's missing, e.g. "No train station or
  /// airport at Kalpa: trains go as far as Shimla, flights to Chandigarh."
  final String? why;
  final String? tip;

  JourneyOption? get suggested {
    for (final option in options) {
      if (option.suggested) return option;
    }
    return null;
  }

  /// Options using [mode] (any leg), in [sort] order, suggested kept first
  /// when [sort] is null.
  List<JourneyOption> optionsFor({TransportMode? mode, JourneySort? sort}) {
    final picked = [
      for (final option in options)
        if (mode == null || option.modes.contains(mode)) option,
    ];
    if (sort != null) picked.sort(_comparator(sort));
    return picked;
  }

  Map<String, Object?> toJson() => {
    'from': from,
    'to': to,
    'options': [for (final option in options) option.toJson()],
    'modes': [for (final mode in modes) mode.name],
    'why': why,
    'tip': tip,
  };

  /// A saved copy (with the trip) loads offline.
  factory TravelModes.fromJson(Map<String, dynamic> json) => TravelModes(
    from: json['from'] as String? ?? '',
    to: json['to'] as String? ?? '',
    options: [
      for (final option in json['options'] as List<dynamic>? ?? const [])
        JourneyOption.fromJson(option as Map<String, dynamic>),
    ],
    modes: [
      for (final mode in json['modes'] as List<dynamic>? ?? const [])
        TransportMode.parse(mode as String?),
    ],
    why: json['why'] as String?,
    tip: json['tip'] as String?,
  );
}

Comparator<JourneyOption> _comparator(JourneySort sort) => switch (sort) {
  JourneySort.fastest => (a, b) => a.totalMinutes.compareTo(b.totalMinutes),
  JourneySort.cheapest => (a, b) {
    final x = a.totalFareInr;
    final y = b.totalFareInr;
    if (x == null && y == null) {
      return a.totalMinutes.compareTo(b.totalMinutes);
    }
    if (x == null) return 1;
    if (y == null) return -1;
    return x.compareTo(y);
  },
  JourneySort.comfort => (a, b) {
    final byComfort = b.comfort.compareTo(a.comfort);
    return byComfort != 0
        ? byComfort
        : a.totalMinutes.compareTo(b.totalMinutes);
  },
};

/// Months winter snow often cancels transport in the hills.
const snowMonths = {12, 1, 2, 3};

/// Every way from [fromId] to [toId] on [day] (default today): direct buses
/// from [buses], trains and flights to a hub (up to two in a row) with a
/// bus or taxi on from the hub, and a taxi / self-drive all the way. Only
/// modes that actually appear are returned; a hub more than
/// [RouteModesCatalog.maxHubRoadKm] from the destination is not used.
/// Null when either place is unknown.
TravelModes? availableModes(
  RouteModesCatalog catalog,
  String fromId,
  String toId, {
  BusLookup buses = const NoBuses(),
  DateTime? day,
  TripBudget? budget,
}) {
  final from = catalog.find(fromId);
  final to = catalog.find(toId);
  if (from == null || to == null || from.id == to.id) return null;
  final date = day ?? DateTime.now();
  final winter = snowMonths.contains(date.month);
  bool snowy(TravelPlace place) => winter && place.winterSnow;

  final options = <JourneyOption>[];

  // 1. Direct bus.
  final direct = buses.bestBus(from.id, to.id);
  if (direct != null) {
    final snow = snowy(from) || snowy(to);
    options.add(
      JourneyOption(legs: [_busLeg(catalog, direct, from.name, to.name, snow)]),
    );
  }

  // 2. Trains and flights through hubs.
  final ends = <String, HubAccess>{
    for (final access in to.hubs)
      if (access.roadKm <= catalog.maxHubRoadKm && access.openIn(date.month))
        access.hubId: access,
  };
  final running = [
    for (final route in catalog.routes)
      if (route.runsOn(date)) route,
  ];
  final seen = <String>{};
  for (final start in from.hubs) {
    final firstHub = catalog.hub(start.hubId);
    if (firstHub == null) continue;
    for (final path in _paths(running, start.hubId, ends.keys.toSet())) {
      if (!seen.add(path.map((r) => r.id).join('>'))) continue;
      final arrive = catalog.hub(path.last.toHub);
      if (arrive == null) continue;
      final legs = <JourneyLeg>[];
      if (start.roadKm > 20) {
        legs.add(
          _taxiLeg(
            catalog,
            from.name,
            firstHub.name,
            start.roadKm,
            start.roadMinutes,
            snowy(from),
          ),
        );
      }
      // When the last train or flight gets in, when its times are known
      // (each one after the one before, a day later if need be).
      int? at;
      for (final route in path) {
        legs.add(_scheduledLeg(catalog, route, winter));
        final departs = clockMinutes(route.departs);
        if (departs == null) {
          at = null;
          break;
        }
        var d = departs;
        if (at != null) {
          while (d < at) {
            d += 1440;
          }
        }
        at = d + route.minutes;
      }
      final onward = ends[arrive.id]!;
      // The bus on must leave after the traveller can get to it.
      final ready = at == null ? null : (at + connectionMinutes) % 1440;
      final bus = buses.bestBus(arrive.placeId, to.id, after: ready);
      if (bus != null) {
        final busDeparts = clockMinutes(bus.departs);
        final wait = ready == null || busDeparts == null
            ? null
            : (busDeparts - ready + 1440) % 1440 + connectionMinutes;
        legs.add(
          _busLeg(
            catalog,
            bus,
            arrive.name,
            to.name,
            snowy(to),
            waitMinutes: wait,
          ),
        );
      } else if (onward.roadKm > 0) {
        legs.add(
          _taxiLeg(
            catalog,
            arrive.name,
            to.name,
            onward.roadKm,
            onward.roadMinutes,
            snowy(to),
          ),
        );
      }
      options.add(JourneyOption(legs: legs));
    }
  }

  // 3. Taxi / self-drive all the way.
  final roadKm =
      catalog.roadKmBetween(from.id, to.id, month: date.month)?.toDouble() ??
      _roughRoadKm(from, to);
  options.add(
    JourneyOption(
      legs: [
        _taxiLeg(
          catalog,
          from.name,
          to.name,
          roadKm,
          roundedDriveMinutes(
            realDriveTime(
              meters: roadKm * 1000,
              routed: Duration.zero,
              from: from.location,
              to: to.location,
            ),
          ),
          snowy(from) || snowy(to),
        ),
      ],
    ),
  );

  final ranked = _withSuggestion(options, budget);
  final used = {for (final option in ranked) ...option.modes};
  if (used.contains(TransportMode.jeep)) used.add(TransportMode.bus);
  final modes = [
    for (final mode in _chipModes)
      if (used.contains(mode)) mode,
  ];
  return TravelModes(
    from: from.name,
    to: to.name,
    options: ranked,
    modes: modes,
    why: _why(catalog, to, modes, busesKnown: buses.covers(from.id, to.id)),
    tip: to.tip,
  );
}

/// A train or flight leaving a station near the traveller for the
/// destination, maybe with one change ([via]).
class NearbyDeparture {
  const NearbyDeparture(this.route, {this.via, this.then, this.arrives});

  /// The first train or flight, from the nearby station.
  final HubRoute route;

  /// The station or airport it gets in to, near the destination.
  final TravelHub? arrives;

  /// Where to change, when it takes two; [then] is the second one.
  final TravelHub? via;
  final HubRoute? then;

  /// Minutes on board (and between the two, when there's a change and
  /// both times are known); null when a time is missing.
  int? get totalMinutes {
    final second = then;
    if (second == null) return route.minutes;
    final d1 = clockMinutes(route.departs), d2 = clockMinutes(second.departs);
    if (d1 == null || d2 == null) return null;
    final arrive = d1 + route.minutes;
    var leave = d2;
    while (leave < arrive) {
      leave += 1440;
    }
    return leave + second.minutes - d1;
  }
}

/// A station or airport near where the traveller starts, how far it is,
/// and what leaves it for the destination.
class NearbyStation {
  const NearbyStation({
    required this.hub,
    required this.access,
    required this.departures,
  });

  final TravelHub hub;

  /// The road from the start to the station (0 km when it's in town).
  final HubAccess access;

  /// Earliest first; ones without a fixed time last.
  final List<NearbyDeparture> departures;
}

/// Every station and airport near [fromId] with trains or flights that
/// reach [toId] on [day] (a station or airport near it), directly or with
/// one change. Stations in town come first, then by distance. Empty when
/// either place is unknown or nothing leaves for there.
List<NearbyStation> nearbyStations(
  RouteModesCatalog catalog,
  String fromId,
  String toId, {
  DateTime? day,
}) {
  final from = catalog.find(fromId);
  final to = catalog.find(toId);
  if (from == null || to == null || from.id == to.id) return const [];
  final date = day ?? DateTime.now();
  final ends = {
    for (final access in to.hubs)
      if (access.roadKm <= catalog.maxHubRoadKm && access.openIn(date.month))
        access.hubId,
  };
  final running = [
    for (final route in catalog.routes)
      if (route.runsOn(date)) route,
  ];
  final out = <NearbyStation>[];
  final seen = <String>{};
  for (final access in from.hubs) {
    final hub = catalog.hub(access.hubId);
    if (hub == null || !seen.add(hub.id) || !access.openIn(date.month)) {
      continue;
    }
    final departures = [
      for (final path in _paths(running, hub.id, ends))
        if (path.length == 1)
          NearbyDeparture(path.first, arrives: catalog.hub(path.first.toHub))
        else
          NearbyDeparture(
            path.first,
            via: catalog.hub(path.first.toHub),
            then: path.last,
            arrives: catalog.hub(path.last.toHub),
          ),
    ];
    if (departures.isEmpty) continue;
    int key(NearbyDeparture d) => clockMinutes(d.route.departs) ?? 9999;
    departures.sort((a, b) => key(a).compareTo(key(b)));
    out.add(NearbyStation(hub: hub, access: access, departures: departures));
  }
  out.sort((a, b) => a.access.roadKm.compareTo(b.access.roadKm));
  return out;
}

/// "21:03" → "9:03 PM".
String formatClock12(String hhmm) {
  final m = clockMinutes(hhmm);
  if (m == null) return hhmm;
  final h = (m ~/ 60) % 24, min = m % 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${min.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}

/// The modes that can reach [toId] at all in [day]'s month, when no
/// starting point is known: bus and taxi always, a train only with a
/// station within [RouteModesCatalog.maxHubRoadKm], a flight only with an
/// airport within it. Null when the place is unknown, so callers keep
/// every option rather than guess.
List<TransportMode>? reachableModes(
  RouteModesCatalog catalog,
  String toId, {
  DateTime? day,
}) {
  final to = catalog.find(toId);
  if (to == null) return null;
  final month = (day ?? DateTime.now()).month;
  bool near(List<HubAccess> access) => access.any(
    (a) => a.roadKm <= catalog.maxHubRoadKm && a.openIn(month),
  );
  return [
    TransportMode.bus,
    if (near(to.railheads)) TransportMode.train,
    if (near(to.airports)) TransportMode.flight,
    TransportMode.taxi,
  ];
}

/// The chips, in order.
const _chipModes = [
  TransportMode.bus,
  TransportMode.train,
  TransportMode.flight,
  TransportMode.taxi,
];

/// Chains of up to two trains / flights from [start] that end at one of
/// [ends].
List<List<HubRoute>> _paths(
  List<HubRoute> routes,
  String start,
  Set<String> ends,
) {
  final paths = <List<HubRoute>>[];
  for (final first in routes.where((r) => r.fromHub == start)) {
    if (ends.contains(first.toHub)) paths.add([first]);
    for (final second in routes.where((r) => r.fromHub == first.toHub)) {
      if (second.toHub != start && ends.contains(second.toHub)) {
        paths.add([first, second]);
      }
    }
  }
  return paths;
}

JourneyLeg _scheduledLeg(
  RouteModesCatalog catalog,
  HubRoute route,
  bool winter,
) => JourneyLeg(
  mode: route.mode,
  from: catalog.hub(route.fromHub)?.name ?? route.fromHub,
  to: catalog.hub(route.toHub)?.name ?? route.toHub,
  minutes: route.minutes,
  operator: route.operator,
  name: route.name,
  departs: route.departs,
  bookingUrl: catalog.booking[route.operator],
  approximate: route.approximate,
  snowRisk: winter && route.winterSnow,
  classes: route.classes,
  bookingTip: route.mode == TransportMode.train ? catalog.trainTip : null,
);

JourneyLeg _busLeg(
  RouteModesCatalog catalog,
  BusRide bus,
  String from,
  String to,
  bool snowRisk, {
  int? waitMinutes,
}) => JourneyLeg(
  mode: bus.bookable ? TransportMode.bus : TransportMode.jeep,
  from: from,
  to: to,
  minutes: bus.minutes,
  operator: bus.operator,
  name: bus.name,
  departs: bus.departs,
  fareInr: bus.fareInr,
  bookingUrl: bus.bookable
      ? catalog.booking[bus.operator] ?? catalog.booking['bus']
      : null,
  approximate: bus.approximate,
  snowRisk: snowRisk,
  waitMinutes: waitMinutes,
);

JourneyLeg _taxiLeg(
  RouteModesCatalog catalog,
  String from,
  String to,
  double km,
  int minutes,
  bool snowRisk,
) => JourneyLeg(
  mode: TransportMode.taxi,
  from: from,
  to: to,
  minutes: minutes,
  fareInr: math.max(catalog.taxiMinimum, (km * catalog.taxiPerKmMin).round()),
  fareMaxInr: math.max(
    catalog.taxiMinimum,
    (km * catalog.taxiPerKmMax).round(),
  ),
  snowRisk: snowRisk,
  roadKm: km,
);

/// The road between two places the table has no distance for: straight line
/// × 1.3 on the plains, × 1.6 in the hills.
double _roughRoadKm(TravelPlace from, TravelPlace to) {
  const distance = Distance();
  final km = distance(from.location, to.location) / 1000;
  return (km * (from.hilly || to.hilly ? 1.6 : 1.3)).roundToDouble();
}

/// Marks the best journey: fewest minutes, counting 45 minutes for each
/// change and an hour for every two hours by taxi (cost and fatigue). A
/// public option wins over taxi-only when one exists.
/// Marks the journey to suggest. On a budget or moderate trip a flight is
/// only suggested when nothing on the ground runs, and an overnight bus or
/// train wins when there is one (it saves a hotel night and a day). Then
/// the shortest door to door, counting changes and taxi time against it.
List<JourneyOption> _withSuggestion(
  List<JourneyOption> options, [
  TripBudget? budget,
]) {
  int score(JourneyOption o) {
    final taxi = o.legs
        .where((l) => l.mode == TransportMode.taxi)
        .fold(0, (sum, l) => sum + l.minutes);
    return o.totalMinutes + o.transfers * 45 + taxi ~/ 2;
  }

  final public = [
    for (final option in options)
      if (option.modes.any((m) => m != TransportMode.taxi)) option,
  ];
  var pool = public.isEmpty ? [...options] : public;
  if (budget != null && budget != TripBudget.luxury) {
    final ground = [
      for (final option in pool)
        if (!option.modes.contains(TransportMode.flight)) option,
    ];
    if (ground.isNotEmpty) pool = ground;
    final overnight = [
      for (final option in pool)
        if (option.overnight) option,
    ];
    if (overnight.isNotEmpty) pool = overnight;
  }
  pool.sort((a, b) => score(a).compareTo(score(b)));
  final best = pool.first;
  final rest = [
    for (final option in options)
      if (!identical(option, best)) option,
  ]..sort((a, b) => a.totalMinutes.compareTo(b.totalMinutes));
  return [best.copyWith(suggested: true), ...rest];
}

/// "No trains or flights go to Kalpa." or "Trains go as far as Shimla
/// station; flights land at Chandigarh airport." Buses are only called
/// missing when the timetable was asked ([busesKnown]).
String? _why(
  RouteModesCatalog catalog,
  TravelPlace to,
  List<TransportMode> modes, {
  required bool busesKnown,
}) {
  final missing = [
    for (final mode in _chipModes)
      if (mode != TransportMode.taxi &&
          (busesKnown || mode != TransportMode.bus) &&
          !modes.contains(mode))
        mode,
  ];
  final parts = <String>[];
  if (missing.isNotEmpty) {
    parts.add(
      'No ${missing.map((m) => m.plural).join(' or ')} go to ${to.name}',
    );
    // Where the nearest one is, when it's too far to count: "the nearest
    // are Shimla station, 245 km, and Chandigarh airport, 345 km".
    final far = <String>[];
    for (final (mode, access) in [
      (TransportMode.train, to.railheads),
      (TransportMode.flight, to.airports),
    ]) {
      if (!missing.contains(mode) || access.isEmpty) continue;
      final closest = access.reduce((a, b) => a.roadKm <= b.roadKm ? a : b);
      if (closest.roadKm <= catalog.maxHubRoadKm) continue;
      final hub = catalog.hub(closest.hubId);
      if (hub != null) far.add('${hub.name}, ${closest.roadKm.round()} km');
    }
    if (far.length == 1) parts.add('the nearest is ${far.single}');
    if (far.length > 1) parts.add('the nearest are ${far.join(', and ')}');
  }
  final hasStation = to.railheads.any((a) => a.roadKm == 0);
  if (modes.contains(TransportMode.train) &&
      !hasStation &&
      to.railheads.isNotEmpty) {
    final hub = catalog.hub(to.railheads.first.hubId);
    if (hub != null) parts.add('trains go as far as ${hub.name}');
  }
  final hasAirport = to.airports.any((a) => a.roadKm <= 20);
  if (modes.contains(TransportMode.flight) &&
      !hasAirport &&
      to.airports.isNotEmpty) {
    final hub = catalog.hub(to.airports.first.hubId);
    if (hub != null) parts.add('flights land at ${hub.name}');
  }
  if (parts.isEmpty) return null;
  final line = parts.join('; ');
  return '${line[0].toUpperCase()}${line.substring(1)}.';
}

/// For the planner prompt: the ways that exist, so the AI never suggests a
/// train or flight that doesn't run.
String modesPromptSection(TravelModes modes) {
  final buffer = StringBuffer()
    ..writeln(
      'Ways to get from ${modes.from} to ${modes.to} (only these exist; '
      'never suggest another train, flight or bus):',
    );
  for (final option in modes.options) {
    final legs = [
      for (final leg in option.legs)
        '${leg.mode.label} ${leg.from} → ${leg.to}'
            '${leg.name == null ? '' : ' (${leg.name})'}',
    ].join(', ');
    final mark = option.suggested ? '[suggested] ' : '';
    buffer.writeln(
      '- $mark$legs, about ${formatJourneyMinutes(option.totalMinutes)}',
    );
  }
  final missing = [
    for (final mode in const [TransportMode.train, TransportMode.flight])
      if (!modes.modes.contains(mode)) mode.plural,
  ];
  if (missing.isNotEmpty) {
    buffer.writeln('There are no ${missing.join(' or ')} on this route.');
  }
  return buffer.toString();
}

/// 670 → "11h 10m".
String formatJourneyMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// The train class to suggest for [budget] from [classes] (cheapest
/// first): the cheapest on a budget (sleeper when there is one), the
/// cheapest AC class when comfortable (3A, CC), 2A for luxury where the
/// train has it, else its best. Null without classes.
String? trainClassFor(List<String> classes, TripBudget budget) {
  if (classes.isEmpty) return null;
  // Sleeper and general aren't AC: skip them unless that's all there is.
  final ac = [
    for (final c in classes)
      if (c != 'SL' && c != '2S' && c != 'GN') c,
  ];
  final pick = ac.isEmpty ? classes : ac;
  return switch (budget) {
    TripBudget.budget => classes.first,
    TripBudget.moderate => pick.first,
    TripBudget.luxury => classes.contains('2A') ? '2A' : pick.last,
  };
}

/// Labels for comparing journeys per person.
enum JourneyLabel {
  cheapest('Cheapest'),
  fastest('Fastest'),
  bestValue('Best value');

  const JourneyLabel(this.text);
  final String text;
}

/// Which of [options] is the cheapest, the fastest and the best value per
/// person. Fastest counts waits between legs. Cheapest and best value are
/// only given among options with every fare listed, and only when two or
/// more have one; best value adds [hotelNightPerPerson] to a journey that
/// isn't overnight, as an overnight one replaces a hotel night. Ties go to
/// the faster journey.
Map<JourneyOption, Set<JourneyLabel>> journeyLabels(
  List<JourneyOption> options, {
  int travellers = 1,
  int hotelNightPerPerson = 0,
}) {
  final labels = Map<JourneyOption, Set<JourneyLabel>>.identity();
  if (options.length < 2) return labels;
  void mark(JourneyOption option, JourneyLabel label) =>
      labels.putIfAbsent(option, () => {}).add(label);
  int time(JourneyOption o) => o.totalMinutes + o.waitMinutes;

  final fastest = options.reduce((a, b) => time(b) < time(a) ? b : a);
  mark(fastest, JourneyLabel.fastest);

  final priced = [
    for (final option in options)
      if (option.farePerPerson(travellers) case (final low, _))
        (option: option, fare: low),
  ];
  if (priced.length >= 2) {
    int byFare(int a, int b, JourneyOption x, JourneyOption y) =>
        a != b ? a.compareTo(b) : time(x).compareTo(time(y));
    final cheapest = [...priced]
      ..sort((a, b) => byFare(a.fare, b.fare, a.option, b.option));
    mark(cheapest.first.option, JourneyLabel.cheapest);
    int value(({JourneyOption option, int fare}) p) =>
        p.fare + (p.option.overnight ? 0 : hotelNightPerPerson);
    final best = [...priced]
      ..sort((a, b) => byFare(value(a), value(b), a.option, b.option));
    mark(best.first.option, JourneyLabel.bestValue);
  }
  return labels;
}
