import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/database/database_service.dart';
import 'package:real_world_exploration/features/locations/data/location_repository.dart';
import 'package:real_world_exploration/features/locations/domain/location.dart';

class _NoDatabase extends Fake implements DatabaseService {}

/// Saved places in memory.
class _Places extends LocationRepository {
  _Places(this.places) : super(_NoDatabase());

  final List<ExploreLocation> places;

  @override
  Future<List<ExploreLocation>> getAll() async => places;
}

ExploreLocation _place(
  String name,
  double lat,
  double lng, {
  String city = 'Delhi',
}) => ExploreLocation(
  id: name,
  name: name,
  category: LocationCategory.values.first,
  description: '',
  latitude: lat,
  longitude: lng,
  city: city,
  discoveredAt: DateTime(2026, 12, 20),
);

void main() {
  test('a place in Kinnaur is not counted as one in New Delhi', () async {
    final places = _Places([_place('Chitkul', 31.35, 78.44, city: 'Kinnaur')]);
    expect((await places.getCityCompletion()).single.name, 'Kinnaur');
    expect(await places.getNeighborhoodCompletion(), isEmpty);
    expect(await places.getDistrictCompletion(), isEmpty);
    expect(await places.getRegionCompletion(), isEmpty);
    expect((await places.getCountryCompletion()).single.name, 'India');
  });

  test('one in Delhi still is', () async {
    final places = _Places([_place('India Gate', 28.6129, 77.2295)]);
    expect((await places.getCityCompletion()).single.name, 'Delhi');
    expect((await places.getDistrictCompletion()).single.name, 'New Delhi');
    expect((await places.getRegionCompletion()).single.name, 'Delhi');
  });
}
