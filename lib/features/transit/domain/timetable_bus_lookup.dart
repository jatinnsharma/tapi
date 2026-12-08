import 'route_modes.dart';
import 'transit.dart';
import 'transit_index.dart';

/// The bundled bus timetable as [availableModes] sees it: the timetable's
/// recommended journey between two route-table places (overnight Himmani
/// first, then the shortest door to door), as one ride. Places map to
/// timetable stops by id, else by name ("chandigarh" → Chandigarh ISBT
/// Sector 43). Give it the index for the travel month
/// ([TransitIndex.forMonth]) so seasonal buses only show when they run.
class TimetableBusLookup implements BusLookup {
  TimetableBusLookup(this.index, this.catalog);

  final TransitIndex index;
  final RouteModesCatalog catalog;

  TransitStop? _stop(String placeId) =>
      index.stop(placeId) ??
      index.matchStop(catalog.place(placeId)?.name ?? placeId);

  @override
  BusRide? bestBus(String fromPlaceId, String toPlaceId) {
    final from = _stop(fromPlaceId);
    final to = _stop(toPlaceId);
    if (from == null || to == null || from.id == to.id) return null;
    final journey = index.recommended(from.id, to.id);
    if (journey == null) return null;
    final trips = journey.trips;
    final departs = journey.departs % 1440;
    return BusRide(
      minutes: journey.totalMinutes,
      operator: trips.first.service.operator,
      name: [for (final trip in trips) trip.service.title].join(' + '),
      departs:
          '${(departs ~/ 60).toString().padLeft(2, '0')}:'
          '${(departs % 60).toString().padLeft(2, '0')}',
      fareInr: journey.fareInr,
      approximate: trips.any((trip) => trip.service.approximate),
      // Only a journey made of shuttles is pay-on-board throughout.
      bookable: !trips.every((trip) => trip.isShuttle),
    );
  }
}
