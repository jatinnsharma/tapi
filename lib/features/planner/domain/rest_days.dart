import 'package:latlong2/latlong.dart';

import '../../transit/domain/flights.dart' show straightKm;
import '../../transit/domain/travel_areas.dart';
import 'day_feasibility.dart' show inSlotOrder;
import 'planner_input.dart';
import 'trip_plan.dart';

// Places as high as Leh: the first days are for resting, and the high passes
// and lakes come last.

/// On a trip too short to rest first, only places this near the stay.
const _nearKm = 6.0;

/// How many places to see on a later day at most.
const _fullDay = 4;

/// [plan] with its first days kept for rest where [areas] says the
/// destination [at] needs it, and the places furthest out (usually the
/// highest) as late as possible. What no longer fits is left out. A trip no
/// longer than the rest keeps only places near the stay, and says it's too
/// short. Unchanged for people already up there.
TripPlan withRestDays(
  TripPlan plan,
  LatLng at,
  TravelAreas areas, {
  LatLng? from,
}) {
  final area = areas.at(at);
  if (area == null || area.restDays == 0 || plan.days.isEmpty) return plan;
  if (from != null && (areas.at(from)?.restDays ?? 0) > 0) return plan;

  double far(TripStop s) =>
      s.hasValidCoordinates ? straightKm(at, s.coordinates) : 0;
  double farthest(TripDayPlan d) =>
      d.stops.map(far).fold(0.0, (a, b) => a > b ? a : b);

  final rest = area.restDays;
  final height = area.altitudeM == null
      ? ''
      : ' at ${_metres(area.altitudeM!)}';
  if (plan.days.length <= rest) {
    final first = plan.days.first;
    return plan.copyWith(
      days: [
        for (final d in plan.days)
          d.copyWith(
            stops: [
              for (final s in d.stops)
                if (far(s) <= _nearKm) s,
            ],
            dayTip: identical(d, first)
                ? '${plan.days.length == 1 ? 'One day is' : '${plan.days.length} days are'} '
                      'too short for ${plan.destination}$height. '
                      '${area.restNote ?? 'The first $rest days are for rest.'} '
                      'Add days if you can.'
                : null,
          ),
      ],
    );
  }
  final early = plan.days.take(rest).toList();
  // The far days last, keeping each day's places together; a last day only
  // for travelling home stays last.
  final later = plan.days.skip(rest).toList();
  final home = later.isNotEmpty && later.last.stops.isEmpty
      ? later.removeLast()
      : null;
  later.sort((a, b) => farthest(a).compareTo(farthest(b)));

  final pool = [for (final d in early) ...d.stops]
    ..sort((a, b) => far(a).compareTo(far(b)));
  for (final stop in pool) {
    // Near places on the earliest day with room, far ones on the last.
    final order = [for (var i = 0; i < later.length; i++) i];
    for (final i in far(stop) <= 20 ? order : order.reversed) {
      if (later[i].stops.length >= _fullDay) continue;
      later[i] = inSlotOrder(
        later[i].copyWith(stops: [...later[i].stops, stop]),
      );
      break;
    }
  }
  if (home != null) later.add(home);

  TripDayPlan restDay(TripDayPlan d, int index) => TripDayPlan(
    dayNumber: d.dayNumber,
    title: 'Rest in ${plan.destination}',
    theme: 'Let your body get used to the height$height',
    stops: const [],
    foodSuggestions: d.foodSuggestions,
    dayTip: [
      ?area.restNote,
      if (index == 0)
        'Drink plenty of water and skip alcohol. A headache, nausea or '
            'breathlessness that gets worse means go lower and see a doctor.'
      else
        'If you feel well by evening, a slow walk near your stay is enough.',
    ].join(' '),
    planB: d.planB,
  );

  return plan.copyWith(
    days: [
      for (var i = 0; i < early.length; i++) restDay(early[i], i),
      for (var i = 0; i < later.length; i++)
        TripDayPlan(
          dayNumber: rest + i + 1,
          title: later[i].title,
          theme: later[i].theme,
          stops: later[i].stops,
          foodSuggestions: later[i].foodSuggestions,
          dayTip: later[i].dayTip,
          sleepAt: later[i].sleepAt,
          planB: later[i].planB,
        ),
    ],
  );
}

/// Whether day [dayIndex] of a trip to [at] is one of the first days at a
/// height that needs rest, so an empty day there is meant to be empty.
bool isRestDay(LatLng? at, int dayIndex, TravelAreas areas) =>
    at != null && dayIndex < (areas.at(at)?.restDays ?? 0);

String _metres(int m) =>
    m >= 1000 ? '${m ~/ 1000},${'${m % 1000}'.padLeft(3, '0')} m' : '$m m';

/// [plan] without the temples that are shut on its dates, when it has other
/// places to see. A trip to such a temple alone keeps it; its page says it's
/// shut.
TripPlan withoutShutTemples(TripPlan plan, TravelAreas areas) {
  final start = plan.startDate;
  if (start == null) return plan;
  final notes = <int, List<String>>{};
  final days = <TripDayPlan>[];
  for (var i = 0; i < plan.days.length; i++) {
    final date = DateTime(start.year, start.month, start.day + i);
    final keep = <TripStop>[];
    for (final stop in plan.days[i].stops) {
      final shut = areas.closedPlaces
          .where(
            (c) =>
                c.isNamed(stop.placeName) &&
                (!stop.hasValidCoordinates || c.isAt(stop.coordinates)) &&
                c.gate.stateOn(date) == WayState.shut,
          )
          .firstOrNull;
      if (shut == null) {
        keep.add(stop);
      } else {
        (notes[i] ??= []).add(
          'Left out ${stop.placeName}. ${shut.gate.describe(date)}',
        );
      }
    }
    days.add(plan.days[i].copyWith(stops: keep));
  }
  if (notes.isEmpty || days.every((d) => d.stops.isEmpty)) return plan;
  return plan.copyWith(
    days: [
      for (var i = 0; i < days.length; i++)
        notes[i] == null
            ? days[i]
            : days[i].copyWith(
                dayTip: [...notes[i]!, ?days[i].dayTip].join(' '),
              ),
    ],
  );
}

/// What the AI planner must know about the season at [at]: shut roads and
/// temples, days to rest, permits.
List<String> seasonRulesForPrompt(
  TravelAreas areas,
  LatLng at,
  PlannerInput input,
) {
  final day = input.startDate ?? DateTime.now();
  final area = areas.at(at);
  return [
    if (area != null) ...[
      for (final gate in area.gates)
        if (gate.stateOn(day) != WayState.open) '- ${gate.describe(day)}',
      if (area.restDays > 0)
        '- ${area.name} is at about ${area.altitudeM ?? 3500} m: plan nothing '
            'on the first ${area.restDays} days, which are for rest, and the '
            'highest and furthest places last.',
      if (area.permit != null) '- Permits: ${area.permit}',
    ],
    for (final c in areas.closedPlaces)
      if (straightKm(at, c.at) < 150 && c.gate.stateOn(day) == WayState.shut)
        '- Don\'t include ${c.name}. ${c.gate.describe(day)}',
  ];
}
