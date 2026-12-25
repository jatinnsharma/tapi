import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../planner/domain/planner_input.dart' show TripBudget;
import '../../planner/domain/trip_leg.dart' show TripLegMode;
import 'transit.dart';

/// Every known stop and service, with the lookups the planner needs: which
/// buses go from A to B, with one change if needed, and the last one of the
/// day.
class TransitIndex {
  TransitIndex({
    required List<TransitStop> stops,
    required this.services,
    this.checkedOn,
    this.disclaimer,
    this.taxi = const TaxiRates(),
  }) : stops = {for (final s in stops) s.id: s};

  factory TransitIndex.empty() => TransitIndex(stops: const [], services: const []);

  factory TransitIndex.fromJson(Map<String, dynamic> json) {
    final stops = [
      for (final s in json['stops'] as List<dynamic>? ?? const [])
        TransitStop.fromJson(s as Map<String, dynamic>),
    ];
    final known = {for (final s in stops) s.id};
    final services = [
      for (final s in json['services'] as List<dynamic>? ?? const [])
        TransitService.fromJson(s as Map<String, dynamic>),
    ]
        // A service that names an unknown stop, or has fewer than two stops,
        // is a data error: leave it out rather than crash.
        .where(
          (s) => s.calls.length >= 2 && s.calls.every((c) => known.contains(c.stopId)),
        )
        .toList();
    return TransitIndex(
      stops: stops,
      services: services,
      checkedOn: json['checkedOn'] as String?,
      disclaimer: json['disclaimer'] as String?,
      taxi: TaxiRates.fromJson(json['taxi'] as Map<String, dynamic>?),
    );
  }

  final Map<String, TransitStop> stops;
  final List<TransitService> services;

  /// When the timetable was last checked, e.g. "2026-12-08".
  final String? checkedOn;
  final String? disclaimer;
  final TaxiRates taxi;

  static const Distance _distance = Distance();

  /// [journeys] results, which the itinerary asks for on every rebuild.
  final Map<String, List<TransitJourney>> _journeyCache = {};
  final Map<String, List<TransitTrip>> _tripCache = {};
  final Map<int, TransitIndex> _byMonth = {};

  bool get isEmpty => services.isEmpty;

  /// This timetable without the seasonal services that don't run in
  /// [month] (the Manali–Kaza bus in winter, say).
  TransitIndex forMonth(int month) {
    if (services.every((s) => s.runsIn(month))) return this;
    return _byMonth[month] ??= TransitIndex(
      stops: stops.values.toList(),
      services: [
        for (final s in services)
          if (s.runsIn(month)) s,
      ],
      checkedOn: checkedOn,
      disclaimer: disclaimer,
      taxi: taxi,
    );
  }

  TransitStop? stop(String id) => stops[id];

  static String normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9ऀ-ॿ]+'), ' ')
      .trim();

  /// The stop a place name refers to: "Recong Peo", "Chandigarh, Punjab",
  /// "Kinnaur (Kalpa & Chitkul)". Exact names win, then the longest alias
  /// found as whole words in [query].
  TransitStop? matchStop(String? query) {
    if (query == null) return null;
    final q = normalize(query);
    if (q.isEmpty) return null;

    for (final s in stops.values) {
      final names = [s.id, s.name, s.town, ...s.aliases].map(normalize);
      if (names.contains(q)) return s;
    }

    TransitStop? best;
    var bestLength = 0;
    final padded = ' $q ';
    for (final s in stops.values) {
      for (final name in [s.town, ...s.aliases].map(normalize)) {
        if (name.length < 3) continue;
        if (padded.contains(' $name ') && name.length > bestLength) {
          best = s;
          bestLength = name.length;
        }
      }
    }
    return best;
  }

  /// The closest stop to [point], if one is within [maxKm].
  TransitStop? nearestStop(LatLng point, {double maxKm = 15}) {
    TransitStop? best;
    var bestMeters = maxKm * 1000;
    for (final s in stops.values) {
      final meters = _distance(point, s.location);
      if (meters <= bestMeters) {
        best = s;
        bestMeters = meters;
      }
    }
    return best;
  }

  /// A stop for a place known by name, position or both: the name first,
  /// then the closest stop within [maxKm].
  TransitStop? resolve({String? name, LatLng? point, double maxKm = 15}) {
    return matchStop(name) ??
        (point == null ? null : nearestStop(point, maxKm: maxKm));
  }

  /// Direct rides from [fromId] to [toId], by departure time. A shuttle
  /// gives every run when [expandShuttles] is true, otherwise just its first
  /// run (marked as a shuttle).
  List<TransitTrip> trips(
    String fromId,
    String toId, {
    bool expandShuttles = false,
  }) {
    final from = stops[fromId];
    final to = stops[toId];
    if (from == null || to == null || fromId == toId) return const [];
    final key = '$fromId|$toId|$expandShuttles';
    final cached = _tripCache[key];
    if (cached != null) return cached;

    final out = <TransitTrip>[];
    for (final service in services) {
      final i = service.calls.indexWhere((c) => c.stopId == fromId);
      if (i < 0) continue;
      final j = service.calls.indexWhere((c) => c.stopId == toId, i + 1);
      if (j < 0) continue;
      final offset = service.calls[i].at;
      final duration = service.calls[j].at - offset;
      if (duration <= 0) continue;

      for (final d in service.departures) {
        out.add(
          TransitTrip(
            service: service,
            from: from,
            to: to,
            departs: (d + offset) % 1440,
            durationMinutes: duration,
          ),
        );
      }
      final f = service.frequency;
      if (f != null && f.everyMinutes > 0) {
        for (var t = f.first; t <= f.last; t += f.everyMinutes) {
          out.add(
            TransitTrip(
              service: service,
              from: from,
              to: to,
              departs: (t + offset) % 1440,
              durationMinutes: duration,
              isShuttle: true,
            ),
          );
          if (!expandShuttles) break;
        }
      }
    }
    out.sort((a, b) => a.departs.compareTo(b.departs));
    return _tripCache[key] = List.unmodifiable(out);
  }

  /// The last ride of the day from [fromId] to [toId] (for a shuttle, its
  /// last run), or null when nothing runs.
  TransitTrip? lastTrip(String fromId, String toId) {
    final all = trips(fromId, toId, expandShuttles: true);
    return all.isEmpty ? null : all.last;
  }

  /// Ways to get from [fromId] to [toId]: direct rides and journeys with up
  /// to [maxChanges] changes (Chitkul → Sangla → Peo → Kalpa needs two),
  /// leaving at least [minChange] minutes to change and waiting at most
  /// [maxWait] at any stop. Pointless journeys are dropped: one with changes
  /// that another beats, or that takes far longer than the quickest direct
  /// bus. Sorted by departure.
  ///
  /// Shuttles start the journey on their first run of the day unless
  /// [expandShuttles] is true, which gives every run (to find the next one
  /// after a time, or the last of the day).
  List<TransitJourney> journeys(
    String fromId,
    String toId, {
    int minChange = 20,
    int maxWait = 8 * 60,
    int maxChanges = 2,
    int limit = 8,
    bool expandShuttles = false,
  }) {
    if (!stops.containsKey(fromId) || !stops.containsKey(toId)) return const [];
    if (fromId == toId) return const [];

    final key = [
      fromId, toId, minChange, maxWait, maxChanges, limit, expandShuttles,
    ].join('|');
    final cached = _journeyCache[key];
    if (cached != null) return List.of(cached);
    final result = _searchJourneys(
      fromId,
      toId,
      minChange: minChange,
      maxWait: maxWait,
      maxChanges: maxChanges,
      limit: limit,
      expandShuttles: expandShuttles,
    );
    _journeyCache[key] = result;
    return List.of(result);
  }

  List<TransitJourney> _searchJourneys(
    String fromId,
    String toId, {
    required int minChange,
    required int maxWait,
    required int maxChanges,
    required int limit,
    required bool expandShuttles,
  }) {
    final found = <TransitJourney>[];

    // From the end of [sofar], the earliest catchable ride to every other
    // stop not yet visited, followed until [toId] or out of changes.
    void extend(List<TransitTrip> sofar, Set<String> visited) {
      final here = sofar.last.to.id;
      if (here == toId) {
        found.add(TransitJourney(_leaveLate(sofar, minChange)));
        return;
      }
      if (sofar.length > maxChanges) return;
      // Nobody should wait hours for a connection at a road junction.
      if (sofar.last.to.roadside) return;
      final ready = sofar.last.arrives + minChange;
      for (final next in stops.keys) {
        if (visited.contains(next)) continue;
        TransitTrip? best;
        for (final b in trips(here, next, expandShuttles: true)) {
          // The same departure time on the first day it can be caught.
          var start = b.departs;
          while (start < ready) {
            start += 1440;
          }
          if (start - sofar.last.arrives > maxWait) continue;
          if (best == null || start < best.departs) {
            best = b.shiftedBy(start - b.departs);
          }
        }
        if (best != null) extend([...sofar, best], {...visited, next});
      }
    }

    for (final next in stops.keys) {
      if (next == fromId) continue;
      for (final first in trips(fromId, next, expandShuttles: expandShuttles)) {
        extend([first], {fromId, next});
      }
    }

    final quickest = found.fold<int?>(
      null,
      (best, j) => best == null || j.totalMinutes < best ? j.totalMinutes : best,
    );
    final kept = [
      for (final j in found)
        if (!found.any((other) => _beats(other, j)))
          if (j.changes == 0 ||
              quickest == null ||
              j.totalMinutes <= quickest * 1.5)
            j,
    ];
    // The same journey can come from two identical listings; keep one.
    final seen = <String>{};
    final unique = [
      for (final j in kept)
        if (seen.add(j.trips.map((t) => '${t.service.id}@${t.departs}').join('>')))
          j,
    ]..sort((a, b) {
        final byDeparture = a.departs.compareTo(b.departs);
        return byDeparture != 0 ? byDeparture : a.arrives.compareTo(b.arrives);
      });
    return unique.take(limit).toList();
  }

  /// The journey to suggest. An overnight bus that gets in the next morning
  /// (by noon) saves a day, so one of those wins when there is one, the
  /// comfier first (Himmani or AC over ordinary), then the earliest in; on
  /// a [TripBudget.budget] trip the cheaper first (ordinary over Volvo),
  /// listed fares before unlisted (the long ride's fare). Otherwise the shortest door to door,
  /// then the fewest changes.
  ///
  /// With [departsFrom] (the earliest minute of the day they can board) or
  /// [arrivesBy] (minutes after midnight of the day it leaves), only
  /// journeys within them count, when there is one.
  TransitJourney? recommended(
    String fromId,
    String toId, {
    TripBudget? budget,
    int? departsFrom,
    int? arrivesBy,
  }) {
    final all = journeys(fromId, toId, limit: 50);
    if (all.isEmpty) return null;
    final inTime = [
      for (final j in all)
        if ((departsFrom == null || j.departs >= departsFrom) &&
            (arrivesBy == null || j.arrives <= arrivesBy))
          j,
    ];
    final options = inTime.isEmpty ? all : inTime;

    final overnight = [
      for (final j in options)
        if (j.departs >= 16 * 60 &&
            j.arrives >= 1440 + 5 * 60 &&
            j.arrives <= 1440 + 12 * 60)
          j,
    ];
    if (overnight.isNotEmpty) {
      // The fare of the long ride (the shuttle up at the end has none).
      int? mainFare(TransitJourney j) => j.trips
          .reduce((x, y) => y.durationMinutes > x.durationMinutes ? y : x)
          .fareInr;
      overnight.sort((a, b) {
        if (budget == TripBudget.budget) {
          final x = mainFare(a);
          final y = mainFare(b);
          if (x != y) {
            if (x == null) return 1;
            if (y == null) return -1;
            return x.compareTo(y);
          }
        }
        final byComfort = comfortOf(b.first.service).compareTo(
          comfortOf(a.first.service),
        );
        return byComfort != 0 ? byComfort : a.arrives.compareTo(b.arrives);
      });
      return overnight.first;
    }

    options.sort((a, b) {
      final byLength = a.totalMinutes.compareTo(b.totalMinutes);
      if (byLength != 0) return byLength;
      final byChanges = a.changes.compareTo(b.changes);
      if (byChanges != 0) return byChanges;
      return a.arrives.compareTo(b.arrives);
    });
    return options.first;
  }

  /// Road kilometres from [fromId] to [toId] along the roads the services
  /// use (shortest path over their legs), or null when no service links
  /// them or the data has no distances.
  int? roadKm(String fromId, String toId) {
    if (fromId == toId) return 0;
    // Undirected road graph: a bus one way means a road both ways.
    final edges = <String, Map<String, int>>{};
    for (final service in services) {
      for (var i = 1; i < service.calls.length; i++) {
        final a = service.calls[i - 1], b = service.calls[i];
        final ka = a.km, kb = b.km;
        if (ka == null || kb == null || kb <= ka) continue;
        final d = kb - ka;
        for (final (x, y) in [(a.stopId, b.stopId), (b.stopId, a.stopId)]) {
          final m = edges.putIfAbsent(x, () => {});
          final old = m[y];
          if (old == null || d < old) m[y] = d;
        }
      }
    }
    // Dijkstra over a handful of stops: a plain scan is plenty.
    final best = <String, int>{fromId: 0};
    final done = <String>{};
    while (true) {
      String? here;
      for (final e in best.entries) {
        if (done.contains(e.key)) continue;
        if (here == null || e.value < best[here]!) here = e.key;
      }
      if (here == null) return null;
      if (here == toId) return best[here];
      done.add(here);
      for (final next in (edges[here] ?? const <String, int>{}).entries) {
        final d = best[here]! + next.value;
        final old = best[next.key];
        if (old == null || d < old) best[next.key] = d;
      }
    }
  }

  /// A rough taxi fare between two stops from [roadKm] and [taxi] rates,
  /// rounded to ₹50; null without a road distance.
  TaxiEstimate? taxiEstimate(String fromId, String toId) {
    final km = roadKm(fromId, toId);
    if (km == null || km == 0) return null;
    int round50(num v) => ((v / 50).round() * 50).toInt();
    final low = round50(km * taxi.perKmLow);
    final high = round50(km * taxi.perKmHigh);
    return TaxiEstimate(
      km,
      low < taxi.minimum ? taxi.minimum : low,
      high < taxi.minimum ? taxi.minimum : high,
    );
  }

  /// Services that call within [km] of [point].
  List<TransitService> servicesNear(LatLng point, {double km = 60}) {
    return [
      for (final service in services)
        if (service.calls.any((c) {
          final s = stops[c.stopId];
          return s != null && _distance(point, s.location) <= km * 1000;
        }))
          service,
    ];
  }

  /// One line per service for an AI prompt: "HRTC Himmani Deluxe (bus):
  /// leaves Chandigarh ISBT Sector 43 at 17:50; Shimla +4h 30m; Reckong Peo
  /// +12h 45m. Fare ₹953."
  String describeForPrompt(TransitService service) {
    final route = [
      for (final c in service.calls)
        c.at == 0
            ? stops[c.stopId]!.name
            : '${stops[c.stopId]!.town} +${_shortDuration(c.at)}',
    ].join('; ');
    final times = [
      if (service.departures.isNotEmpty)
        'leaves at ${service.departures.map(_clock24).join(', ')}',
      if (service.frequency != null)
        'every ~${service.frequency!.everyMinutes} min from '
            '${_clock24(service.frequency!.first)} to ${_clock24(service.frequency!.last)}',
    ].join(' and ');
    final fare = service.fareInr == null ? '' : ' Fare ₹${service.fareInr}.';
    return '- ${service.title} (${service.mode.label.toLowerCase()}), $times: '
        '$route.$fare';
  }

  /// 1 for deluxe, Himmani, Volvo or AC coaches; 0 for ordinary buses.
  static int comfortOf(TransitService service) {
    final text = service.serviceClass.toLowerCase();
    const comfy = ['deluxe', 'himmani', 'volvo', 'a/c', ' ac ', 'semi-sleeper', 'sleeper'];
    return comfy.any((w) => ' $text '.contains(w)) ? 1 : 0;
  }

  /// A frequent intercity bus (Delhi → Chandigarh every half hour) that
  /// starts a journey with a change is taken as late as still makes the
  /// connection, not on its first run of the day with hours to wait.
  static List<TransitTrip> _leaveLate(List<TransitTrip> trips, int minChange) {
    if (trips.length < 2) return List.of(trips);
    final first = trips.first;
    final f = first.service.frequency;
    if (!first.isShuttle ||
        f == null ||
        f.everyMinutes <= 0 ||
        first.service.mode != TripLegMode.bus) {
      return List.of(trips);
    }
    final i = first.service.calls.indexWhere((c) => c.stopId == first.from.id);
    final offset = i < 0 ? 0 : first.service.calls[i].at;
    final run = ((first.departs - offset) % 1440 + 1440) % 1440;
    final slack = trips[1].departs - first.arrives - minChange;
    final steps = math.min(
      (f.last - run) ~/ f.everyMinutes,
      slack ~/ f.everyMinutes,
    );
    if (steps <= 0) return List.of(trips);
    return [first.shiftedBy(steps * f.everyMinutes), ...trips.skip(1)];
  }

  /// Whether [b] is pointless next to [a]: [a] leaves no earlier, arrives no
  /// later and is better in some way. A direct bus is only dropped for a
  /// journey that starts the same way (same bus or same time): two
  /// different direct buses are both worth showing, as the slower one may
  /// be comfier or cheaper.
  static bool _beats(TransitJourney a, TransitJourney b) {
    if (identical(a, b)) return false;
    final noWorse = a.departs >= b.departs && a.arrives <= b.arrives;
    if (!noWorse) return false;
    final better = a.departs > b.departs ||
        a.arrives < b.arrives ||
        a.changes < b.changes;
    if (!better) return false;
    final startsAlike =
        a.departs == b.departs || a.first.service.id == b.first.service.id;
    if (b.changes == 0) return startsAlike;
    // Journeys with changes that end up on the same final ride (both wait
    // for the morning shuttle, say) are both kept when they start on
    // different buses: the earlier one may be the comfier bus.
    return a.arrives < b.arrives || startsAlike || a.changes < b.changes;
  }

  static String _clock24(int minutes) {
    final m = minutes % 1440;
    return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  static String _shortDuration(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }
}
