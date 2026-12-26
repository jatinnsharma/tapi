import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/utils/distance_text.dart';
import 'package:real_world_exploration/features/explore/data/city_distance.dart';
import 'package:real_world_exploration/features/explore/data/city_repository.dart';
import 'package:real_world_exploration/features/explore/domain/city.dart';
import 'package:real_world_exploration/features/explore/domain/curated_places.dart';
import 'package:real_world_exploration/features/explore/domain/town_near.dart';
import 'package:real_world_exploration/features/places/domain/verified_place.dart';
import 'package:real_world_exploration/features/tracking/data/directions_service.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';

final _cities = [
  for (final c in jsonDecode(
    File('assets/data/india_cities.json').readAsStringSync(),
  ) as List)
    City.fromJson(c as Map<String, dynamic>),
];
City _city(String id) => _cities.firstWhere((c) => c.id == id);

const _chitkul = LatLng(31.3512, 78.4360);
const _delhi = LatLng(28.6139, 77.2090);

class _Repo extends CityRepository {
  @override
  Future<List<City>> getCities() async => _cities;
}

/// Every road is three times the straight line; or there's no internet.
class _Roads implements HttpClientAdapter {
  _Roads({this.offline = false});
  bool offline;
  final asked = <String>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) throw const SocketException('offline');
    final path = options.uri.path;
    if (!path.contains('/routed-car/table/')) throw StateError(path);
    final points = [
      for (final p in path.split('/').last.split(';'))
        if (p.split(',') case [final lng, final lat])
          LatLng(double.parse(lat), double.parse(lng)),
    ];
    asked.add(path.split('/').last.split(';').first);
    return ResponseBody.fromString(
      jsonEncode({
        'code': 'Ok',
        'distances': [
          [
            for (final (i, p) in points.indexed)
              i == 4 ? null : const Distance()(points.first, p) * 3,
          ],
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

void main() {
  ProviderContainer container(_Roads roads) {
    final c = ProviderContainer(
      overrides: [
        cityRepositoryProvider.overrideWithValue(_Repo()),
        directionsServiceProvider.overrideWithValue(
          DirectionsService(Dio()..httpClientAdapter = roads),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('says by road once known, and marks a straight line with ≈', () {
    final mussoorie = _city('mussoorie');
    expect(kmAwayLabel(_chitkul, mussoorie, const {}), startsWith('≈ '));
    expect(kmAwayLabel(_chitkul, mussoorie, const {}), endsWith(' km away'));
    expect(
      kmAwayLabel(_chitkul, mussoorie, const {'mussoorie': 412}),
      '412 km by road',
    );
  });

  test(
    'asks once for the cities around, from only about where they are',
    () async {
      final roads = _Roads();
      final c = container(roads);
      final spot = roughSpot(const LatLng(31.351234, 78.436789));
      expect(spot, (lat: 31.35, lng: 78.44));
      final km = await c.read(cityRoadKmProvider(spot).future);
      expect(km, hasLength(59)); // 60 asked, one with no road to it
      expect(roads.asked.single, '78.44,31.35');
      expect(roughSpot(const LatLng(31.3521, 78.4367)), spot);
      await c.read(cityRoadKmProvider(spot).future);
      expect(roads.asked, hasLength(1));
    },
  );

  testWidgets('without internet there are none, until it is back', (
    tester,
  ) async {
    final roads = _Roads(offline: true);
    final c = container(roads);
    final provider = cityRoadKmProvider(roughSpot(_delhi));
    c.listen(provider, (_, _) {});
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(provider).value, isNull);
    roads.offline = false;
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(c.read(provider).value, hasLength(59));
  });

  test('distances are only as exact as anyone needs', () {
    expect(distanceText(0.004), '10 m');
    expect(distanceText(0.183), '180 m');
    expect(distanceText(0.996), '1.0 km');
    expect(distanceText(3.44), '3.4 km');
    expect(distanceText(27.4), '27 km');
  });

  test('nearest first goes by the road where that is known', () {
    final cities = [_city('mussoorie'), _city('shimla'), _city('jaipur')];
    List<String> order(Map<String, int> road) => [
      for (final c in nearestFirst(cities, _chitkul, road)) c.id,
    ];
    expect(order(const {}), ['mussoorie', 'shimla', 'jaipur']);
    expect(order(const {'mussoorie': 399, 'shimla': 241}), [
      'shimla',
      'mussoorie',
      'jaipur',
    ]);
  });

  test('knows the town you are in, else the city close by', () {
    final index = TransitIndex.fromJson(
      jsonDecode(File('assets/data/transit_india.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    final curated = curatedPlaces(
      verified: PlaceCatalog.fromJson(
        jsonDecode(File('assets/data/places_himachal.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
    );
    String? near(double lat, double lng) => townNear(
      LatLng(lat, lng),
      index: index,
      curated: curated,
      cities: _cities,
    );
    expect(near(31.3512, 78.4360), 'Chitkul');
    expect(near(31.3985, 78.3560), 'Rakcham');
    expect(near(30.7333, 76.7794), 'Chandigarh');
    expect(near(26.9124, 75.7873), 'Jaipur');
    expect(near(27.0, 72.0), isNull); // the Thar desert
    // Short enough for one line.
    for (final c in _cities) {
      expect(
        near(c.location.latitude, c.location.longitude),
        isNot(contains('(')),
        reason: c.name,
      );
    }
  });

  test('a weekend trip goes by the road, not by the straight line', () {
    final mussoorie = _city('mussoorie');
    // 105 km over the ridge, over 400 km by road.
    expect(straightKmTo(_chitkul, mussoorie), lessThan(130));
    expect(
      isWeekendAway(_chitkul, mussoorie, const {'mussoorie': 412}),
      isFalse,
    );
    // Without the road's length, nothing is promised between two valleys.
    expect(isWeekendAway(_chitkul, mussoorie, const {}), isFalse);
    // Chandigarh is a day's drive each way.
    expect(
      isWeekendAway(_chitkul, _city('chandigarh'), const {'chandigarh': 350}),
      isFalse,
    );
    // Nor from a valley down to the plains.
    expect(isWeekendAway(_chitkul, _city('dehradun'), const {}), isFalse);
    expect(isWeekendAway(_delhi, _city('jaipur'), const {}), isTrue);
    expect(
      isWeekendAway(_delhi, _city('jaipur'), const {'jaipur': 281}),
      isTrue,
    );
    expect(isWeekendAway(_delhi, _city('gurugram'), const {}), isFalse);
    expect(isWeekendAway(_delhi, _city('leh'), const {}), isFalse);
  });
}
