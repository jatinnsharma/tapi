import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/route_modes.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../domain/leave_planner.dart';
import '../domain/planner_input.dart';
import '../domain/trip_leg.dart' show TripLegMode;

/// The rides from [from] to [to] on [day], from the timetables that ship
/// with the app: every bus and shared-jeep journey in the timetable, trains
/// and flights from the route table (with the bus or taxi on from the
/// station), and a taxi all the way. Fares are per person for [travellers]
/// (a taxi shared, four to a car), and only where listed.
List<TripRide> ridesBetween({
  required TransitIndex index,
  required RouteModesCatalog catalog,
  required String from,
  required String to,
  required DateTime day,
  TripBudget? budget,
  int travellers = 1,
}) {
  final out = <TripRide>[];

  if (!index.isEmpty) {
    final month = index.forMonth(day.month);
    TransitStop? stop(String name) =>
        month.stop(name) ?? month.matchStop(catalog.find(name)?.name ?? name);
    final a = stop(from);
    final b = stop(to);
    if (a != null && b != null && a.id != b.id) {
      for (final j in month.journeys(a.id, b.id, limit: 50)) {
        final longest = j.trips.reduce(
          (x, y) => y.durationMinutes > x.durationMinutes ? y : x,
        );
        out.add(
          TripRide(
            title: [for (final t in j.trips) t.service.title].join(' + '),
            mode: longest.service.mode == TripLegMode.sharedJeep
                ? TransportMode.jeep
                : TransportMode.bus,
            departs: j.departs % 1440,
            minutes: j.totalMinutes,
            fareInr: j.fareInr,
            approximate: j.trips.any((t) => t.service.approximate),
            boardAt: j.first.service.boardingPoint ?? j.first.from.name,
            changes: j.changes,
          ),
        );
      }
    }
  }

  final modes = availableModes(catalog, from, to, day: day, budget: budget);
  for (final o in modes?.options ?? const <JourneyOption>[]) {
    final legs = o.legs;
    if (legs.isEmpty) continue;
    final main = legs.reduce((x, y) => y.minutes > x.minutes ? y : x);
    final fare = o.farePerPerson(travellers);
    final k = legs.indexWhere((l) => clockMinutes(l.departs) != null);
    if (k < 0) {
      // No timetable at all: a taxi or your own car, any time.
      if (legs.every((l) => l.mode == TransportMode.taxi)) {
        out.add(
          TripRide(
            title: o.title,
            mode: TransportMode.taxi,
            minutes: o.totalMinutes + o.waitMinutes,
            fareInr: fare?.$1,
            fareMaxInr: fare?.$2,
            approximate: true,
          ),
        );
      }
      continue;
    }
    // Buses come from the timetable above.
    if (main.mode == TransportMode.bus || main.mode == TransportMode.jeep) {
      continue;
    }
    var before = 0;
    for (var i = 0; i < k; i++) {
      before += legs[i].minutes + (legs[i].waitMinutes ?? 0);
    }
    final departs = (clockMinutes(legs[k].departs)! - before) % 1440;
    out.add(
      TripRide(
        title: o.title,
        mode: main.mode,
        departs: departs,
        minutes: o.totalMinutes + o.waitMinutes,
        fareInr: fare?.$1,
        fareMaxInr: fare?.$2,
        approximate: legs.any((l) => l.approximate),
        boardAt: legs.first.from,
        changes: o.transfers,
      ),
    );
  }
  return out;
}

/// Winter snow often closes the roads and cancels buses to [to] in [month].
bool snowRiskFor(RouteModesCatalog catalog, String to, int month) =>
    snowMonths.contains(month) && (catalog.find(to)?.winterSnow ?? false);

/// The leave planner's question.
typedef LeaveQuery = ({
  String from,
  String to,
  DateTime around,
  int maxLeaves,
  TripBudget budget,
  int travellers,
  int? budgetPerPersonInr,
  DateTime? reachBy,

  /// When it was asked: nothing leaves before.
  DateTime? now,
  WorkWeek week,
});

/// The trip's options around the chosen days off, scored, from the
/// bundled timetables (works offline).
final leaveScenariosProvider = FutureProvider.autoDispose
    .family<
      ({
        List<LeaveScenario> scenarios,
        List<({TimedRide ride, DateTime leaveHome, bool duringOffice})> reachBy,
      }),
      LeaveQuery
    >((ref, q) async {
      final catalog = await ref.watch(routeModesCatalogProvider.future);
      final index = await ref.watch(transitIndexProvider.future);
      List<TripRide> there(DateTime day) => ridesBetween(
        index: index,
        catalog: catalog,
        from: q.from,
        to: q.to,
        day: day,
        budget: q.budget,
        travellers: q.travellers,
      );
      List<TripRide> back(DateTime day) => ridesBetween(
        index: index,
        catalog: catalog,
        from: q.to,
        to: q.from,
        day: day,
        budget: q.budget,
        travellers: q.travellers,
      );
      final scenarios = leaveScenarios(
        week: q.week,
        around: q.around,
        maxLeaves: q.maxLeaves,
        ridesThere: there,
        ridesBack: back,
        budget: q.budget,
        travellers: q.travellers,
        budgetPerPersonInr: q.budgetPerPersonInr,
        reachBy: q.reachBy,
        now: q.now,
        snowRisk: snowRiskFor(catalog, q.to, q.around.month),
      );
      final reach = q.reachBy;
      return (
        scenarios: scenarios,
        reachBy: reach == null
            ? const <({TimedRide ride, DateTime leaveHome, bool duringOffice})>[]
            : waysToArriveBy(reachBy: reach, week: q.week, ridesThere: there),
      );
    });

/// Your work week, kept on the phone.
class WorkWeekNotifier extends AsyncNotifier<WorkWeek> {
  static const _key = 'leave_planner_work_week';

  @override
  Future<WorkWeek> build() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return const WorkWeek();
      return WorkWeek.fromJson(
        (jsonDecode(raw) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return const WorkWeek();
    }
  }

  Future<void> save(WorkWeek week) async {
    state = AsyncData(week);
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode(week.toJson()),
      );
    } catch (_) {
      // Kept for this session at least.
    }
  }
}

final workWeekProvider = AsyncNotifierProvider<WorkWeekNotifier, WorkWeek>(
  WorkWeekNotifier.new,
);
