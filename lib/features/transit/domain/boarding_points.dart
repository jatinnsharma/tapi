import '../../planner/domain/trip_extras.dart' show formatRupees;
import '../../planner/domain/trip_leg.dart';
import 'transit.dart';
import 'transit_index.dart';

/// One way home (or onward) from where the traveller is: a direct bus, the
/// nearest place to get on it, and the taxi to that place.
class BoardingOption {
  const BoardingOption({
    required this.trip,
    required this.roadKm,
    this.taxi,
    this.localRide,
  });

  /// The bus, from the stop to get on at.
  final TransitTrip trip;

  /// Road kilometres to that stop; 0 when the bus calls where they are.
  final int roadKm;

  /// The taxi to that stop; null when none is needed.
  final TaxiEstimate? taxi;

  /// The shuttle or local bus to that stop in time for [trip], which saves
  /// the taxi; null when none runs in time.
  final TransitTrip? localRide;

  TransitStop get boardAt => trip.from;

  /// Whether the stop to get on at is somewhere else.
  bool get isAway => roadKm > 0;
}

/// The legs to save on the trip for [option]: the shuttle or local bus to
/// it, else the taxi, if either is needed, then the bus.
List<TripLeg> legsFor(BoardingOption option, TransitStop from) => [
  if (option.localRide case final ride?)
    ride.toTripLeg()
  else if (option.taxi case final taxi?)
    TripLeg(
      mode: TripLegMode.cab,
      from: from.town,
      to: option.boardAt.town,
      durationMinutes: _taxiMinutes(taxi.km, from, option.boardAt),
      note:
          'About ${taxi.km} km, roughly ${formatRupees(taxi.low)} to '
          '${formatRupees(taxi.high)} for the car. Agree the fare first.',
    ),
  option.trip.toTripLeg(),
];

/// About how long a taxi takes over [km] of road, slower in the hills.
int _taxiMinutes(int km, TransitStop a, TransitStop b) {
  final hills = (a.altitudeM ?? 0) > 1000 || (b.altitudeM ?? 0) > 1000;
  return (km / (hills ? 25 : 40) * 60).ceil();
}

/// A bus stand further on that isn't worth paying a taxi to reach, because
/// a bus for the same place can be caught on the way (Reckong Peo, going
/// home from Chitkul: the bus passes Sangla and Karcham).
class SkippableHub {
  const SkippableHub({
    required this.hub,
    required this.hubKm,
    required this.instead,
    this.hubTaxi,
  });

  final TransitStop hub;

  /// Road kilometres from the traveller to [hub].
  final int hubKm;
  final TaxiEstimate? hubTaxi;

  /// The bus to take, boarding nearer than [hub].
  final BoardingOption instead;

  /// What the shorter taxi saves, low and high, for the whole car. Compares
  /// the same rate on both roads, so it's a saving and not a spread of
  /// rates. Null without road distances.
  (int, int)? get saves {
    final far = hubTaxi;
    if (far == null) return null;
    final near = instead.taxi;
    final low = far.low - (near?.low ?? 0);
    final high = far.high - (near?.high ?? 0);
    return low <= 0 || high <= 0 ? null : (low, high);
  }
}

/// Every direct bus from around [from] to [to], each with the nearest stop
/// (by road, within [maxTaxiKm]) to get on it. Buses that need no taxi come
/// first, then the shortest taxi, then by departure.
///
/// Only roads and buses in the timetable are used: nothing here guesses a
/// stop, a bus or a distance.
List<BoardingOption> boardingOptions(
  TransitIndex index,
  TransitStop from,
  TransitStop to, {
  int maxTaxiKm = 80,
}) {
  if (from.id == to.id) return const [];
  final direct = index.roadKm(from.id, to.id);
  final nearest = <String, BoardingOption>{};
  for (final stop in index.stops.values) {
    if (stop.id == to.id) continue;
    final km = index.roadKm(from.id, stop.id);
    if (km == null || km > maxTaxiKm) continue;
    // A stop next to the destination isn't a place to start the bus from.
    if (direct != null && km >= direct) continue;
    for (final trip in index.trips(stop.id, to.id)) {
      final key = '${trip.service.id}@${_firstDeparture(trip)}';
      final best = nearest[key];
      if (best != null && best.roadKm <= km) continue;
      nearest[key] = BoardingOption(
        trip: trip,
        roadKm: km,
        taxi: km == 0 ? null : index.taxiEstimate(from.id, stop.id),
        localRide: km == 0 ? null : _localRide(index, from, trip),
      );
    }
  }
  return nearest.values.toList()..sort((a, b) {
    final byTaxi = a.roadKm.compareTo(b.roadKm);
    return byTaxi != 0 ? byTaxi : a.trip.departs.compareTo(b.trip.departs);
  });
}

/// The places on the way at which [trip]'s bus can also be caught, going
/// from [from]: Chitkul's bus passes Rakcham, Sangla, Karcham and Tapri. In
/// the order it reaches them, within [maxKm] by road.
List<TransitTrip> alsoStopsAt(
  TransitIndex index,
  TransitTrip trip, {
  int maxKm = 80,
}) {
  final calls = trip.service.calls;
  final start = calls.indexWhere((c) => c.stopId == trip.from.id);
  final end = calls.indexWhere((c) => c.stopId == trip.to.id);
  final out = <TransitTrip>[];
  for (var i = start + 1; i < end; i++) {
    final stop = index.stop(calls[i].stopId);
    final km = index.roadKm(trip.from.id, calls[i].stopId);
    if (stop == null || km == null || km > maxKm) continue;
    out.add(
      TransitTrip(
        service: trip.service,
        from: stop,
        to: trip.to,
        departs: trip.departs + calls[i].at - calls[start].at,
        durationMinutes: calls[end].at - calls[i].at,
        isShuttle: trip.isShuttle,
      ),
    );
  }
  return out;
}

/// The bus stand past which a taxi is wasted money, or null when there's
/// none: the stop with the most direct buses to [to] (the one people are
/// told to go to) whose road from [from] goes through a nearer place to get
/// on one.
///
/// [hub] checks one stand (the trip's base, say) instead of looking for
/// one. A bus known only from travel guides ([TransitService.approximate])
/// is never the reason to skip a stand: turning up for one that doesn't run
/// costs more than the taxi.
SkippableHub? skippableHub(
  TransitIndex index,
  TransitStop from,
  TransitStop to, {
  TransitStop? hub,
  int maxTaxiKm = 80,
}) {
  final options = [
    for (final o in boardingOptions(index, from, to, maxTaxiKm: maxTaxiKm))
      if (!o.trip.service.approximate) o,
  ];
  if (options.isEmpty) return null;

  SkippableHub? best;
  var bestBuses = 0;
  final hubs = hub == null ? index.stops.values : [hub];
  for (final h in hubs) {
    if (h.id == from.id || h.id == to.id || h.roadside) continue;
    final hubKm = index.roadKm(from.id, h.id);
    if (hubKm == null || hubKm > maxTaxiKm) continue;
    // Only a stand people really go to for this journey, and not one the
    // bus itself goes on to.
    final buses = index.trips(h.id, to.id).length;
    if (buses == 0) continue;
    for (final o in options) {
      if (o.boardAt.id == h.id || o.roadKm >= hubKm) continue;
      if (o.trip.service.calls.any((c) => c.stopId == h.id)) continue;
      // Someone at a busy stand isn't thinking of going to a smaller one.
      if (buses <= index.trips(o.boardAt.id, to.id).length) continue;
      // The place to get on must be on the road to the stand (a little
      // slack: road distances are rounded).
      final onward = index.roadKm(o.boardAt.id, h.id);
      if (onward == null || o.roadKm + onward > hubKm + 3) continue;
      if (best == null ||
          buses > bestBuses ||
          (buses == bestBuses && hubKm > best.hubKm)) {
        bestBuses = buses;
        best = SkippableHub(
          hub: h,
          hubKm: hubKm,
          hubTaxi: index.taxiEstimate(from.id, h.id),
          instead: o,
        );
      }
      break;
    }
  }
  return best;
}

/// The latest local ride from [from] that gets to where [bus] is boarded
/// with [spare] minutes in hand, the same day, without waiting there more
/// than [maxWait].
TransitTrip? _localRide(
  TransitIndex index,
  TransitStop from,
  TransitTrip bus, {
  int spare = 20,
  int maxWait = 240,
}) {
  TransitTrip? best;
  for (final t in index.trips(from.id, bus.from.id, expandShuttles: true)) {
    // The bus itself, already boarded where they are, isn't a ride to it.
    if (t.service.id == bus.service.id) continue;
    final wait = bus.departs - t.arrives;
    if (wait < spare || wait > maxWait) continue;
    if (best == null || t.departs > best.departs) best = t;
  }
  return best;
}

/// When the bus leaves its first stop: the same bus from any of its stops.
int _firstDeparture(TransitTrip trip) {
  final at = trip.service.calls.firstWhere((c) => c.stopId == trip.from.id).at;
  return ((trip.departs - at) % 1440 + 1440) % 1440;
}

/// Where to get off on the way there, when a bus goes past the turning to
/// the destination and the next one comes back to it: Karcham for Sangla,
/// 24 km before Reckong Peo.
class GetOffEarly {
  const GetOffEarly({
    required this.at,
    required this.hub,
    required this.to,
    required this.beforeHubKm,
    required this.remainingKm,
    required this.onward,
    this.taxi,
  });

  final TransitStop at;

  /// The stand the bus goes on to, where the change is planned.
  final TransitStop hub;
  final TransitStop to;

  /// Road kilometres from [at] to [hub], and from [at] to [to].
  final int beforeHubKm;
  final int remainingKm;

  /// The planned bus from [hub], which comes back past [at].
  final TransitTrip onward;

  /// The taxi from [at] to [to].
  final TaxiEstimate? taxi;

  /// What staying on to [hub] adds.
  int get savesKm => beforeHubKm * 2;
}

/// The place to get off early on [journey], or null when its last stretch
/// doesn't double back. Worked out from the road distances alone, so it
/// holds for any road in the timetable: the place must lie on the way to the
/// last change and on the way from it (within [slackKm], as distances are
/// rounded), save at least [minSavesKm], and be a short ride
/// ([maxRemainingKm]) from the destination.
GetOffEarly? getOffEarlier(
  TransitIndex index,
  TransitJourney journey, {
  int minSavesKm = 20,
  int maxRemainingKm = 60,
  int slackKm = 3,
}) {
  if (journey.changes == 0) return null;
  final a = journey.trips[journey.trips.length - 2];
  final b = journey.last;
  final hub = a.to;
  final whole = index.roadKm(a.from.id, hub.id);
  final onward = index.roadKm(hub.id, b.to.id);
  if (whole == null || onward == null) return null;
  GetOffEarly? best;
  for (final s in index.stops.values) {
    if ({a.from.id, hub.id, b.to.id}.contains(s.id)) continue;
    final toHub = index.roadKm(s.id, hub.id);
    final there = index.roadKm(a.from.id, s.id);
    final rest = index.roadKm(s.id, b.to.id);
    if (toHub == null || there == null || rest == null) continue;
    if (toHub * 2 < minSavesKm || rest > maxRemainingKm) continue;
    if (there + toHub > whole + slackKm) continue;
    if (toHub + rest > onward + slackKm) continue;
    if (best != null && best.remainingKm <= rest) continue;
    best = GetOffEarly(
      at: s,
      hub: hub,
      to: b.to,
      beforeHubKm: toHub,
      remainingKm: rest,
      onward: b,
      taxi: index.taxiEstimate(s.id, b.to.id),
    );
  }
  return best;
}
