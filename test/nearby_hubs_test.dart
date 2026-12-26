import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/explore/data/place_search_service.dart';
import 'package:real_world_exploration/features/explore/domain/search_result.dart';
import 'package:real_world_exploration/features/tracking/data/directions_service.dart';
import 'package:real_world_exploration/features/transit/data/nearby_hubs_service.dart';
import 'package:real_world_exploration/features/transit/domain/nearby_hubs.dart';
import 'package:real_world_exploration/features/transit/presentation/nearby_hubs_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The bundled map data, for very different places: a hill station (Munnar,
// Kerala), a state capital with shared jeeps (Gangtok, Sikkim), a river
// island (Majuli, Assam), a ski village with a ropeway (Auli, Uttarakhand).

final _catalog = HubCatalog.fromJson(
  jsonDecode(File(NearbyHubsService.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);

const _places = {
  'Munnar': LatLng(10.0889, 77.0595),
  'Gangtok': LatLng(27.3314, 88.6138),
  'Majuli': LatLng(26.95, 94.1667),
  'Auli': LatLng(30.5286, 79.5667),
};

LatLng _at(String place) => _places[place]!;

List<NearbyHub> _hubs(String place) => _catalog.near(_at(place));

List<String> _names(String place, HubType type) => [
  for (final h in _hubs(place))
    if (h.type == type) h.name,
];

NearbyHub _hub(
  HubType type,
  String name, {
  double km = 10,
  double? roadKm,
  double? detourKm,
}) => NearbyHub(
  type: type,
  name: name,
  latitude: 20,
  longitude: 78,
  straightKm: km,
  roadKm: roadKm,
  detourKm: detourKm,
);

/// OSRM's distance table: roads twice as long as the straight line, or no
/// answer at all.
class _Roads implements HttpClientAdapter {
  _Roads({this.offline = false});
  bool offline;
  var calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    // By car: the last stretch on foot says nothing about a bus stand.
    expect(options.uri.path, contains('routed-car/table'));
    final points = [
      for (final pair in options.uri.pathSegments.last.split(';'))
        LatLng(
          double.parse(pair.split(',')[1]),
          double.parse(pair.split(',')[0]),
        ),
    ];
    return ResponseBody.fromString(
      jsonEncode({
        'code': 'Ok',
        'distances': [
          [for (final p in points) const Distance()(points.first, p) * 2],
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('what is around a place, from the map', () {
    test('Munnar: bus stands, the nearest railways and airports', () {
      expect(_names('Munnar', HubType.bus).first, 'Town Bus Stand');
      expect(_names('Munnar', HubType.train), contains('Bodinayakkanur'));
      expect(_names('Munnar', HubType.train), contains('Pollachi Junction'));
      expect(
        _names('Munnar', HubType.flight).first,
        'Cochin International Airport',
      );
      // Auto stands aren't a way to the next town.
      expect(_names('Munnar', HubType.taxi).join(), isNot(contains('Auto')));
    });

    test('Gangtok: SNT buses, jeep stands, and only Indian airports', () {
      expect(_names('Gangtok', HubType.bus).first, contains('SNT'));
      final buses = _names('Gangtok', HubType.bus).join().toLowerCase();
      expect(buses, isNot(contains('ticket')));
      expect(buses, isNot(contains('jeep')));
      expect(_names('Gangtok', HubType.taxi), isNotEmpty);
      expect(_names('Gangtok', HubType.flight), [
        'Pakyong Airport',
        'Bagdogra Airport',
      ]);
      expect(_names('Gangtok', HubType.ropeway), hasLength(1));
    });

    test('Majuli: the ferry, and the railway across the river', () {
      expect(_names('Majuli', HubType.ferry).first, 'Kamalabari Ghat');
      expect(_names('Majuli', HubType.train).first, 'Jorhat Town');
      expect(_names('Majuli', HubType.train).join(), isNot(contains('Sdg')));
    });

    test('Auli: the ropeway and shared taxis; the railway is far', () {
      expect(_names('Auli', HubType.ropeway), ['Auli Ropeway']);
      expect(
        _names('Auli', HubType.taxi),
        contains('Shared taxi to Govindghat'),
      );
      final trains = [
        for (final h in _hubs('Auli'))
          if (h.type == HubType.train) h,
      ];
      expect(trains.every((h) => h.straightKm > 100), isTrue);
      expect(_names('Auli', HubType.flight), [
        'Dehradun Airport',
        'Pantnagar Airport',
      ]);
    });

    test('Leh: its own stands and airport first, one far railway last', () {
      const leh = LatLng(34.1526, 77.5771);
      final all = _catalog.near(leh);
      final useful = usefulFirst(all);
      expect(useful.first.type, isNot(HubType.train));
      expect(useful.last.type, HubType.train);
      expect(useful.where((h) => h.type == HubType.train), hasLength(1));
      expect(useful.map((h) => h.type), contains(HubType.flight));
      // Going home, a further one may be on the way: all are kept.
      expect(usefulFirst(all, trim: false), hasLength(all.length));
      // Where everything is near, nothing moves or goes.
      final gangtok = _hubs('Gangtok').where((h) => h.km < 100).toList();
      expect(usefulFirst(gangtok), gangtok);
    });

    test('every state capital and big place has a way in', () {
      const spots = {
        'Leh': LatLng(34.1526, 77.5771),
        'Srinagar': LatLng(34.0837, 74.7973),
        'Jaisalmer': LatLng(26.9157, 70.9083),
        'Bhuj': LatLng(23.2420, 69.6669),
        'Mumbai': LatLng(19.0760, 72.8777),
        'Goa': LatLng(15.4909, 73.8278),
        'Hampi': LatLng(15.3350, 76.4600),
        'Bengaluru': LatLng(12.9716, 77.5946),
        'Kanyakumari': LatLng(8.0883, 77.5385),
        'Puri': LatLng(19.8135, 85.8312),
        'Darjeeling': LatLng(27.0360, 88.2627),
        'Shillong': LatLng(25.5788, 91.8933),
        'Tawang': LatLng(27.5861, 91.8594),
        'Imphal': LatLng(24.8170, 93.9368),
        'Port Blair': LatLng(11.6234, 92.7265),
        'Khajuraho': LatLng(24.8318, 79.9199),
        'Varanasi': LatLng(25.3176, 82.9739),
        'Chitkul': LatLng(31.3517, 78.4374),
      };
      spots.forEach((name, at) {
        final hubs = _catalog.near(at);
        expect(hubs, isNotEmpty, reason: name);
        expect(
          hubs.any((h) => h.type == HubType.flight),
          isTrue,
          reason: '$name: an airport',
        );
        for (final type in HubType.values) {
          final km = [
            for (final h in hubs)
              if (h.type == type) h.straightKm,
          ];
          expect(km, orderedEquals([...km]..sort()), reason: '$name $type');
          expect(km.length, lessThanOrEqualTo(3), reason: '$name $type');
        }
      });
    });

    test('an island with no railway shows none', () {
      final hubs = _catalog.near(const LatLng(11.6234, 92.7265));
      expect(hubs.any((h) => h.type == HubType.train), isFalse);
      expect(hubs.any((h) => h.type == HubType.ferry), isTrue);
    });

    test('an air force field says flights may not run', () {
      expect(
        _hub(HubType.flight, 'Sarsawa Air Force Station').maybeNoFlights,
        isTrue,
      );
      expect(_hub(HubType.flight, 'Agra Airport').maybeNoFlights, isFalse);
    });

    test('entries that are no use to a traveller are left out', () {
      expect(hubTypeOf('bus', 'Advanced ticket to Darjeeling'), isNull);
      expect(hubTypeOf('bus', 'Southwest jeep stand'), HubType.taxi);
      expect(hubTypeOf('bus', 'Town Bus Stand'), HubType.bus);
      expect(hubTypeOf('bus', ''), HubType.bus);
      expect(hubTypeOf('taxi', 'Munnar Post Office Auto Stand'), isNull);
      expect(hubTypeOf('taxi', 'Taxi / Rickshaw stand'), HubType.taxi);
      expect(hubTypeOf('rail', 'Rowriah Sdg'), isNull);
      expect(hubTypeOf('rail', ''), isNull);
      expect(hubTypeOf('air', 'Khowai Airstrip'), isNull);
    });

    test('a taxi stand is only called shared when the map says so', () {
      expect(_hub(HubType.taxi, 'Taxi Stand').kind, 'Taxi stand');
      expect(_hub(HubType.taxi, 'Jeep Stand').kind, 'Shared taxi stand');
      expect(
        _hub(HubType.taxi, 'Shared taxi to Govindghat').kind,
        'Shared taxi stand',
      );
      expect(_hub(HubType.bus, 'Jeep Bus Stand').kind, 'Bus stand');
    });
  });

  group('where buses do not go', () {
    test('Majuli: the ferry is named, not a bus', () {
      final advice = lastStretchAdvice('Majuli', _hubs('Majuli'))!;
      expect(advice, contains('ferry "Kamalabari Ghat"'));
      expect(advice, contains('nearest bus stand'));
      // No taxi stand on the map, so none is promised.
      expect(advice, isNot(contains('taxi')));
    });

    test('a shared taxi stand is named, with what to ask', () {
      final advice = lastStretchAdvice('Hillside', [
        _hub(HubType.bus, 'Valley Bus Stand', km: 14, roadKm: 22),
        _hub(HubType.taxi, 'Jeep Stand', km: 0.4),
      ])!;
      expect(advice, contains('Valley Bus Stand, 22 km by road from Hillside'));
      expect(advice, contains('shared taxi stand "Jeep Stand", in town'));
      expect(advice, contains('seat in a shared taxi or jeep'));
    });

    test('nothing on the map: says so, without inventing a service', () {
      final advice = lastStretchAdvice('Nowhere', const [])!;
      expect(advice, contains('No bus stand is on the map near Nowhere'));
      expect(advice, contains('ask your stay'));
    });

    test('nothing to say with a bus stand in town', () {
      expect(lastStretchAdvice('Munnar', _hubs('Munnar')), isNull);
    });
  });

  group('on the way home, or the wrong way', () {
    test('the detour is road there + road home - straight home', () {
      final hubs = withRoads(
        [
          _hub(HubType.bus, 'Up the valley', km: 30),
          _hub(HubType.bus, 'Down the valley', km: 40),
        ],
        toHubs: [48, 60],
        hubsToHome: [400, 292],
        toHome: 352,
      );
      final up = hubs.firstWhere((h) => h.name == 'Up the valley');
      final down = hubs.firstWhere((h) => h.name == 'Down the valley');
      expect(up.detourKm, 96);
      expect(up.onTheWay, isFalse);
      expect(down.detourKm, 0);
      expect(down.onTheWay, isTrue);

      final wrong = wrongWayHub(hubs)!;
      expect(wrong.skip.name, 'Up the valley');
      expect(wrong.use.name, 'Down the valley');
      expect(
        wrongWayText(wrong.skip, wrong.use, 'Pune'),
        'Going to Pune, it adds about 96 km. Down the valley (60 km by road) '
        'is on your road: check for a bus from there first.',
      );
    });

    test('no warning about a far stand when there is one in town', () {
      expect(
        wrongWayHub([
          _hub(HubType.bus, 'Town', roadKm: 0.4, detourKm: 0),
          _hub(HubType.bus, 'Next town', roadKm: 24, detourKm: 46),
        ]),
        isNull,
      );
    });

    test('works for railway stations too, and never across kinds', () {
      expect(
        wrongWayHub([
          _hub(HubType.train, 'Back', roadKm: 40, detourKm: 80),
          _hub(HubType.train, 'Ahead', roadKm: 50, detourKm: 0),
        ])?.skip.name,
        'Back',
      );
      expect(
        wrongWayHub([
          _hub(HubType.bus, 'Back', roadKm: 40, detourKm: 80),
          _hub(HubType.train, 'Ahead', roadKm: 50, detourKm: 0),
        ]),
        isNull,
      );
    });

    test('without a road route, nothing is claimed about the way', () {
      final hubs = withRoads(
        [_hub(HubType.bus, 'Stand')],
        toHubs: [null],
        hubsToHome: [100],
        toHome: 100,
      );
      expect(hubs.single.onTheWay, isNull);
      expect(hubs.single.distanceText, 'about 10 km (straight line)');
    });
  });

  group('the service', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    NearbyHubsService service(_Roads roads) => NearbyHubsService(
      _catalog,
      DirectionsService(Dio()..httpClientAdapter = roads),
    );

    test('the list comes at once, the road distances after', () async {
      final steps = await service(_Roads()).watch(_at('Munnar')).toList();
      expect(steps, hasLength(2));
      expect(steps.first.first.roadKm, isNull);
      expect(steps.last.first.roadKm, isNotNull);
    });

    test('without internet: the same places, by straight line', () async {
      final steps = await service(_Roads(offline: true))
          .watch(_at('Auli'))
          .toList();
      expect(steps.single, isNotEmpty);
      expect(steps.single.first.roadKm, isNull);
      expect(steps.single.first.distanceText, contains('straight line'));
    });

    test('road distances are kept for next time, offline too', () async {
      final roads = _Roads();
      final first = await service(roads).watch(_at('Munnar')).last;
      final asked = roads.calls;
      roads.offline = true;
      final again = await service(roads).watch(_at('Munnar')).toList();
      expect(roads.calls, asked);
      expect(again.single.first.roadKm, first.first.roadKm);
    });

    test('with a home, each hub knows if it is on the way', () async {
      final hubs = await service(_Roads())
          .watch(
            _at('Majuli'),
            home: const LatLng(26.1445, 91.7362), // Guwahati
          )
          .last;
      expect(hubs.every((h) => h.onTheWay != null), isTrue);
    });
  });

  group('the section', () {
    Future<void> pump(
      WidgetTester tester,
      Future<List<NearbyHub>> Function() answer, {
      bool busStopKnown = false,
      Size size = const Size(400, 900),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hubCatalogProvider.overrideWith((ref) async => _catalog),
            nearbyHubsProvider.overrideWith((ref, q) => answer().asStream()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: NearbyHubsSection(
                  place: 'Majuli',
                  at: _at('Majuli'),
                  home: const LatLng(26.1445, 91.7362),
                  homeName: 'Guwahati',
                  busStopKnown: busStopKnown,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('names the ferry, the station and the airport', (tester) async {
      await pump(tester, () async => _hubs('Majuli'));
      expect(find.text('Where to catch transport near Majuli'), findsOneWidget);
      expect(find.text('Kamalabari Ghat'), findsOneWidget);
      expect(find.text('Jorhat Town'), findsOneWidget);
      expect(find.textContaining('check flights run'), findsWidgets);
      expect(find.textContaining('It has no times or fares'), findsOneWidget);
      expect(find.textContaining('(December 2026)'), findsOneWidget);
      expect(find.text('Live times: Majuli to Guwahati'), findsOneWidget);
    });

    testWidgets('points out a stand the wrong way', (tester) async {
      await pump(
        tester,
        () async => [
          _hub(HubType.bus, 'Back Stand', roadKm: 40, detourKm: 80),
          _hub(HubType.bus, 'Ahead Stand', roadKm: 45, detourKm: 0),
        ],
      );
      expect(find.text('Back Stand is the wrong way'), findsOneWidget);
      expect(find.textContaining('80 km out of your way home'), findsOneWidget);
      expect(find.textContaining('on your way home'), findsOneWidget);
    });

    testWidgets('fits a 320 dp phone at 1.3x text', (tester) async {
      await pump(
        tester,
        () async => _hubs('Munnar'),
        size: const Size(320, 640),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the town that was typed', () {
    SearchResult place(String title, {double? areaKm}) => SearchResult(
      title: title,
      subtitle: '',
      location: _at('Auli'),
      type: SearchResultType.place,
      areaKm: areaKm,
    );

    test('a town is meant before a shop or station of that name', () {
      final results = [
        place('Auli Laser Show'),
        place('Auli', areaKm: 5),
        place('Auli Ropeway'),
      ];
      expect(townNamed('Auli', results)?.title, 'Auli');
      expect(townNamed('Auli, Uttarakhand', results)?.title, 'Auli');
    });

    test('nothing close to the name: no wrong town', () {
      expect(townNamed('Tawang', [place('Auli', areaKm: 5)]), isNull);
      expect(townNamed('Tawang', const []), isNull);
    });
  });

  test('live times open Google Maps in transit mode', () {
    final url = liveTransitUrl('Majuli', 'Guwahati');
    expect(url.host, 'www.google.com');
    expect(url.queryParameters['travelmode'], 'transit');
    expect(url.queryParameters['destination'], 'Guwahati');
  });
}
