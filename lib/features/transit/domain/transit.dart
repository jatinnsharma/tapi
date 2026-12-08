import 'package:latlong2/latlong.dart';

import '../../planner/domain/trip_leg.dart';

/// A bus stand or pickup point, e.g. "Chandigarh ISBT Sector 43".
class TransitStop {
  const TransitStop({
    required this.id,
    required this.name,
    required this.town,
    required this.region,
    required this.latitude,
    required this.longitude,
    this.aliases = const [],
    this.boardingPoints = const [],
  });

  final String id;
  final String name;

  /// The town people say, e.g. "Reckong Peo".
  final String town;

  /// State or union territory, e.g. "Himachal Pradesh".
  final String region;
  final double latitude;
  final double longitude;

  /// Other names, lower case: "recong peo", "peo", "isbt 43".
  final List<String> aliases;

  /// Exact places to stand, e.g. "Opposite ISBT Sector 43".
  final List<String> boardingPoints;

  LatLng get location => LatLng(latitude, longitude);

  factory TransitStop.fromJson(Map<String, dynamic> json) => TransitStop(
    id: json['id'] as String,
    name: json['name'] as String,
    town: json['town'] as String? ?? json['name'] as String,
    region: json['region'] as String? ?? '',
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    aliases: [
      for (final a in (json['aliases'] as List<dynamic>? ?? const []))
        a.toString().toLowerCase(),
    ],
    boardingPoints: [
      for (final b in (json['boardingPoints'] as List<dynamic>? ?? const []))
        b.toString(),
    ],
  );
}

/// A service calls at [stop] [at] minutes after it leaves its first stop.
class TransitCall {
  const TransitCall(this.stopId, this.at);

  final String stopId;
  final int at;
}

/// A shuttle with no timetable: "every 20 min from 7:00 to 18:00".
class TransitFrequency {
  const TransitFrequency({
    required this.everyMinutes,
    required this.first,
    required this.last,
  });

  final int everyMinutes;

  /// Minutes after midnight.
  final int first;
  final int last;
}

/// One bus line (or shuttle) with the stops it calls at and when it leaves
/// its first stop.
class TransitService {
  const TransitService({
    required this.id,
    required this.operator,
    required this.serviceClass,
    required this.mode,
    required this.calls,
    this.departures = const [],
    this.frequency,
    this.fareInr,
    this.boardingPoint,
    this.notes,
    this.source,
    this.approximate = false,
  });

  final String id;
  final String operator;
  final String serviceClass;
  final TripLegMode mode;
  final List<TransitCall> calls;

  /// Departure times from the first stop, minutes after midnight.
  final List<int> departures;
  final TransitFrequency? frequency;

  /// Fare for the whole route; null when it varies or isn't known.
  final int? fareInr;
  final String? boardingPoint;
  final String? notes;
  final String? source;
  final bool approximate;

  String get title => '$operator $serviceClass';

  factory TransitService.fromJson(Map<String, dynamic> json) {
    final freq = json['frequency'] as Map<String, dynamic>?;
    return TransitService(
      id: json['id'] as String,
      operator: json['operator'] as String,
      serviceClass: json['serviceClass'] as String? ?? '',
      mode: TripLegMode.parse(json['mode'] as String?),
      calls: [
        for (final c in json['calls'] as List<dynamic>)
          TransitCall(
            (c as Map<String, dynamic>)['stop'] as String,
            (c['at'] as num).toInt(),
          ),
      ],
      departures: [
        for (final d in (json['departures'] as List<dynamic>? ?? const []))
          ?parseClock(d.toString()),
      ]..sort(),
      frequency: freq == null
          ? null
          : TransitFrequency(
              everyMinutes: (freq['everyMinutes'] as num).toInt(),
              first: parseClock(freq['first'] as String?) ?? 0,
              last: parseClock(freq['last'] as String?) ?? 1439,
            ),
      fareInr: (json['fareInr'] as num?)?.toInt(),
      boardingPoint: json['boardingPoint'] as String?,
      notes: json['notes'] as String?,
      source: json['source'] as String?,
      approximate: json['approximate'] as bool? ?? false,
    );
  }
}

/// A ride on one service between two of its stops, leaving at a set time.
class TransitTrip {
  const TransitTrip({
    required this.service,
    required this.from,
    required this.to,
    required this.departs,
    required this.durationMinutes,
    this.isShuttle = false,
  });

  final TransitService service;
  final TransitStop from;
  final TransitStop to;

  /// Minutes after midnight on the day the ride starts (may pass 1440 when
  /// it's the second leg of an overnight journey).
  final int departs;
  final int durationMinutes;

  /// From a shuttle: [departs] is one possible time, not a fixed bus.
  final bool isShuttle;

  int get arrives => departs + durationMinutes;

  /// The fare, when the ride covers the whole route it's listed for.
  int? get fareInr {
    final calls = service.calls;
    final coversRoute =
        calls.first.stopId == from.id && calls.last.stopId == to.id;
    return coversRoute ? service.fareInr : null;
  }

  /// Where to board: the service's own point at its first stop, otherwise
  /// the stop itself.
  String get boardingPoint =>
      service.calls.first.stopId == from.id && service.boardingPoint != null
      ? service.boardingPoint!
      : from.name;

  /// "Every 20 min, 7:00 AM – 6:00 PM" for shuttles; null for timed buses.
  String? get frequencyLabel {
    final f = service.frequency;
    if (!isShuttle || f == null) return null;
    final offset = service.calls.firstWhere((c) => c.stopId == from.id).at;
    return 'Every ${f.everyMinutes} min, '
        '${formatClock(f.first + offset)} – ${formatClock(f.last + offset)}';
  }

  TransitTrip shiftedBy(int minutes) => TransitTrip(
    service: service,
    from: from,
    to: to,
    departs: departs + minutes,
    durationMinutes: durationMinutes,
    isShuttle: isShuttle,
  );

  TripLeg toTripLeg() => TripLeg(
    mode: service.mode,
    from: from.town,
    to: to.town,
    departs: toClockString(departs),
    durationMinutes: durationMinutes,
    operator: service.operator,
    serviceName: service.serviceClass,
    boardingPoint: boardingPoint,
    fareInr: fareInr,
    note: isShuttle ? frequencyLabel : service.notes,
    approximate: service.approximate,
  );
}

/// One or more rides that together get from A to B.
class TransitJourney {
  const TransitJourney(this.trips);

  final List<TransitTrip> trips;

  TransitTrip get first => trips.first;
  TransitTrip get last => trips.last;

  int get departs => first.departs;
  int get arrives => last.arrives;
  int get totalMinutes => arrives - departs;
  int get changes => trips.length - 1;

  /// The fare when every ride has a known fare.
  int? get fareInr {
    var total = 0;
    for (final t in trips) {
      final fare = t.fareInr;
      if (fare == null) return null;
      total += fare;
    }
    return total;
  }

  List<TripLeg> toTripLegs() => [for (final t in trips) t.toTripLeg()];
}
