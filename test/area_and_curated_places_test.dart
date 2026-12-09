import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/explore/data/city_repository.dart';
import 'package:real_world_exploration/features/explore/data/place_search_service.dart';
import 'package:real_world_exploration/features/explore/domain/area.dart';
import 'package:real_world_exploration/features/explore/domain/curated_places.dart';
import 'package:real_world_exploration/features/explore/domain/search_result.dart';
import 'package:real_world_exploration/features/locations/data/place_photos_service.dart';
import 'package:real_world_exploration/features/locations/domain/location.dart';
import 'package:real_world_exploration/features/passport/data/passport_catalog_repository.dart';
import 'package:real_world_exploration/features/places/domain/verified_place.dart';

Map<String, dynamic> _photon(
  String name,
  String key,
  String value,
  double lat,
  double lng,
) => {
  'geometry': {
    'coordinates': [lng, lat],
  },
  'properties': {
    'name': name,
    'countrycode': 'IN',
    'osm_key': key,
    'osm_value': value,
    'osm_type': 'N',
    'osm_id': name.hashCode,
    'state': 'Himachal Pradesh',
  },
};

final _verified = PlaceCatalog([
  VerifiedPlace.fromJson({
    'id': 'chitkul-village',
    'name': 'Chitkul',
    'town': 'chitkul',
    'latitude': 31.3517,
    'longitude': 78.4371,
    'category': 'village',
    'aliases': ['Chitkul village'],
  }),
  VerifiedPlace.fromJson({
    'id': 'chitkul-aakhri-dhaba',
    'name': 'Aakhri Dhaba',
    'town': 'chitkul',
    'latitude': 31.3521,
    'longitude': 78.4375,
    'category': 'food',
  }),
  VerifiedPlace.fromJson({
    'id': 'kalpa-narayan-nagini',
    'name': 'Narayan Nagini Temple',
    'town': 'kalpa',
    'latitude': 31.537,
    'longitude': 78.255,
    'category': 'temple',
    'tip': 'Carved wooden temple.',
  }),
]);

final _passport = parsePassportCatalog('''
{
  "spots": [
    {"id": "kinnaur-kalpa", "cityId": "kinnaur", "name": "Kalpa", "kind": "village", "latitude": 31.5365, "longitude": 78.2547, "radiusM": 200, "rarity": "common", "aliases": []},
    {"id": "kinnaur-chitkul", "cityId": "kinnaur", "name": "Chitkul", "kind": "village", "latitude": 31.3517, "longitude": 78.4371, "radiusM": 200, "rarity": "rare", "aliases": ["Chitkul Rani"]},
    {"id": "kinnaur-reckong-peo", "cityId": "kinnaur", "name": "Reckong Peo", "kind": "village", "latitude": 31.5380, "longitude": 78.2710, "radiusM": 200, "rarity": "common", "aliases": ["Recong Peo", "Peo"]}
  ]
}
''');

final _curated = curatedPlaces(
  verified: _verified,
  passport: _passport,
  cityNames: const {'kinnaur': 'Kinnaur'},
);

ExploreLocation _saved(String id, String name, double lat, double lng) =>
    ExploreLocation(
      id: id,
      name: name,
      category: LocationCategory.heritage,
      description: name,
      latitude: lat,
      longitude: lng,
      city: 'Kalpa',
      imageUrl: id == 'wiki-1' ? 'https://example.com/temple.jpg' : null,
    );

void main() {
  group('areas', () {
    test('how wide an area page looks, by kind of place', () {
      expect(areaRadiusKm('place', 'village'), 8);
      expect(areaRadiusKm('place', 'town'), 15);
      expect(areaRadiusKm('place', 'district'), 40);
      expect(areaRadiusKm('boundary', 'administrative'), 40);
      expect(areaRadiusKm('natural', 'valley'), 25);
      expect(areaRadiusKm('amenity', 'place_of_worship'), isNull);
      expect(areaRadiusKm(null, null), isNull);
    });

    test('a village from Photon opens an area page; a temple does not', () {
      final results = PlaceSearchService.parsePhoton({
        'features': [
          _photon('Kalpa', 'place', 'village', 31.5365, 78.2547),
          _photon(
            'Hu-Bu-Lan-Kar Monastery',
            'amenity',
            'place_of_worship',
            31.53,
            78.25,
          ),
        ],
      });
      expect(results.first.isArea, isTrue);
      expect(results.first.areaKm, 8);
      expect(results.last.isArea, isFalse);
      // Recent searches keep it.
      expect(SearchResult.fromJson(results.first.toJson()).areaKm, 8);
    });

    test('the area link carries name, place and size', () {
      final link = Uri.parse(
        areaLocation(
          name: 'Kalpa',
          at: const LatLng(31.5365, 78.2547),
          radiusKm: 6,
          state: 'Himachal Pradesh',
          kind: 'Village',
        ),
      );
      expect(link.path, '/area');
      expect(link.queryParameters['name'], 'Kalpa');
      expect(link.queryParameters['km'], '6');
      final city = areaCity(
        name: 'Kalpa',
        at: const LatLng(31.5365, 78.2547),
        kind: 'Village',
      );
      expect(city.id, 'area-31.537,78.255');
      expect(city.blurb, isEmpty);
    });
  });

  group('curated places', () {
    test('verified places and passport spots, once each, no cafés', () {
      final names = [for (final c in _curated) c.place.name];
      expect(names, contains('Narayan Nagini Temple'));
      expect(names, contains('Kalpa'));
      expect(names.where((n) => n == 'Chitkul'), hasLength(1));
      expect(names, isNot(contains('Aakhri Dhaba')));

      final chitkul = _curated.firstWhere((c) => c.place.name == 'Chitkul');
      expect(chitkul.place.id, startsWith(CuratedPlace.verifiedPrefix));
      // The spot's other name joins the verified place's.
      expect(chitkul.aliases, containsAll(['chitkul village', 'chitkul rani']));
      expect(chitkul.areaKm, villageAreaKm);

      final kalpa = _curated.firstWhere((c) => c.place.name == 'Kalpa');
      expect(kalpa.place.id, startsWith(CuratedPlace.spotPrefix));
      expect(kalpa.place.city, 'Kinnaur');
      expect(kalpa.place.description, contains('Stamps your passport'));
      expect(isCuratedId(kalpa.place.id), isTrue);
      expect(isCuratedId('osm-node-1'), isFalse);
    });

    test('an area lists saved and curated places, a twin only once', () {
      final saved = [
        // The same temple, fetched from Wikipedia with a photo.
        _saved('wiki-1', 'Narayan Nagini Temple', 31.5371, 78.2551),
        _saved('osm-2', 'Kalpa Viewpoint', 31.540, 78.258),
        _saved('osm-3', 'Far Away Fort', 32.5, 78.2),
      ];
      final listed = withCurated(
        saved,
        _curated,
        centre: const LatLng(31.5365, 78.2547),
        km: 6,
      );
      final names = [for (final p in listed) p.name];
      expect(names.where((n) => n == 'Narayan Nagini Temple'), hasLength(1));
      expect(names, contains('Kalpa Viewpoint'));
      expect(names, isNot(contains('Far Away Fort')));
      // Chitkul is ~25 km away: not in a 6 km area around Kalpa.
      expect(names, isNot(contains('Chitkul')));

      final temple = listed.firstWhere(
        (p) => p.name == 'Narayan Nagini Temple',
      );
      expect(isCuratedId(temple.id), isTrue);
      expect(temple.imageUrl, 'https://example.com/temple.jpg');
      // Nearest first.
      expect(names.first, 'Kalpa');
    });

    test('search finds curated places by any of their names', () async {
      final service = PlaceSearchService(
        dio: Dio(),
        cityRepository: CityRepository(bundle: _NoCities()),
        savedPlaces: () async => [
          _saved('osm-9', 'Reckong Peo', 31.5381, 78.2711),
        ],
        curatedPlaces: () async => _curated,
      );
      final results = await service.searchLocal('Recong Peo');
      final peo = results.where((r) => r.title == 'Reckong Peo').toList();
      // The fetched twin gives way to the curated place.
      expect(peo, hasLength(1));
      expect(peo.single.subtitle, startsWith('✓ Verified'));
      expect(peo.single.isArea, isTrue);
      expect(peo.single.areaKm, villageAreaKm);

      final temple = await service.searchLocal('narayan nagini');
      expect(temple.first.title, 'Narayan Nagini Temple');
      expect(temple.first.isArea, isFalse);
    });
  });

  test('card photos ask Wikimedia for a small thumbnail', () {
    expect(
      cardThumbUrl(
        'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Kalpa.jpg/1000px-Kalpa.jpg',
      ),
      'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Kalpa.jpg/330px-Kalpa.jpg',
    );
    const original =
        'https://upload.wikimedia.org/wikipedia/commons/a/ab/Kalpa.jpg';
    expect(cardThumbUrl(original), original);
  });
}

/// A city catalog with no cities.
class _NoCities extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList('[]'.codeUnits));
}
