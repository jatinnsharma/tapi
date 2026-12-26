import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../../core/theme/segments.dart';
import '../../../core/ui/friendly_error.dart';
import '../domain/must_visit.dart';
import '../domain/safety_tips.dart';
import '../../locations/presentation/place_photo_gallery.dart';
import '../../tracking/data/directions_service.dart';
import '../data/opening_hours_service.dart';
import '../data/saved_trips_repository.dart';
import '../data/trip_planner_service.dart';
import '../domain/opening_hours.dart';
import '../domain/rest_days.dart' show isRestDay;
import 'meeting_up_card.dart' show destinationOf;
import '../domain/trip_leg.dart' show formatDuration;
import '../domain/trip_plan.dart';
import 'essentials_section.dart';
import 'not_in_plan_section.dart';
import 'stop_actions.dart';
import 'stop_hours.dart';
import 'trip_day_widgets.dart';
import 'trip_essentials_view.dart';
import 'trip_summary_line.dart';
import 'trip_share.dart';
import 'rebalance_sheet.dart';
import '../../tours/presentation/publish_tour.dart';
import '../../../core/ui/confirm_destructive.dart';
import '../../../core/utils/sentences.dart';
import '../../places/data/place_catalog_repository.dart';
import '../../places/domain/verified_place.dart';
import '../domain/before_you_go.dart';
import '../domain/day_feasibility.dart';
import '../domain/left_out_places.dart';
import '../../locations/domain/location.dart';
import '../../wishlist/presentation/wishlist_button.dart';
import '../../transit/data/place_lookup.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/transit.dart';
import '../../transit/domain/transit_index.dart';
import '../../transit/domain/travel_areas.dart';
import '../../weather/domain/sun_times.dart';

/// Road route through a day's stops, keyed by their positions
/// ("lat,lng;lat,lng;..."). Null when it can't be fetched (offline); the map
/// then falls back to straight lines. Kept for the session, so switching
/// days doesn't refetch.
final _dayRouteProvider = FutureProvider.autoDispose
    .family<MultiStopRoute?, String>((ref, key) async {
      final points = [
        for (final pair in key.split(';'))
          LatLng(
            double.parse(pair.split(',')[0]),
            double.parse(pair.split(',')[1]),
          ),
      ];
      try {
        final route = await ref
            .read(directionsServiceProvider)
            .routeThrough(points);
        ref.keepAlive();
        return route;
      } catch (_) {
        return null;
      }
    });

String _routeKey(List<TripStop> stops) => stops
    .map(
      (s) =>
          '${s.latitude.toStringAsFixed(5)},${s.longitude.toStringAsFixed(5)}',
    )
    .join(';');

class ItineraryDetailScreen extends ConsumerStatefulWidget {
  const ItineraryDetailScreen({
    super.key,
    required this.plan,
    this.initialDayIndex = 0,
  });

  final TripPlan plan;

  /// The day tab to open on (0 = Day 1), e.g. today's day of the trip.
  final int initialDayIndex;

  @override
  ConsumerState<ItineraryDetailScreen> createState() =>
      _ItineraryDetailScreenState();
}

class _ItineraryDetailScreenState extends ConsumerState<ItineraryDetailScreen> {
  late TripPlan _plan;
  late int _selectedDayIndex = _clampDay(widget.initialDayIndex);
  bool _isRegenerating = false;

  /// The day's stops show drag handles to change their order.
  bool _reordering = false;

  /// Plan (the days) or Essentials (dates, weather, budget, packing).
  /// `?day=N` one past the last day opens Essentials, as before.
  late bool _essentials = widget.initialDayIndex >= widget.plan.days.length;

  final _page = ScrollController();

  /// The parts of Essentials that are open. What's still missing opens by
  /// itself.
  late final _open = <EssentialsPart>{
    if (widget.plan.startDate == null)
      EssentialsPart.dates
    else if (widget.plan.travelingFrom == null)
      EssentialsPart.travel,
  };

  @override
  void initState() {
    super.initState();
    _plan = widget.plan;
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  /// A new day, or the other half of the page, starts from its top. The photo
  /// stays folded if it was.
  void _toTop() {
    if (_page.hasClients && _page.offset > TripPhotoBar.foldsAfter) {
      _page.jumpTo(TripPhotoBar.foldsAfter);
    }
  }

  void _showEssentials(bool show) {
    if (show == _essentials) return;
    setState(() => _essentials = show);
    _toTop();
  }

  /// How to get there and back, opened in Essentials.
  void _openTravel() {
    _open
      ..clear()
      ..add(EssentialsPart.travel);
    _showEssentials(true);
  }

  int _clampDay(int index) =>
      index.clamp(0, (widget.plan.days.length - 1).clamp(0, 1 << 20));

  /// A plan with no days only has essentials.
  bool get _showingEssentials => _essentials || _plan.days.isEmpty;

  TripDayPlan get _currentDay => _plan.days[_selectedDayIndex];

  /// Shows and saves a change made on this phone.
  void _commit(TripPlan updated) {
    final stamped = updated.copyWith(updatedAt: DateTime.now());
    setState(() => _plan = stamped);
    ref.read(savedTripsListProvider.notifier).updatePlan(stamped);
  }

  void _selectDay(int index) {
    setState(() {
      _selectedDayIndex = index;
      _reordering = false;
    });
    if (!_showingEssentials) _toTop();
  }

  /// Re-plans the rest of the day (running late, tired, a place closed,
  /// rain), with Undo.
  Future<void> _adjustDay() async {
    final before = _plan;
    final updated = await showRebalanceSheet(
      context,
      ref,
      _plan,
      _selectedDayIndex,
    );
    if (updated == null || !mounted) return;
    _commit(updated);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Day adjusted.'),
        action: SnackBarAction(label: 'Undo', onPressed: () => _commit(before)),
      ),
    );
  }

  Future<void> _regenerateCurrentDay() async {
    final dayNumber = _currentDay.dayNumber;
    // An empty day has nothing to lose: no need to ask.
    if (_currentDay.stops.isNotEmpty) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Replan Day $dayNumber?'),
          content: const Text(
            'You\'ll get new stops and food ideas for this day. Other days '
            'stay the same, and you can undo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Replan day'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }
    final before = _plan;

    setState(() => _isRegenerating = true);

    try {
      final service = ref.read(tripPlannerServiceProvider);
      final newDay = await service.regenerateDay(
        currentPlan: _plan,
        dayNumber: _currentDay.dayNumber,
      );

      final updatedDays = List<TripDayPlan>.from(_plan.days);
      updatedDays[_selectedDayIndex] = newDay;

      _commit(_plan.copyWith(days: updatedDays));

      if (!mounted) return;
      showUndoSnackBar(
        context,
        message: 'Day ${newDay.dayNumber} replanned',
        onUndo: () => _commit(before),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Couldn\'t replan the day. ${friendlyError(e)}'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isRegenerating = false);
      }
    }
  }

  /// Reorders the selected day, and moves stops that don't fit to the next
  /// day (see [autoFixDay]), then says what changed.
  void _fixDay(TransitIndex? index, PlaceCatalog? catalog) {
    final fix = autoFixDay(
      _currentDay,
      contextForDay(
        _plan,
        _selectedDayIndex,
        index: index,
        catalog: catalog,
        walkKm: _plan.walking.walkKm,
      ),
    );
    if (fix.notes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Couldn't fix this automatically. Try removing a stop."),
        ),
      );
      return;
    }
    final days = List<TripDayPlan>.from(_plan.days);
    days[_selectedDayIndex] = fix.day;
    final next = _selectedDayIndex + 1;
    if (fix.movedOut.isNotEmpty && next < days.length) {
      days[next] = days[next].copyWith(
        stops: [...days[next].stops, ...fix.movedOut],
      );
    }
    _commit(_plan.copyWith(days: days));
    final moved = fix.movedOut.map((s) => s.placeName).join(', ');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          fix.movedOut.isEmpty
              ? 'Reordered the stops.'
              : next < days.length
              ? 'Moved $moved to Day ${days[next].dayNumber}.'
              : 'Removed $moved: not enough daylight on the last day.',
        ),
      ),
    );
  }

  /// Live mode: asks how late the traveller is running, shows what still
  /// fits before dark, and moves the rest to the next day.
  Future<void> _runningLate(
    TransitIndex? index,
    PlaceCatalog? catalog,
    DateTime? plannedDay,
  ) async {
    final delay = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('How late are you running?')),
            for (final minutes in const [30, 60, 90, 120, 180])
              ListTile(
                title: Text(formatDuration(minutes)),
                onTap: () => Navigator.of(context).pop(minutes),
              ),
          ],
        ),
      ),
    );
    if (delay == null || !mounted) return;
    final now = DateTime.now();
    final isToday = plannedDay != null &&
        plannedDay.year == now.year &&
        plannedDay.month == now.month &&
        plannedDay.day == now.day;
    final result = replanForDelay(
      _currentDay,
      contextForDay(
        _plan,
        _selectedDayIndex,
        index: index,
        catalog: catalog,
        walkKm: _plan.walking.walkKm,
      ),
      delayMinutes: delay,
      nowMinute: isToday ? now.hour * 60 + now.minute : null,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (result.drop.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Everything still fits before dark.')),
      );
      return;
    }
    final next = _selectedDayIndex + 1;
    final hasNext = next < _plan.days.length;
    final names = result.drop.map((s) => s.placeName).join(', ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Some stops won't fit"),
        content: Text(
          "Running ${formatDuration(delay)} late, $names won't fit before dark. "
          '${hasNext ? 'Move them to Day ${_plan.days[next].dayNumber}?' : 'Take them off today?'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep the plan'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(hasNext ? 'Move them' : 'Take them off'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final dropIds = {for (final s in result.drop) s.id};
    final days = List<TripDayPlan>.from(_plan.days);
    days[_selectedDayIndex] = _currentDay.copyWith(
      stops: [for (final s in _currentDay.stops) if (!dropIds.contains(s.id)) s],
    );
    if (hasNext) {
      days[next] = days[next].copyWith(
        stops: [...days[next].stops, ...result.drop],
      );
    }
    _commit(_plan.copyWith(days: days));
  }

  /// Where the traveller sleeps after the selected day; null puts it back
  /// to the trip's usual base.
  void _setSleepAt(String? town) {
    final updatedDays = List<TripDayPlan>.from(_plan.days);
    updatedDays[_selectedDayIndex] = town == null
        ? _currentDay.copyWith(clearSleepAt: true)
        : _currentDay.copyWith(sleepAt: town);
    _commit(_plan.copyWith(days: updatedDays));
  }

  void _moveStop(int oldIndex, int newIndex) {
    if (newIndex < 0 || newIndex >= _currentDay.stops.length) return;
    final stops = List<TripStop>.from(_currentDay.stops);
    final stop = stops.removeAt(oldIndex);
    stops.insert(newIndex, stop);

    final updatedDay = _currentDay.copyWith(stops: stops);
    final updatedDays = List<TripDayPlan>.from(_plan.days);
    updatedDays[_selectedDayIndex] = updatedDay;

    _commit(_plan.copyWith(days: updatedDays));
  }

  /// Adds a left-out place to the day being looked at, then checks the
  /// day again and says if it no longer works.
  void _addLeftOut(
    LeftOutPlace place,
    TransitIndex? index,
    PlaceCatalog? catalog,
  ) {
    final dayIndex = _selectedDayIndex;
    final day = _plan.days[dayIndex];
    final stop = TripStop(
      id: 'added-${DateTime.now().microsecondsSinceEpoch}',
      placeName: place.name,
      description: place.detail,
      timeSlot: 'Afternoon',
      durationMinutes: place.visitMinutes ?? defaultVisitMinutes,
      latitude: place.latitude,
      longitude: place.longitude,
      category: place.category ?? 'attraction',
      placeId: place.placeId,
    );
    final days = List<TripDayPlan>.from(_plan.days);
    days[dayIndex] = day.copyWith(stops: [...day.stops, stop]);
    final updated = _plan.copyWith(
      days: days,
      notInPlan: [
        for (final p in _plan.notInPlan)
          if (p.name != place.name) p,
      ],
    );
    _commit(updated);
    final check = checkDay(
      updated.days[dayIndex],
      contextForDay(
        updated,
        dayIndex,
        index: index,
        catalog: catalog,
        walkKm: updated.walking.walkKm,
      ),
    );
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          check.ok
              ? 'Added ${place.name} to Day ${day.dayNumber}.'
              : 'Added, but Day ${day.dayNumber} may not work now: '
                    '${check.issues.first.message}',
        ),
      ),
    );
  }

  /// Keeps a left-out place on the wishlist for another trip.
  Future<void> _saveLeftOut(LeftOutPlace place) async {
    final messenger = ScaffoldMessenger.of(context);
    await toggleWishlist(
      ref,
      ExploreLocation(
        id: place.placeId ?? 'left-out-${place.name}',
        name: place.name,
        category: categoryOfStop(place.category ?? ''),
        description: place.detail,
        latitude: place.latitude,
        longitude: place.longitude,
        city: _plan.destination.split(RegExp(r'[&(,]')).first.trim(),
      ),
    );
    messenger.showSnackBar(
      SnackBar(content: Text('Saved ${place.name} for your next trip.')),
    );
  }

  void _deleteStop(int index) {
    final before = _plan;
    final removed = _currentDay.stops[index];
    final stops = List<TripStop>.from(_currentDay.stops)..removeAt(index);
    final updatedDay = _currentDay.copyWith(stops: stops);
    final updatedDays = List<TripDayPlan>.from(_plan.days);
    updatedDays[_selectedDayIndex] = updatedDay;

    _commit(_plan.copyWith(days: updatedDays));

    showUndoSnackBar(
      context,
      message: '${removed.placeName} removed',
      onUndo: () => _commit(before),
    );
  }

  Future<void> _shareTrip(String how) async {
    if (how == 'tour') {
      await publishDayAsTour(context, ref, _plan, _selectedDayIndex);
      return;
    }
    if (how == 'image') {
      await showTripImageShare(context, _plan);
      return;
    }
    try {
      await shareTripAsText(_plan);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the share sheet.')),
      );
    }
  }

  /// The first stop of the current day not done yet, or null when all are.
  int? get _nextStopIndex {
    final i = _currentDay.stops.indexWhere((s) => !s.isCompleted);
    return i < 0 ? null : i;
  }

  void _setStopCompleted(int dayIndex, int stopIndex, bool done) {
    final day = _plan.days[dayIndex];
    final stops = List<TripStop>.from(day.stops);
    stops[stopIndex] = stops[stopIndex].copyWith(isCompleted: done);
    final updatedDays = List<TripDayPlan>.from(_plan.days);
    updatedDays[dayIndex] = day.copyWith(stops: stops);
    _commit(_plan.copyWith(days: updatedDays));
  }

  /// Starts a tracked trip to one stop. Its place id goes with it, so
  /// arriving (confirmed with the live photo, as for any place) counts as
  /// visiting that place, pays its XP and marks the stop done here.
  Future<void> _goToStop(int stopIndex) async {
    final dayIndex = _selectedDayIndex;
    final day = _plan.days[dayIndex];
    final stop = day.stops[stopIndex];
    final reached = await goToStop(context, ref, _plan, dayIndex, stopIndex);
    if (!mounted || !reached) return;
    final now = _plan.days[dayIndex].stops.indexWhere((s) => s.id == stop.id);
    if (now < 0 || _plan.days[dayIndex].stops[now].isCompleted) return;
    _setStopCompleted(dayIndex, now, true);

    final next = _selectedDayIndex == dayIndex ? _nextStopIndex : null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          next == null
              ? '${stop.placeName} done. Day ${day.dayNumber} complete!'
              : '${stop.placeName} done. Next: ${_currentDay.stops[next].placeName}',
        ),
        // Keeps the day moving: one tap starts the trip to the next stop.
        action: next == null
            ? null
            : SnackBarAction(label: 'Go', onPressed: () => _goToStop(next)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // A shared trip can change on a friend's phone while it's open here.
    if (_plan.isShared) {
      ref.listen(cloudTripProvider(_plan.id), (_, next) {
        final remote = next.value;
        if (remote == null || !remote.lastChanged.isAfter(_plan.lastChanged)) {
          return;
        }
        setState(() {
          _plan = remote;
          if (_selectedDayIndex >= _plan.days.length) {
            _selectedDayIndex = (_plan.days.length - 1).clamp(0, 1 << 20);
          }
        });
        ref.read(savedTripsListProvider.notifier).applyRemote(remote);
      });
    }

    final stops = _showingEssentials ? const <TripStop>[] : _currentDay.stops;
    final route = stops.length > 1
        ? ref.watch(_dayRouteProvider(_routeKey(stops))).value
        : null;
    final hasRoadPath = route != null && route.path.length > 1;
    final nextStop = _showingEssentials ? null : _nextStopIndex;

    // Opening hours for the day's stops: OpenStreetMap's, else the AI's
    // estimate.
    final hoursAsync = stops.isEmpty
        ? null
        : ref.watch(
            dayOpeningHoursProvider(
              encodeHoursQueries([
                for (final s in stops)
                  (
                    key: s.id,
                    placeId: s.placeId,
                    name: s.placeName,
                    lat: s.latitude,
                    lng: s.longitude,
                  ),
              ]),
            ),
          );
    final mapHours = hoursAsync?.value ?? const <String, String>{};
    ({OpeningHours? hours, HoursSource? source}) hoursOf(TripStop s) {
      final fromMap = OpeningHours.parse(mapHours[s.id]);
      if (fromMap != null) return (hours: fromMap, source: HoursSource.map);
      final fromAi = OpeningHours.parse(s.openingHours);
      if (fromAi != null) return (hours: fromAi, source: HoursSource.ai);
      return (hours: null, source: null);
    }

    final plannedDay = _showingEssentials || _plan.startDate == null
        ? null
        : DateUtils.dateOnly(_plan.startDate!)
              .add(Duration(days: _currentDay.dayNumber - 1));
    final closedStops = [
      for (final s in stops)
        if (!s.isCompleted &&
            verdictFor(hoursOf(s).hours, plannedDay, s.timeSlot) ==
                HoursVerdict.closedThatDay)
          s.placeName,
    ];

    // Which bus to catch between towns, and the last one back.
    final loadedIndex = _showingEssentials
        ? null
        : ref.watch(transitIndexProvider).value;
    final transitIndex = loadedIndex == null
        ? null
        : indexForPlan(loadedIndex, _plan);
    final dayBases = transitIndex == null
        ? null
        : dayBasesFor(_plan, _selectedDayIndex, transitIndex);
    final transitNotes = transitIndex == null
        ? const <DayTransitNote>[]
        : transitNotesForDay(
            _currentDay,
            transitIndex,
            base: dayBases?.sleepAt,
            startFrom: dayBases?.startFrom,
            home: homeAfterDay(_plan, _selectedDayIndex, transitIndex),
            wayHome: wayHomeOnDay(_plan, _selectedDayIndex),
          );
    // Does the day work: daylight, opening hours, altitude, winter. Re-run
    // on every edit, since it's worked out here.
    final catalog = _showingEssentials
        ? null
        : ref.watch(placeCatalogProvider).value;
    final dayCheck = _showingEssentials
        ? null
        : checkDay(
            _currentDay,
            contextForDay(
              _plan,
              _selectedDayIndex,
              index: transitIndex,
              catalog: catalog,
              walkKm: _plan.walking.walkKm,
            ),
          );
    // The bus banner already covers the last bus.
    final dayIssues = [
      for (final issue in dayCheck?.issues ?? const <FeasibilityIssue>[])
        if (issue.kind != FeasibilityKind.lastBus) issue,
    ];
    // How long to reach each place (from the place before, or for the
    // first one from where the day starts), worked out from the distance.
    final startFrom = dayBases?.startFrom;
    final reachLabels = <String, String>{};
    final scheduled = dayCheck?.schedule.stops ?? const <ScheduledStop>[];
    for (var k = 0; k < scheduled.length; k++) {
      final s = scheduled[k];
      if (s.travelIn <= 0 || !s.stop.hasValidCoordinates) continue;
      final before = k == 0
          ? startFrom?.location
          : scheduled[k - 1].stop.hasValidCoordinates
          ? scheduled[k - 1].stop.coordinates
          : null;
      if (before == null) continue;
      reachLabels[s.stop.id] = travelInLabel(
        s.travelIn,
        walk: isWalk(before, s.stop.coordinates, walkKm: _plan.walking.walkKm),
        from: k == 0 ? startFrom?.name : null,
      );
    }
    final arrivals = {
      for (final s in dayCheck?.schedule.stops ?? const <ScheduledStop>[])
        s.stop.id: s.afterLunch
            ? '${s.arriveLabel} · after lunch'
            : s.arriveLabel,
    };

    // Sunrise, sunset and golden hour where the day starts, for planning
    // photos and getting back before dark.
    final firstPlace = stops.where((s) => s.hasValidCoordinates).firstOrNull;
    final sun = plannedDay == null || firstPlace == null
        ? null
        : sunTimesFor(
            plannedDay,
            firstPlace.latitude,
            firstPlace.longitude,
            // India's clock, wherever the phone is.
          );

    // What to do if it rains, the road shuts or the bus is missed.
    final planB = _showingEssentials
        ? null
        : planBFor(
            _plan,
            _selectedDayIndex,
            index: transitIndex,
            catalog: catalog,
          );

    // Cash and signal in the towns the day goes to.
    final dayTips = transitIndex == null
        ? const <String>[]
        : {
            for (final town in dayTowns(
              _currentDay,
              transitIndex,
              startFrom: dayBases?.startFrom,
            ).skip(1))
              for (final tip in town.tips) '${town.town}: ${tip.text}',
          }.toList();
    final sleepOptions = transitIndex == null
        ? const <TransitStop>[]
        : sleepOptionsFor(_plan, transitIndex);

    final notes = <DayNote>[
      if (transitNotes.isNotEmpty && !transitNotes.any((n) => n.warning))
        (
          icon: Icons.directions_bus_outlined,
          feature: FeatureTint.travel,
          title: 'Getting around',
          lines: [
            for (final n in transitNotes) n.text,
            'Timings from public listings; confirm at the bus stand.',
          ],
        ),
      if (_showingEssentials ? null : _currentDay.dayTip case final tip?)
        (
          icon: Icons.lightbulb_outline_rounded,
          feature: FeatureTint.explore,
          title: 'Local tip',
          lines: sentences(tip),
        ),
      if (dayTips.isNotEmpty)
        (
          icon: Icons.payments_outlined,
          feature: FeatureTint.plan,
          title: 'Cash & signal',
          lines: dayTips,
        ),
      if (planB != null)
        (
          icon: Icons.umbrella_outlined,
          feature: FeatureTint.time,
          title: 'Plan B',
          lines: sentences(planB),
        ),
    ];

    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final doneCount = stops.where((s) => s.isCompleted).length;
    // Changing what's left of the day only makes sense on the day itself (or
    // when the trip has no dates to tell).
    // Before the trip there's nowhere to go yet, but a lot to get ready.
    final start = _plan.startDate;
    final upcoming =
        start != null &&
        DateUtils.dateOnly(DateTime.now()).isBefore(DateUtils.dateOnly(start));
    final live =
        nextStop != null &&
        (plannedDay == null || DateUtils.isSameDay(plannedDay, DateTime.now()));

    return Scaffold(
      body: CustomScrollView(
        controller: _page,
        slivers: [
          TripPhotoBar(
            plan: _plan,
            actions: [
              PhotoIconButton(
                icon: Icons.photo_library_outlined,
                tooltip: 'Trip album',
                onPressed: () => context.push('/trips/${_plan.id}/album'),
              ),
              PhotoIconButton(
                icon: Icons.share_outlined,
                tooltip: 'Share trip',
                onPressed: _showShareSheet,
              ),
              PopupMenuButton<VoidCallback>(
                tooltip: 'More',
                icon: const PhotoButtonFace(Icons.more_vert_rounded),
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (!_showingEssentials)
                    PopupMenuItem(
                      value: _regenerateCurrentDay,
                      enabled: !_isRegenerating,
                      child: ListTile(
                        leading: const Icon(Icons.autorenew_rounded),
                        title: Text('Replan Day ${_currentDay.dayNumber}'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  PopupMenuItem(
                    value: () => showSafetyTipsModal(context),
                    child: const ListTile(
                      leading: Icon(Icons.shield_outlined),
                      title: Text('Safety & helplines'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ],
          ),
          PinnedHeaderSliver(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.bg,
                border: Border(bottom: BorderSide(color: colors.hairline)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // A plan with no days only has essentials.
                  if (_plan.days.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                      child: AppSegments<bool>(
                        segments: const [
                          (
                            value: false,
                            label: 'Plan',
                            icon: Icons.route_outlined,
                          ),
                          (
                            value: true,
                            label: 'Essentials',
                            icon: Icons.luggage_outlined,
                          ),
                        ],
                        selected: _showingEssentials,
                        onSelected: _showEssentials,
                      ),
                    ),
                  if (!_showingEssentials)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: DayStrip(
                        plan: _plan,
                        selected: _selectedDayIndex,
                        onSelected: _selectDay,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_isRegenerating)
            const SliverToBoxAdapter(child: LinearProgressIndicator()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            sliver: _showingEssentials
                ? TripEssentialsView(
                    plan: _plan,
                    open: _open,
                    onEdit: _commit,
                    onStored: (stored) => setState(() => _plan = stored),
                  )
                : SliverList.list(
                    children: [
                      TripSummaryLine(plan: _plan, onChooseTravel: _openTravel),
                      const SizedBox(height: 20),
                      DayHeading(day: _currentDay),
                      const SizedBox(height: 14),
                      DayFactsCard(
                        sun: sun,
                        sleepAt: dayBases?.sleepAt,
                        sleepOptions:
                            _selectedDayIndex < _plan.days.length - 1
                            ? sleepOptions
                            : const [],
                        onSleepAt: _setSleepAt,
                      ),
                      // What needs doing something about, first.
                      ..._warnings(
                        closedStops: closedStops,
                        plannedDay: plannedDay,
                        dayIssues: dayIssues,
                        busWarnings: transitNotes.any((n) => n.warning)
                            ? transitNotes
                            : const [],
                        transitIndex: transitIndex,
                        catalog: catalog,
                      ),
                      if (stops.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        DayMap(
                          stops: stops,
                          route: hasRoadPath ? route.path : null,
                          nextStop: nextStop,
                          onExpand: () => _openFullMap(
                            stops,
                            hasRoadPath ? route.path : null,
                            nextStop,
                          ),
                        ),
                        SectionHeader(
                          title: _reordering
                              ? 'Drag to change the order'
                              : '${stops.length} '
                                    '${stops.length == 1 ? 'stop' : 'stops'}'
                                    '${doneCount > 0 ? ', $doneCount done' : ''}',
                          actionLabel: stops.length < 2
                              ? null
                              : _reordering
                              ? 'Done'
                              : 'Reorder',
                          onAction: () =>
                              setState(() => _reordering = !_reordering),
                          padding: const EdgeInsets.only(top: 12, bottom: 6),
                        ),
                      ] else
                        const SizedBox(height: 14),
                      if (stops.isEmpty &&
                          endsWithTravelDay(_plan) &&
                          _selectedDayIndex == _plan.days.length - 1)
                        const GateCard(
                          icon: Icons.directions_bus_outlined,
                          title: 'Travel day',
                          message:
                              'No places today, so you don\'t miss your '
                              'ride home.',
                          feature: FeatureTint.travel,
                        )
                      else if (stops.isEmpty &&
                          isRestDay(
                            destinationOf(
                              _plan,
                              ref.watch(townAtProvider(_plan.destination)).value,
                            )?.at,
                            _selectedDayIndex,
                            ref.watch(travelAreasProvider).value ??
                                TravelAreas.empty,
                          ))
                        const GateCard(
                          key: ValueKey('rest-day'),
                          icon: Icons.airline_seat_flat_rounded,
                          title: 'Rest day',
                          message:
                              'No places today, so your body can get used '
                              'to the height.',
                        )
                      else if (stops.isEmpty)
                        GateCard(
                          icon: Icons.event_note_outlined,
                          title: 'Nothing planned for this day',
                          message: 'Let the planner suggest stops for it.',
                          actionLabel: 'Plan this day',
                          onAction: _regenerateCurrentDay,
                        )
                      else if (_reordering)
                        // One clear handle per stop, inside its card; the
                        // order buttons stay in the stop's sheet.
                        ReorderableListView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          onReorderItem: _moveStop,
                          children: [
                            for (var idx = 0; idx < stops.length; idx++)
                              Padding(
                                key: ValueKey('reorder-${stops[idx].id}'),
                                padding: const EdgeInsets.only(bottom: 8),
                                child: StopCard(
                                  number: idx + 1,
                                  stop: stops[idx],
                                  destination: _plan.destination,
                                  isNext: false,
                                  verdict: HoursVerdict.unknown,
                                  onTap: null,
                                  trailing: ReorderableDragStartListener(
                                    index: idx,
                                    child: Semantics(
                                      label:
                                          'Drag to move ${stops[idx].placeName}',
                                      child: const SizedBox.square(
                                        dimension: 48,
                                        child: Icon(Icons.drag_handle_rounded),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        )
                      else
                        for (var idx = 0; idx < stops.length; idx++) ...[
                          // Getting to the first place of the day.
                          if (idx == 0 &&
                              reachLabels[stops[0].id] != null &&
                              !stops[0].isCompleted)
                            LegLine(
                              key: const ValueKey('reach-first-stop'),
                              label: reachLabels[stops[0].id],
                              walk: reachLabels[stops[0].id]!.contains('walk'),
                            ),
                          if (idx > 0 &&
                              (_currentDay.legInto(idx)?.mode.isScheduled ??
                                  false))
                            // A bus or shared jeep with its time beats the
                            // road distance: it's what to be on time for.
                            LegLine(
                              label: _currentDay.legInto(idx)!.summary,
                              walk: false,
                              scheduled: true,
                            )
                          else if (idx > 0)
                            LegLine(
                              // The road route when it's loaded; else an
                              // estimate from the distance; else the
                              // planner's own words.
                              label: route != null && idx - 1 < route.legs.length
                                  ? describeLeg(route.legs[idx - 1])
                                  : reachLabels[stops[idx].id] ??
                                        stops[idx].travelTimeFromPrevious,
                              walk: route != null && idx - 1 < route.legs.length
                                  ? route.legs[idx - 1].meters <=
                                        walkableLegMeters
                                  : reachLabels[stops[idx].id]?.contains(
                                          'walk',
                                        ) ??
                                        false,
                            ),
                          StopCard(
                            key: ValueKey('stop-${stops[idx].id}'),
                            number: idx + 1,
                            stop: stops[idx],
                            destination: _plan.destination,
                            arrival: arrivals[stops[idx].id],
                            isNext: idx == nextStop,
                            verdict: verdictFor(
                              hoursOf(stops[idx]).hours,
                              plannedDay,
                              stops[idx].timeSlot,
                            ),
                            onTap: () => _showStop(
                              idx,
                              hours: hoursOf(stops[idx]),
                              loadingHours: hoursAsync?.isLoading ?? false,
                              plannedDay: plannedDay,
                            ),
                          ),
                        ],
                      if (live && !_reordering) ...[
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.schedule_rounded),
                              label: const Text('Running late?'),
                              onPressed: () => _runningLate(
                                transitIndex,
                                catalog,
                                plannedDay,
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.tune_rounded),
                              label: const Text('Tired, rain or a place shut?'),
                              onPressed: _adjustDay,
                            ),
                          ],
                        ),
                      ],
                      if (notes.isNotEmpty) ...[
                        const SectionHeader(
                          title: 'Good to know',
                          padding: EdgeInsets.only(top: 24, bottom: 10),
                        ),
                        DayNotesCard(notes: notes),
                      ],
                      if (_currentDay.foodSuggestions.isNotEmpty) ...[
                        const SectionHeader(
                          title: 'Places to eat',
                          padding: EdgeInsets.only(top: 24, bottom: 10),
                        ),
                        SoftCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final (i, food)
                                  in _currentDay.foodSuggestions.indexed) ...[
                                if (i > 0) const SizedBox(height: 12),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.restaurant_menu_rounded,
                                      size: 20,
                                      color: colors
                                          .tint(FeatureTint.explore)
                                          .fg,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(food, style: text.bodyMedium),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      if (firstPlace != null) ...[
                        EmergencyCard(point: firstPlace.coordinates),
                        const SizedBox(height: 12),
                      ],
                      NotInPlanSection(
                        places: _plan.notInPlan,
                        dayNumber: _currentDay.dayNumber,
                        onAdd: (p) => _addLeftOut(p, transitIndex, catalog),
                        onSave: _saveLeftOut,
                      ),
                    ],
                  ),
          ),
        ],
      ),
      // The one main action: get ready before the trip, and on it go to the
      // next stop.
      bottomNavigationBar: _showingEssentials || stops.isEmpty
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: upcoming
                      ? AppButton(
                          key: const ValueKey('get-ready'),
                          label: 'Get ready: tickets, stays, packing',
                          icon: Icons.checklist_rounded,
                          expand: true,
                          onPressed: () => _showEssentials(true),
                        )
                      : nextStop == null
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.celebration_rounded,
                              color: colors.success,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Day ${_currentDay.dayNumber} done',
                              style: text.titleMedium,
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (FeatureFlags.xp) ...[
                              Text(
                                '+${stops[nextStop].xpReward ?? TripStop.defaultXp} '
                                'XP when you get there',
                                style: text.labelMedium?.copyWith(
                                  color: colors.rewardText,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            AppButton(
                              label:
                                  'Go to stop ${nextStop + 1}: '
                                  '${stops[nextStop].placeName}',
                              icon: Icons.navigation_rounded,
                              expand: true,
                              onPressed: () => _goToStop(nextStop),
                            ),
                          ],
                        ),
                ),
              ),
            ),
    );
  }

  /// What's wrong with the day, each with what to do about it.
  List<Widget> _warnings({
    required List<String> closedStops,
    required DateTime? plannedDay,
    required List<FeasibilityIssue> dayIssues,
    required List<DayTransitNote> busWarnings,
    required TransitIndex? transitIndex,
    required PlaceCatalog? catalog,
  }) {
    final missing = missingMustVisitNotes(_plan);
    final fixable = dayIssues.any((i) => i.fixable);
    final one = closedStops.length == 1;
    return [
      for (final banner in [
        // A stop that's closed on this day of the week.
        if (closedStops.isNotEmpty && plannedDay != null)
          StatusBanner(
            kind: StatusKind.warning,
            title:
                '${closedStops.join(', ')} ${one ? 'is' : 'are'} closed on '
                '${DateFormat('EEEE').format(plannedDay)}s',
            message:
                'Move ${one ? 'it' : 'them'} to another day, or replan this '
                'day.',
            actionLabel: 'Replan day',
            onAction: _regenerateCurrentDay,
          ),
        if (missing.isNotEmpty)
          StatusBanner(
            kind: StatusKind.warning,
            title: 'Must-see places not in this plan',
            message: bulleted(missing),
          ),
        if (dayIssues.isNotEmpty)
          StatusBanner(
            kind: StatusKind.warning,
            title: 'This day may not work',
            message: bulleted([for (final i in dayIssues) i.message]),
            actionLabel: fixable ? 'Fix this day' : null,
            onAction: fixable ? () => _fixDay(transitIndex, catalog) : null,
          ),
        if (busWarnings.isNotEmpty)
          StatusBanner(
            kind: StatusKind.warning,
            title: 'Getting around',
            message: [
              bulleted([for (final n in busWarnings) n.text]),
              'Timings from public listings; confirm at the bus stand.',
            ].join('\n'),
          ),
      ]) ...[const SizedBox(height: 14), banner],
    ];
  }

  void _showShareSheet() {
    showAppSheet<void>(
      context,
      title: 'Share trip',
      body: Column(
        children: [
          for (final (how, icon, label, detail) in [
            ('text', Icons.notes, 'As text', 'The plan in a message'),
            (
              'image',
              Icons.image_outlined,
              'As an image',
              'A picture of the plan',
            ),
            if (!_showingEssentials)
              (
                'tour',
                Icons.tour_outlined,
                'Publish Day ${_currentDay.dayNumber} as a tour',
                'Others can follow your route',
              ),
          ])
            Builder(
              builder: (sheetContext) => AppListTile(
                leading: Icon(icon),
                title: label,
                subtitle: detail,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _shareTrip(how);
                },
              ),
            ),
        ],
      ),
    );
  }

  void _openFullMap(List<TripStop> stops, List<LatLng>? path, int? nextStop) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('Day ${_currentDay.dayNumber}')),
          body: DayMapView(
            stops: stops,
            route: path,
            nextStop: nextStop,
            interactive: true,
          ),
        ),
      ),
    );
  }

  /// A stop's details and its edits (done, order, remove) in one sheet.
  void _showStop(
    int index, {
    required ({OpeningHours? hours, HoursSource? source}) hours,
    required bool loadingHours,
    required DateTime? plannedDay,
  }) {
    final dayIndex = _selectedDayIndex;
    final stop = _currentDay.stops[index];
    final count = _currentDay.stops.length;
    showAppSheet<void>(
      context,
      title: stop.placeName,
      body: Builder(
        builder: (sheetContext) {
          final text = Theme.of(sheetContext).textTheme;
          final colors = AppColors.of(sheetContext);
          void then(VoidCallback action) {
            Navigator.of(sheetContext).pop();
            action();
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PlacePhotoGallery(
                key: ValueKey('photos-${stop.id}'),
                place: stopAsPlace(stop, _plan.destination),
                height: 180,
                radius: AppRadius.md,
              ),
              const SizedBox(height: 12),
              Text(
                '${stop.timeSlot} · ${stop.durationMinutes} min',
                style: text.labelLarge?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: 4),
              StopHours(
                key: ValueKey('hours-${stop.id}'),
                hours: hours.hours,
                source: hours.source,
                loading: loadingHours,
                plannedDay: plannedDay,
                timeSlot: stop.timeSlot,
              ),
              const SizedBox(height: 8),
              Text(stop.description, style: text.bodyLarge),
              if (stop.tip != null) ...[
                const SizedBox(height: 12),
                StatusBanner(
                  kind: StatusKind.info,
                  title: 'Tip',
                  message: stop.tip,
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  AppButton.tertiary(
                    label: stop.isCompleted ? 'Mark not done' : 'Mark done',
                    icon: stop.isCompleted
                        ? Icons.undo_rounded
                        : Icons.check_circle_outline,
                    onPressed: () => then(
                      () =>
                          _setStopCompleted(dayIndex, index, !stop.isCompleted),
                    ),
                  ),
                  if (index > 0)
                    AppButton.tertiary(
                      label: 'Move earlier',
                      icon: Icons.arrow_upward_rounded,
                      onPressed: () => then(() => _moveStop(index, index - 1)),
                    ),
                  if (index < count - 1)
                    AppButton.tertiary(
                      label: 'Move later',
                      icon: Icons.arrow_downward_rounded,
                      onPressed: () => then(() => _moveStop(index, index + 1)),
                    ),
                  AppButton.tertiary(
                    label: 'Remove',
                    icon: Icons.delete_outline_rounded,
                    onPressed: () => then(() => _deleteStop(index)),
                  ),
                ],
              ),
            ],
          );
        },
      ),
      action: Builder(
        builder: (sheetContext) => AppButton(
          label: FeatureFlags.xp
              ? 'Go here · +${stop.xpReward ?? TripStop.defaultXp} XP'
              : 'Go here',
          icon: Icons.navigation_rounded,
          expand: true,
          onPressed: () {
            Navigator.of(sheetContext).pop();
            _goToStop(index);
          },
        ),
      ),
    );
  }
}
