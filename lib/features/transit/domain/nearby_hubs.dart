import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

// Where transport can be caught around any place in India: bus stands,
// railway stations, airports, and what runs where buses don't (taxi and
// shared jeep stands, ferries, ropeways, metros). Positions come from
// OpenStreetMap, so nothing here depends on one region or one kind of
// transport. Times and fares aren't on the map and are never made up.

/// A kind of place to catch transport.
enum HubType {
  bus('Bus stand', 'bus stands'),
  taxi('Taxi stand', 'taxi stands'),
  train('Railway station', 'railway stations'),
  flight('Airport', 'airports'),
  metro('Metro station', 'metro stations'),
  ferry('Ferry', 'ferries'),
  ropeway('Ropeway', 'ropeways');

  const HubType(this.label, this.plural);
  final String label;
  final String plural;

  static HubType? parse(String? raw) =>
      HubType.values.where((t) => t.name == raw).firstOrNull;
}

/// One bus stand, station, airport...
class NearbyHub {
  const NearbyHub({
    required this.type,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.straightKm,
    this.roadKm,
    this.detourKm,
    this.named = true,
  });

  final HubType type;
  final String name;
  final double latitude;
  final double longitude;

  /// As the crow flies from the place.
  final double straightKm;

  /// By road from the place, when a route was found.
  final double? roadKm;

  /// How many extra road kilometres going home through here costs over
  /// going straight home; null when not worked out. Going 48 km up a valley
  /// for a bus that comes back down past you is a 48 km detour.
  final double? detourKm;

  /// Whether the map gives it a name ("Bus stand" is made from its type
  /// otherwise).
  final bool named;

  LatLng get location => LatLng(latitude, longitude);

  /// Whether the map says seats are shared there (a jeep, Sumo or "shared
  /// taxi" stand). Other taxi stands may or may not have them.
  bool get sharesSeats =>
      type == HubType.taxi &&
      RegExp(
        r'\b(shared?|jeeps?|sumo|maxi)\b',
        caseSensitive: false,
      ).hasMatch(name);

  /// Whether it's an air force station or airfield, where passenger flights
  /// may not run at all.
  bool get maybeNoFlights => type == HubType.flight && _military.hasMatch(name);

  /// "Shared taxi stand" only when the map says so.
  String get kind => sharesSeats ? 'Shared taxi stand' : type.label;

  /// The distance to show and sort by.
  double get km => roadKm ?? straightKm;

  /// "In town", "7 km", or "about 32 km (straight line)" without a road
  /// distance.
  String get distanceText {
    final road = roadKm;
    if (road == null) {
      return straightKm < 1
          ? 'In town'
          : 'about ${straightKm.round()} km (straight line)';
    }
    return road < 1 ? 'In town' : '${road.round()} km by road';
  }

  /// Which way it is for someone going home: on the way when it adds little
  /// (5 km, or a tenth of the distance to it), else how far out of the way.
  /// Null when the detour isn't known or the place is in town anyway.
  bool? get onTheWay {
    final extra = detourKm;
    if (extra == null) return null;
    return extra <= (km * 0.1).clamp(5, 25);
  }

  NearbyHub copyWith({double? roadKm, double? detourKm}) => NearbyHub(
    type: type,
    name: name,
    latitude: latitude,
    longitude: longitude,
    straightKm: straightKm,
    roadKm: roadKm ?? this.roadKm,
    detourKm: detourKm ?? this.detourKm,
    named: named,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'name': name,
    'lat': latitude,
    'lng': longitude,
    'km': straightKm,
    if (roadKm != null) 'roadKm': roadKm,
    if (detourKm != null) 'detourKm': detourKm,
    if (!named) 'named': false,
  };

  static NearbyHub? fromJson(Map<String, dynamic> json) {
    final type = HubType.parse(json['type'] as String?);
    if (type == null) return null;
    return NearbyHub(
      type: type,
      name: json['name'] as String? ?? type.label,
      latitude: (json['lat'] as num).toDouble(),
      longitude: (json['lng'] as num).toDouble(),
      straightKm: (json['km'] as num).toDouble(),
      roadKm: (json['roadKm'] as num?)?.toDouble(),
      detourKm: (json['detourKm'] as num?)?.toDouble(),
      named: json['named'] as bool? ?? true,
    );
  }
}

/// [hubs] with the ones near enough to use first. A kind whose nearest is
/// more than [farKm] away (the railway for Leh) goes to the end, and [trim]
/// keeps only that nearest one: others still further are no help.
List<NearbyHub> usefulFirst(
  List<NearbyHub> hubs, {
  bool trim = true,
  double farKm = 100,
}) {
  final nearest = <HubType, NearbyHub>{};
  for (final h in hubs) {
    final best = nearest[h.type];
    if (best == null || h.km < best.km) nearest[h.type] = h;
  }
  bool far(NearbyHub h) => nearest[h.type]!.km > farKm;
  return [
    for (final h in hubs)
      if (!far(h)) h,
    for (final h in hubs)
      if (far(h) && (!trim || h == nearest[h.type])) h,
  ];
}

/// How many of each kind to keep.
const _keep = {
  HubType.bus: 3,
  HubType.taxi: 3,
  HubType.train: 3,
  HubType.flight: 2,
  HubType.metro: 1,
  HubType.ferry: 2,
  HubType.ropeway: 1,
};

/// How far, as the crow flies, a kind is worth going for. Railway stations
/// and airports are looked for further out when there's none this near.
const _reachKm = {
  HubType.bus: 40.0,
  HubType.taxi: 15.0,
  HubType.train: 120.0,
  HubType.flight: 250.0,
  HubType.metro: 15.0,
  HubType.ferry: 20.0,
  HubType.ropeway: 20.0,
};
const _farKm = {HubType.train: 300.0, HubType.flight: 450.0};

/// Every bus stand, taxi stand, station, airport, ferry and ropeway in India
/// on OpenStreetMap, bundled with the app (tool/build_transport_hubs.py), so
/// finding them needs no internet.
class HubCatalog {
  const HubCatalog(this._byType, {this.asOf});

  static const empty = HubCatalog({});

  final Map<HubType, List<_HubPoint>> _byType;

  /// When the map data was taken.
  final DateTime? asOf;

  bool get isEmpty => _byType.isEmpty;

  factory HubCatalog.fromJson(Map<String, dynamic> json) {
    final byType = <HubType, List<_HubPoint>>{};
    for (final MapEntry(key: kind, value: rows)
        in (json['hubs'] as Map<String, dynamic>).entries) {
      for (final row in rows as List<dynamic>) {
        final r = row as List<dynamic>;
        final name = r.length > 2 ? r[2] as String : '';
        final type = hubTypeOf(kind, name);
        if (type == null) continue;
        byType
            .putIfAbsent(type, () => [])
            .add(
              _HubPoint(
                (r[0] as num).toDouble(),
                (r[1] as num).toDouble(),
                name,
              ),
            );
      }
    }
    return HubCatalog(
      byType,
      asOf: DateTime.tryParse(json['asOf'] as String? ?? ''),
    );
  }

  /// The nearest hubs of each kind to [from], a few of each, nearest first.
  /// Of the railway stations: the nearest, then the nearest junctions, where
  /// long-distance trains stop. Of the airports: the nearest, then the
  /// nearest that isn't an air force station.
  List<NearbyHub> near(LatLng from) => [
    for (final type in HubType.values) ..._nearest(type, from),
  ];

  List<NearbyHub> _nearest(HubType type, LatLng from) {
    List<(double, _HubPoint)> within(double reach) => [
      for (final p in _byType[type] ?? const <_HubPoint>[])
        // A degree of latitude is 111 km: skips most of India cheaply.
        if ((p.lat - from.latitude).abs() * 110 <= reach)
          if (_km(from.latitude, from.longitude, p.lat, p.lng) case final km
              when km <= reach)
            (km, p),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    var found = within(_reachKm[type]!);
    if (found.isEmpty && _farKm[type] != null) found = within(_farKm[type]!);
    final keep = _keep[type]!;
    final picked = <(double, _HubPoint)>[];
    void pick(bool Function(_HubPoint p) wanted) {
      for (final f in found) {
        if (picked.length >= keep) return;
        final p = f.$2;
        if (!wanted(p)) continue;
        // One entry a place: the same stand is often drawn twice.
        final twin = picked.any(
          (o) =>
              _km(o.$2.lat, o.$2.lng, p.lat, p.lng) < 0.4 ||
              (p.name.isNotEmpty &&
                  o.$2.name.toLowerCase() == p.name.toLowerCase()),
        );
        if (!twin) picked.add(f);
      }
    }

    switch (type) {
      case HubType.train:
        if (found.isNotEmpty) picked.add(found.first);
        pick((p) => _isBig(p.name));
      case HubType.flight:
        if (found.isNotEmpty) picked.add(found.first);
        pick((p) => !_military.hasMatch(p.name));
      case HubType.taxi:
        // A named stand in town can be asked for by name.
        pick((p) => p.name.isNotEmpty);
      case _:
        break;
    }
    pick((_) => true);
    picked.sort((a, b) => a.$1.compareTo(b.$1));
    return [
      for (final (km, p) in picked)
        NearbyHub(
          type: type,
          name: p.name.isEmpty ? type.label : p.name,
          named: p.name.isNotEmpty,
          latitude: p.lat,
          longitude: p.lng,
          straightKm: km,
        ),
    ];
  }
}

class _HubPoint {
  const _HubPoint(this.lat, this.lng, this.name);

  final double lat;
  final double lng;
  final String name;
}

double _km(double lat1, double lng1, double lat2, double lng2) {
  const rad = math.pi / 180;
  final a =
      math.pow(math.sin((lat2 - lat1) * rad / 2), 2) +
      math.cos(lat1 * rad) *
          math.cos(lat2 * rad) *
          math.pow(math.sin((lng2 - lng1) * rad / 2), 2);
  return 12742 * math.asin(math.sqrt(a));
}

/// What a map entry really is, from its [kind] in the bundled file and its
/// [name]; null when it's no use to a traveller.
HubType? hubTypeOf(String kind, String name) {
  final n = name.toLowerCase();
  bool says(String words) => RegExp('\\b($words)\\b').hasMatch(n);
  switch (kind) {
    case 'bus':
      // Mapped as bus stations too: ticket counters, and jeep stands.
      if (says('tickets?|counter|booking')) return null;
      return !n.contains('bus') && says('jeep|taxi|sumo')
          ? HubType.taxi
          : HubType.bus;
    case 'taxi':
      // Autos outside a hotel aren't a way to the next town.
      final autos = n.contains('auto') || n.contains('rickshaw');
      return autos && !n.contains('taxi') && !n.contains('jeep')
          ? null
          : HubType.taxi;
    case 'rail':
      // Goods sidings, where no passenger train stops; and a station nobody
      // named is no use to look up or ask for.
      return n.isEmpty || says('sdg|siding|yard') ? null : HubType.train;
    case 'metro':
      return n.isEmpty ? null : HubType.metro;
    case 'air':
      return n.isEmpty || says('airstrip|air strip|flying club|heli.*')
          ? null
          : HubType.flight;
    case 'ferry':
      return HubType.ferry;
    case 'ropeway':
      return HubType.ropeway;
  }
  return null;
}

/// Air force stations and airfields: some have a passenger terminal, many
/// don't.
final _military = RegExp(
  r'air ?force|air ?base|airfield|naval',
  caseSensitive: false,
);

/// A station whose name says long-distance trains stop there.
bool _isBig(String name) => RegExp(
  r'\b(junction|jn|central|terminus|cantt|cantonment)\b',
  caseSensitive: false,
).hasMatch(name);

/// [hubs] with road distances from the place, and the detour each makes on
/// the way home: [toHubs] and [hubsToHome] are road kilometres in the same
/// order as [hubs], [toHome] is the place to home.
List<NearbyHub> withRoads(
  List<NearbyHub> hubs, {
  required List<double?> toHubs,
  List<double?>? hubsToHome,
  double? toHome,
}) {
  final out = <NearbyHub>[];
  for (var i = 0; i < hubs.length; i++) {
    final there = i < toHubs.length ? toHubs[i] : null;
    final onward = hubsToHome == null || i >= hubsToHome.length
        ? null
        : hubsToHome[i];
    out.add(
      hubs[i].copyWith(
        roadKm: there,
        detourKm: there == null || onward == null || toHome == null
            ? null
            : (there + onward - toHome).clamp(0, double.infinity).toDouble(),
      ),
    );
  }
  return out..sort((a, b) {
    final byType = a.type.index.compareTo(b.type.index);
    return byType != 0 ? byType : a.km.compareTo(b.km);
  });
}

/// What to do about the last stretch to [place] when no bus stand is close:
/// what runs there instead, by name, or that only a private taxi (or a walk)
/// is left. Null when a bus stand is within [nearKm].
String? lastStretchAdvice(
  String place,
  List<NearbyHub> hubs, {
  double nearKm = 5,
}) {
  NearbyHub? nearest(HubType t) => hubs
      .where((h) => h.type == t)
      .fold<NearbyHub?>(
        null,
        (best, h) => best == null || h.km < best.km ? h : best,
      );
  final bus = nearest(HubType.bus);
  if (bus != null && bus.km <= nearKm) return null;
  final others = [
    for (final t in [HubType.taxi, HubType.ferry, HubType.ropeway])
      if (nearest(t) case final h? when h.km <= 20) h,
  ];
  final gap = bus == null
      ? 'No bus stand is on the map near $place.'
      : 'The nearest bus stand on the map is ${bus.name}, '
            '${bus.distanceText.toLowerCase()} from $place.';
  if (others.isEmpty) {
    return '$gap Local buses may still stop on the road: ask your stay, or '
        'fix a taxi for the last stretch.';
  }
  final ways = [
    for (final h in others)
      '${h.kind.toLowerCase()}${h.named ? ' "${h.name}"' : ''}, '
          '${h.distanceText.toLowerCase()}',
  ];
  // The map marks taxi stands, not whether seats are sold one by one.
  final ask = others.any((h) => h.type == HubType.taxi)
      ? ' Ask there for a seat in a shared taxi or jeep before you hire a '
            'whole one.'
      : '';
  return '$gap For the last stretch there is a ${ways.join('; and a ')}.$ask';
}

/// Which stand to skip on the way home: a [HubType.bus] or
/// [HubType.train] hub well out of the way while another of the same kind is
/// on the way. Null when there's no such pair, or when the good one is in
/// town anyway and nobody would go elsewhere.
({NearbyHub skip, NearbyHub use})? wrongWayHub(List<NearbyHub> hubs) {
  for (final type in [HubType.bus, HubType.train]) {
    final same = [
      for (final h in hubs)
        if (h.type == type && h.named) h,
    ];
    final use = same.where((h) => h.onTheWay == true).firstOrNull;
    if (use == null || use.km < 2) continue;
    final skip = same
        .where((h) => h.onTheWay == false && (h.detourKm ?? 0) >= 15)
        .firstOrNull;
    if (skip != null) return (skip: skip, use: use);
  }
  return null;
}
