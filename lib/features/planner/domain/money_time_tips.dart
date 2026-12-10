import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import 'trip_leg.dart';
import 'trip_plan.dart';
import 'trip_summary.dart';

/// Hotels in India usually let you in from noon and want the room back by
/// 11 AM.
const checkInMinute = 12 * 60;
const checkOutMinute = 11 * 60;

/// The towns the trip spends its days in (not the journey there and back).
List<TransitStop> localTowns(TripPlan plan, TransitIndex index) {
  final seen = <String>{};
  final out = <TransitStop>[];
  void add(TransitStop? s) {
    if (s != null && seen.add(s.id)) out.add(s);
  }

  for (var i = 0; i < plan.days.length; i++) {
    final bases = dayBasesFor(plan, i, index);
    add(bases.startFrom);
    for (final s in dayTowns(plan.days[i], index, startFrom: bases.startFrom)) {
      add(s);
    }
    add(bases.sleepAt);
  }
  return out;
}

/// Short money and time tips for an Indian trip, from its own data: the
/// shared jeeps and local buses that run between its towns, fixed taxi
/// rates, weekend crowds on its dates, and hotel check-in and checkout
/// against its journeys. Nothing here names a fare or time the data
/// doesn't have.
List<String> moneyAndTimeTips(TripPlan plan, {TransitIndex? index}) {
  final tips = <String>[];

  // Getting around: the cheapest ways that actually run here.
  if (index != null) {
    index = indexForPlan(index, plan);
    final towns = localTowns(plan, index);
    final ids = {for (final t in towns) t.id};
    final jeeps = <String>{};
    final buses = <String>{};
    for (final service in index.services) {
      final calls = [
        for (final c in service.calls)
          if (ids.contains(c.stopId)) c.stopId,
      ];
      if (calls.toSet().length < 2) continue;
      final names = [
        for (final id in {calls.first, calls.last}) ?index.stop(id)?.town,
      ]..sort();
      final pair = names.join('–');
      if (service.mode == TripLegMode.sharedJeep) {
        jeeps.add(pair);
      } else if (service.mode == TripLegMode.bus) {
        buses.add(pair);
      }
    }
    if (jeeps.isNotEmpty) {
      tips.add(
        'Shared jeeps run ${jeeps.take(3).join(', ')}: the cheapest way '
        'around. Pay on board.',
      );
    }
    if (buses.isNotEmpty) {
      tips.add(
        'Local buses link ${buses.take(3).join(', ')}, for much less than '
        'a taxi on the same road.',
      );
    }
  }
  tips.add(
    'Taxis and autos: ask for the union rate at the stand, or agree the '
    'fare before you get in.',
  );

  // Crowds: weekends are busier at popular places.
  final start = plan.startDate;
  if (start != null) {
    final dates = [
      for (var i = 0; i < plan.daysCount; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
    final weekend = dates.any(
      (d) => d.weekday == DateTime.saturday || d.weekday == DateTime.sunday,
    );
    tips.add(
      weekend
          ? 'Your dates include a weekend: popular places get crowded, so '
                'see them first thing in the morning.'
          : 'All weekdays: popular places are quieter than at weekends. '
                'Start early anyway; mornings are cooler and calmer.',
    );
  } else {
    tips.add('Start early: popular places are calmer before 10 AM.');
  }

  // Check-in and checkout against the journeys.
  final there = journeySpan(plan.gettingThere);
  final back = journeySpan(plan.returnJourney);
  final arrives = there == null ? null : there.arrives % 1440;
  final leaves = back?.departs;
  if (arrives != null && arrives < checkInMinute) {
    tips.add(
      'You get in around ${formatClock(arrives)}, before the usual 12 PM '
      'check-in: ask for an early check-in or leave your bags at the desk.',
    );
  }
  if (leaves != null && leaves > checkOutMinute + 60) {
    final mode = _modeWord(plan.returnJourney);
    tips.add(
      'Checkout is usually 11 AM: leave your bags at the desk until your '
      '${formatClock(leaves)} $mode.',
    );
  }
  if ((arrives == null || arrives >= checkInMinute) &&
      (leaves == null || leaves <= checkOutMinute + 60)) {
    tips.add('Hotels usually check in at 12 PM and check out at 11 AM.');
  }
  return tips;
}

String _modeWord(List<TripLeg> legs) {
  for (final leg in legs) {
    if (leg.departsMinutes == null) continue;
    return switch (leg.mode) {
      TripLegMode.train => 'train',
      TripLegMode.flight => 'flight',
      TripLegMode.sharedJeep => 'jeep',
      _ => 'bus',
    };
  }
  return 'journey';
}
