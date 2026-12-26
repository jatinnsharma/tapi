import 'package:latlong2/latlong.dart';

import '../../places/domain/verified_place.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../../transit/domain/travel_areas.dart';
import 'money_time_tips.dart';
import 'trip_plan.dart';
import 'trip_leg.dart';

/// One part of the "Before you go" checklist.
class ChecklistSection {
  const ChecklistSection(this.title, this.items);

  final String title;
  final List<String> items;
}

/// The verified places on [plan] (each once).
List<VerifiedPlace> verifiedPlacesOf(TripPlan plan, PlaceCatalog catalog) {
  final seen = <String>{};
  return [
    for (final day in plan.days)
      for (final stop in day.stops)
        if (catalog.byId(stop.verifiedPlaceId) case final p?
            when seen.add(p.id))
          p,
  ];
}

/// The highest point of [plan] in metres, from its towns, verified places
/// and the areas its stops are in (Leh); null when nothing on it has an
/// altitude.
int? maxAltitudeOf(
  TripPlan plan, {
  TransitIndex? index,
  PlaceCatalog? catalog,
  TravelAreas? areas,
}) {
  final heights = <int>[
    if (index != null)
      for (final town in tripTowns(plan, index)) ?town.altitudeM,
    if (catalog != null)
      for (final p in verifiedPlacesOf(plan, catalog)) ?p.altitudeM,
    if (areas != null)
      for (final day in plan.days)
        for (final s in day.stops)
          if (s.hasValidCoordinates) ?areas.at(s.coordinates)?.altitudeM,
  ];
  return heights.isEmpty ? null : heights.reduce((a, b) => a > b ? a : b);
}

/// What to sort out before leaving: permits and documents, cash, phone
/// signal, roads in winter, and altitude. Built from the trip's towns
/// (timetable stops) and verified places; sections with nothing to say
/// are left out.
List<ChecklistSection> beforeYouGo(
  TripPlan plan, {
  TransitIndex? index,
  PlaceCatalog? catalog,
  TravelAreas? areas,
  LatLng? at,
}) {
  at ??= plan.days
      .expand((d) => d.stops)
      .where((s) => s.hasValidCoordinates)
      .map((s) => s.coordinates)
      .firstOrNull;
  final area = at == null ? null : areas?.at(at);
  final towns = index == null ? const <TransitStop>[] : tripTowns(plan, index);
  final places = catalog == null ? const <VerifiedPlace>[] : verifiedPlacesOf(plan, catalog);
  final month = plan.startDate?.month;

  final permits = <String>{
    for (final p in places)
      if (p.permit != null) '${p.name}: ${p.permit}',
    if (at != null) ...?areas?.permitsFor(at: at),
  };
  final legs = [...plan.gettingThere, ...plan.returnJourney];
  final hrtc = legs.any((l) => l.operator == 'HRTC');
  final buses = legs.any((l) => l.mode == TripLegMode.bus);
  final trains = legs.any((l) => l.mode == TripLegMode.train);
  final documents = [
    hrtc
        ? 'Government photo ID for every traveller: hotels and HRTC ask for it.'
        : 'Government photo ID for every traveller: hotels ask for it.',
    ...permits,
    if (buses)
      hrtc
          ? 'Bus tickets: book the long-distance buses ahead (HRTC or the bus stand counter).'
          : 'Bus tickets: book the long-distance buses ahead (online or at the bus stand counter).',
    if (trains)
      'Train tickets: carry the ID you booked with; the ticket checker can ask for it.',
  ];

  String tipsOf(StopTip t, TransitStop town) => '${town.town}: ${t.text}';
  final cash = [
    for (final town in towns)
      for (final t in town.tips)
        if (t.isCash) tipsOf(t, town),
  ];
  final signal = [
    for (final town in towns)
      for (final t in town.tips)
        if (!t.isCash) tipsOf(t, town),
    if (towns.any((t) => t.tips.any((tip) => !tip.isCash && tip.text.contains('BSNL'))))
      'Consider a BSNL SIM as a backup, and download offline maps before you go.',
  ];

  final winter = month != null && VerifiedPlace.winterMonths.contains(month);
  final roads = <String>{
    if (winter)
      for (final p in places)
        if (p.winterRisk != null) '${p.name}: ${p.winterRisk}',
    // Hill towns only: Delhi and Chandigarh are on the timetable too.
    if (winter && towns.any((t) => (t.altitudeM ?? 0) >= 1000))
      'Check road status with the bus stand or the local police the day before; keep a spare day for snow.',
  }.toList();

  final known = maxAltitudeOf(plan, index: index, catalog: catalog);
  final top = [?known, ?area?.altitudeM].fold<int?>(
    null,
    (a, b) => a == null || b > a ? b : a,
  );
  final altitude = [
    ?area?.restNote,
    if (top != null && top >= 3000) ...[
      'The trip goes up to about ${_m(top)}. Take the first day there easy, drink plenty of water and skip alcohol.',
      'Headache, nausea or breathlessness that gets worse are signs of altitude sickness: go lower and get help.',
    ] else if (top != null && top >= 2500)
      'The trip goes up to about ${_m(top)}: walk slowly on the first day and drink plenty of water.',
  ];

  // Tickets that sell out or skip a long queue, from the verified data.
  final book = <String>{
    for (final p in places)
      if (p.bookAhead != null) '${p.name}: ${p.bookAhead}',
  }.toList();
  // Steps, slopes and wheelchairs, for elders, small kids and anyone who
  // can't walk far.
  final access = <String>{
    for (final p in places)
      if (p.access != null) '${p.name}: ${p.access}',
  }.toList();

  return [
    ChecklistSection('Permits & documents', documents),
    if (book.isNotEmpty) ChecklistSection('Book ahead', book),
    if (access.isNotEmpty) ChecklistSection('Steps & access', access),
    if (cash.isNotEmpty) ChecklistSection('Cash', cash),
    if (signal.isNotEmpty) ChecklistSection('Phone signal', signal),
    if (roads.isNotEmpty) ChecklistSection('Roads & season', roads),
    if (altitude.isNotEmpty) ChecklistSection('Altitude', altitude),
    ChecklistSection('Money & time', moneyAndTimeTips(plan, index: index)),
  ];
}

String _m(int metres) {
  final s = metres.toString();
  return s.length > 3
      ? '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)} m'
      : '$metres m';
}

/// A Plan B for day [dayIndex]: indoor places nearby for rain or snow, and
/// what to do around where the day starts if the bus is missed or the road
/// is shut. The AI's own Plan B ([TripDayPlan.planB]) comes first when it
/// wrote one. Null when there's nothing useful to say.
String? planBFor(
  TripPlan plan,
  int dayIndex, {
  TransitIndex? index,
  PlaceCatalog? catalog,
}) {
  final day = plan.days[dayIndex];
  if (day.planB != null && day.planB!.trim().isNotEmpty) return day.planB;
  if (catalog == null || catalog.isEmpty) return null;

  final inDay = {for (final s in day.stops) ?s.verifiedPlaceId};
  final bases = index == null ? null : dayBasesFor(plan, dayIndex, index);
  final startTown = bases?.startFrom;
  final firstPoint = day.stops
      .where((s) => s.hasValidCoordinates)
      .map((s) => s.coordinates)
      .firstOrNull;
  final anchor = startTown?.location ?? firstPoint;
  if (anchor == null) return null;

  final nearby = catalog.near(anchor, km: 15);
  // Indoor places in the town the day starts from (or nearby without a
  // timetable): a rain plan shouldn't need a long drive.
  final indoor = [
    for (final p in nearby)
      if (p.indoor && !inDay.contains(p.id))
        if (startTown == null || p.town == startTown.id) p.name,
  ].take(2).toList();
  final local = [
    for (final p in nearby)
      if (startTown == null || p.town == startTown.id)
        if (!inDay.contains(p.id)) p.name,
  ].take(2).toList();

  final movesTown = index != null &&
      dayTowns(day, index, startFrom: startTown).length > 1;
  final parts = [
    if (indoor.isNotEmpty)
      indoor.length == 1
          ? 'If it rains or snows: ${indoor.single} is indoors.'
          : 'If it rains or snows: ${indoor.join(' and ')} are indoors.',
    if (movesTown && local.isNotEmpty && startTown != null)
      'If you miss the bus or the road is closed: stay around ${startTown.town} and see ${local.join(' and ')}.',
  ];
  return parts.isEmpty ? null : parts.join(' ');
}
