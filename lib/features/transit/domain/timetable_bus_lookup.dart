import '../../planner/domain/planner_input.dart' show TripBudget;
import '../../planner/domain/trip_leg.dart' show TripLegMode;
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
  TimetableBusLookup(this.index, this.catalog, {this.budget});

  final TransitIndex index;
  final RouteModesCatalog catalog;

  /// The trip's budget: a budget trip gets the cheaper overnight bus.
  final TripBudget? budget;

  TransitStop? _stop(String placeId) =>
      index.stop(placeId) ??
      index.matchStop(catalog.place(placeId)?.name ?? placeId);

  @override
  bool covers(String fromPlaceId, String toPlaceId) =>
      _stop(fromPlaceId) != null && _stop(toPlaceId) != null;

  @override
  BusRide? bestBus(String fromPlaceId, String toPlaceId, {int? after}) {
    final from = _stop(fromPlaceId);
    final to = _stop(toPlaceId);
    if (from == null || to == null || from.id == to.id) return null;
    final journey = after == null
        ? index.recommended(from.id, to.id, budget: budget)
        : _firstAfter(from.id, to.id, after);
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
      // Only a journey made of shared jeeps and mini-bus shuttles is
      // pay-on-board throughout; a frequent intercity bus is still a bus.
      bookable: !trips.every(
        (trip) => trip.isShuttle && trip.service.mode == TripLegMode.sharedJeep,
      ),
    );
  }

  /// The first bus leaving at [after] or later that day (the shortest of
  /// those leaving within the hour of it), else the first the next day.
  TransitJourney? _firstAfter(String fromId, String toId, int after) {
    final options = index.journeys(fromId, toId, limit: 50);
    if (options.isEmpty) return null;
    int leaves(TransitJourney j) {
      final d = j.departs % 1440;
      return d >= after ? d - after : d - after + 1440;
    }

    options.sort((a, b) {
      final byWait = leaves(a).compareTo(leaves(b));
      return byWait != 0 ? byWait : a.totalMinutes.compareTo(b.totalMinutes);
    });
    return options.first;
  }
}
