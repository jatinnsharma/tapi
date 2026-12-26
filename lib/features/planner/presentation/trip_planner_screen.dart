import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../../core/theme/ticket.dart';
import '../../../core/ui/cached_photo.dart';
import '../../../core/ui/friendly_error.dart';
import '../../explore/data/city_repository.dart';
import '../../explore/domain/city.dart';
import '../../explore/domain/season_picks.dart';
import '../../explore/presentation/widgets/city_picker_modal.dart';
import '../../places/data/place_catalog_repository.dart';
import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/place_lookup.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../transit/domain/travel_areas.dart';
import '../../transit/presentation/ways_there_card.dart';
import '../data/leave_rides.dart' show workWeekProvider;
import '../data/saved_trips_repository.dart';
import '../data/trip_cover.dart';
import '../data/trip_planner_service.dart';
import '../domain/leave_planner.dart' show WorkWeek, dayTime;
import '../domain/meet_up.dart';
import '../domain/must_visit.dart' show samePlaceName;
import '../domain/planner_input.dart';
import '../domain/trip_leg.dart' show TripLeg, formatClock;
import '../domain/trip_request_parser.dart';
import '../domain/trip_timing.dart';
import '../../preferences/application/preferences_service.dart';
import '../../preferences/domain/preference_mapping.dart';
import 'meet_up_section.dart';
import 'planner_widgets.dart';

class TripPlannerScreen extends ConsumerStatefulWidget {
  const TripPlannerScreen({
    super.key,
    this.initialDestination,
    this.initialCityId,
    this.initialFrom,
    this.initialStart,
    this.initialDays,
  });

  final String? initialDestination;
  final String? initialCityId;

  /// From the leave planner: where from, the first day and how many.
  final String? initialFrom;
  final DateTime? initialStart;
  final int? initialDays;

  @override
  ConsumerState<TripPlannerScreen> createState() => _TripPlannerScreenState();
}

class _TripPlannerScreenState extends ConsumerState<TripPlannerScreen> {
  late final TextEditingController _destinationCtrl;
  final TextEditingController _originCtrl = TextEditingController();
  String? _cityId;

  int _daysCount = 3;
  TripCompanion _companion = TripCompanion.friends;
  TripPace _pace = TripPace.moderate;
  // Budget unless the traveller saved another level in Preferences.
  TripBudget _budget = TripBudget.budget;
  WalkingLevel _walking = WalkingLevel.some;
  final Set<String> _selectedInterests = {'Heritage', 'Street Food'};
  String _language = 'en'; // 'en', 'hinglish' or 'hi'
  DateTime? _startDate;

  /// How many are going; null until set (the companion's default then).
  int? _travellers;
  final TextEditingController _budgetCtrl = TextEditingController();
  FoodPreference? _food;
  bool _eldersOrKids = false;
  bool _ownCar = false;

  /// Ages of the children going (part of [_people]).
  final List<int> _childAges = [];
  int _seniors = 0;

  /// Small children or anyone 60+: plan an easier day, unless they turned
  /// it off.
  void _easyIfNeeded() {
    if (_seniors > 0 || _childAges.any((a) => a < 8)) _eldersOrKids = true;
  }

  /// The four questions; every one but the first can be skipped.
  static const _steps = ['Where', 'Who', 'Time', 'Likes'];
  int _step = 0;

  /// The earliest they can leave home, and when they must be back (see
  /// [PlannerInput.leaveAfter], [PlannerInput.homeBy]).
  int? _leaveAfter;
  int? _homeBy;

  final List<String> _mustVisit = [];
  final TextEditingController _mustCtrl = TextEditingController();

  /// Where the city picked from the list is, for places to suggest.
  LatLng? _cityAt;

  /// People joining from other cities, and where everyone meets.
  List<TripStarter> _joining = [];
  MeetPlace? _meet;

  /// The two towns once typing stops, so each letter isn't looked up.
  String _settledFrom = '';
  String _settledTo = '';
  Timer? _settle;

  void _settleTowns() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      final from = _originCtrl.text.trim();
      final to = _request?.destination ?? _destinationCtrl.text.trim();
      if (from == _settledFrom && to == _settledTo) return;
      setState(() {
        _settledFrom = from;
        _settledTo = to;
      });
    });
  }

  TownAt? _townFor(String name) =>
      name.isEmpty ? null : ref.watch(townAtProvider(name)).value;

  /// Both towns, looked up whichever step is showing.
  TownAt? _homeTown;
  TownAt? _destinationTown;

  /// The person planning, then everyone joining.
  List<TripStarter> _startersFrom(TownAt? home) => [
    if (_originCtrl.text.trim().isNotEmpty)
      TripStarter(
        city: _originCtrl.text.trim(),
        latitude: home?.at.latitude,
        longitude: home?.at.longitude,
      ),
    ..._joining,
  ];

  /// Where the destination is, from what was picked or typed.
  MeetPlace? _destinationPlace(TownAt? town) {
    final name = _destinationCtrl.text.trim();
    final at =
        (_cityIdMatching(name) == null ? null : _cityAt) ?? town?.at;
    return at == null || name.isEmpty
        ? null
        : MeetPlace(
            name: town?.name ?? name,
            latitude: at.latitude,
            longitude: at.longitude,
          );
  }

  bool _isGenerating = false;
  String? _errorMessage;

  /// Bumped on every run and on Cancel: a result from an older run is
  /// dropped (not saved), so Cancel never leaves a stray trip behind.
  int _run = 0;

  static const _availableInterests = [
    'Heritage',
    'Spiritual',
    'Street Food',
    'Nature & Views',
    'Photography',
    'Local Bazaars',
    'Cafes',
    'Adventure',
  ];

  @override
  void initState() {
    super.initState();
    _destinationCtrl = TextEditingController(
      text: widget.initialDestination ?? '',
    );
    _cityId = widget.initialCityId;
    if (widget.initialFrom case final from?) _originCtrl.text = from;
    _settledFrom = _originCtrl.text.trim();
    _settledTo = _destinationCtrl.text.trim();
    _startDate = widget.initialStart;
    if (widget.initialDays case final days?) {
      _daysCount = days.clamp(1, maxTripDays);
    }
    _cityIdFor = widget.initialCityId == null
        ? null
        : widget.initialDestination;
    // Rebuild as the destination is typed (enables Plan, shows clear).
    _destinationCtrl.addListener(_onDestinationChanged);
    _applyPreferences();
  }

  /// Starts the form from the user's exploration preferences (who they go
  /// with, pace from difficulty, interests). Fields without a preference
  /// keep their defaults.
  Future<void> _applyPreferences() async {
    try {
      final prefs = await ref.read(userPreferencesProvider.future);
      if (!mounted) return;
      setState(() {
        _companion = companionFor(prefs) ?? _companion;
        _pace = paceFor(prefs) ?? _pace;
        _budget = budgetFor(prefs) ?? _budget;
        _walking = walkingFor(prefs) ?? _walking;
        final interests = plannerInterestsFor(prefs);
        if (interests != null) {
          _selectedInterests
            ..clear()
            ..addAll(interests);
        }
      });
    } catch (_) {
      // No saved preferences: keep the defaults.
    }
  }

  /// The destination text [_cityId] was picked for. If the user then types a
  /// different destination, the city no longer applies.
  String? _cityIdFor;

  /// [_cityId] if it still matches the destination [text], else null, so a
  /// plan is never grounded on a city the user has typed over.
  String? _cityIdMatching(String text) =>
      cityIdForDestination(cityId: _cityId, pickedFor: _cityIdFor, text: text);

  void _onDestinationChanged() {
    setState(() {});
    _settleTowns();
  }

  /// What the destination box says beyond a place ("kal se 3 din Kasol,
  /// 4 log"), read as a request. The planner uses the same reading.
  TripRequest? get _request {
    final text = _destinationCtrl.text.trim();
    if (text.isEmpty || _cityIdMatching(text) != null) return null;
    final r = parseTripRequest(text, today: DateTime.now());
    return r.foundDetails && r.destination.isNotEmpty ? r : null;
  }

  @override
  void dispose() {
    _settle?.cancel();
    _destinationCtrl.removeListener(_onDestinationChanged);
    _destinationCtrl.dispose();
    _originCtrl.dispose();
    _budgetCtrl.dispose();
    _mustCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCity() async {
    final city = await showCityPickerModal(context, forTrip: true);
    if (city != null && mounted) _choose(city);
  }

  Future<void> _pickStartDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate ?? today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 730)),
      helpText: 'First day of the trip',
    );
    if (picked != null) setState(() => _startDate = picked);
  }

  /// The trip as asked for so far.
  PlannerInput _inputFor(String dest) {
    final starters = _joining.isEmpty
        ? const <TripStarter>[]
        : _startersFrom(_homeTown);
    final together = starters.length > 1;
    return _input(
      dest,
      starters: together ? starters : const [],
      meet: together ? _meet : null,
      from: together
          ? startOfJourney(
              starters,
              _meet,
              _destinationPlace(_destinationTown),
            )
          : null,
    );
  }

  PlannerInput _input(
    String dest, {
    required List<TripStarter> starters,
    required MeetPlace? meet,
    required String? from,
  }) => PlannerInput(
    starters: starters,
    meetPlace: meet,
    destination: dest,
    cityId: _cityIdMatching(dest),
    daysCount: _daysCount,
    companion: _companion,
    pace: _pace,
    budget: _budget,
    interests: _selectedInterests.toList(),
    travelingFrom:
        from ??
        (_originCtrl.text.trim().isEmpty ? null : _originCtrl.text.trim()),
    language: _language,
    startDate: _startDate,
    walking: _walking,
    travellers: _travellers,
    budgetPerPersonInr: int.tryParse(
      _budgetCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
    ),
    food: _food,
    eldersOrKids: _eldersOrKids,
    ownCar: _ownCar,
    childAges: [..._childAges],
    seniors: _seniors,
    leaveAfter: _leaveAfter,
    homeBy: _homeBy,
    mustVisit: [..._mustVisit],
  );

  Future<void> _generateItinerary() async {
    final dest = _destinationCtrl.text.trim();
    if (dest.isEmpty) return;

    final run = ++_run;
    setState(() {
      _isGenerating = true;
      _errorMessage = null;
    });

    try {
      // Tapped before the starting city was found: the trip needs it to show
      // that person's way to the meeting place.
      final from = _originCtrl.text.trim();
      if (_joining.isNotEmpty && from.isNotEmpty && _homeTown == null) {
        try {
          _homeTown = await ref.read(townAtProvider(from).future);
        } catch (_) {}
        if (!mounted || run != _run) return;
      }
      final input = _inputFor(dest);

      final service = ref.read(tripPlannerServiceProvider);
      // Each step has its own time limit; this is the last safety net so
      // the progress screen can never stay forever.
      final generated = await service
          .generatePlan(input)
          .timeout(const Duration(minutes: 3));
      if (!mounted || run != _run) return; // Cancelled.

      // Saved on this phone at once; backed up in the background when signed
      // in.
      final plan = await ref
          .read(savedTripsListProvider.notifier)
          .save(generated);

      if (!mounted) return;

      // The trip opens on top of the form: Back comes to the form (to tweak
      // and plan again), then to where planning started (a place page,
      // Search).
      showGeneratedTrip(context, plan.id);
    } on TimeoutException {
      if (!mounted || run != _run) return;
      setState(() {
        _errorMessage =
            'This is taking too long. Check your internet connection and '
            'try again.';
      });
    } catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _errorMessage = 'Couldn\'t plan this trip. ${friendlyError(e)}';
      });
    } finally {
      if (mounted && run == _run) {
        setState(() => _isGenerating = false);
      }
    }
  }

  void _cancelGeneration() => setState(() {
    _run++;
    _isGenerating = false;
  });

  /// People going: as set, else the usual for the companion.
  int get _people =>
      _travellers ??
      switch (_companion) {
        TripCompanion.solo => 1,
        TripCompanion.couple => 2,
        TripCompanion.friends => 2,
        TripCompanion.family => 4,
      };

  /// The choices so far, in one line.
  String get _tailorSummary => [
    if (_travellers != null) '$_people ${_people == 1 ? 'person' : 'people'}',
    if (_childAges.isNotEmpty)
      '${_childAges.length} ${_childAges.length == 1 ? 'child' : 'children'}',
    if (_seniors > 0) '$_seniors aged 60+',
    if (_eldersOrKids) 'easy pace',
    _pace.label,
    _budget.label,
    if (int.tryParse(_budgetCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''))
        case final inr?)
      '${formatInr(inr)} each',
    ?_food?.label,
    if (_ownCar) 'own car',
    '${_walking.label.toLowerCase()} walking',
    if (_selectedInterests.isNotEmpty) _selectedInterests.join(', '),
    if (_originCtrl.text.trim().isNotEmpty) 'from ${_originCtrl.text.trim()}',
    for (final s in _joining) '${s.label} joins',
    if (_joining.isNotEmpty && _meet != null) 'meeting in ${_meet!.name}',
    if (_leaveAfter case final at?) 'leaving after ${leaveAfterText(at)}',
    if (_homeBy case final by?) 'home by ${homeByText(by)}',
    if (_mustVisit.isNotEmpty) 'must see ${_mustVisit.join(', ')}',
    if (_language == 'hi') 'हिंदी',
    if (_language == 'hinglish') 'Hinglish',
  ].join(' · ');

  void _back() {
    if (_isGenerating) {
      _cancelGeneration();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go('/trips');
    }
  }

  @override
  Widget build(BuildContext context) {
    final destination = _destinationCtrl.text.trim();
    _homeTown = _townFor(_settledFrom);
    _destinationTown = _townFor(_settledTo);
    return PopScope(
      // Back while planning cancels instead of leaving.
      canPop: !_isGenerating,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancelGeneration();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Plan a trip'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Back',
            onPressed: _back,
          ),
          actions: [
            if (!_isGenerating)
              AppIconButton(
                icon: Icons.luggage_outlined,
                tooltip: 'My trips',
                onPressed: () => context.go('/trips'),
              ),
          ],
        ),
        body: _isGenerating
            ? PlanningProgress(
                destination: destination,
                cityId: _cityIdMatching(destination),
                onCancel: _cancelGeneration,
              )
            : _buildForm(context),
        bottomNavigationBar: _isGenerating
            ? null
            : PlannerActions(
                onPlan: destination.isEmpty ? null : _generateItinerary,
                nextLabel: _step < _nextLabels.length
                    ? _nextLabels[_step]
                    : null,
                onNext: _step < _nextLabels.length
                    ? () => setState(() => _step++)
                    : null,
              ),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final muted = text.bodySmall?.copyWith(color: colors.textSecondary);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: PlannerStepBar(
            steps: _steps,
            current: _step,
            onTap: (i) => setState(() => _step = i),
          ),
        ),
        Expanded(
          child: ListView(
            // Each step opens at its top.
            key: ValueKey('planner-step-$_step'),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              if (_errorMessage != null) ...[
                StatusBanner(
                  kind: StatusKind.error,
                  title: 'Trip not planned',
                  message: _errorMessage,
                  actionLabel: 'Try again',
                  onAction: _generateItinerary,
                ),
                const SizedBox(height: 16),
              ],
              ...switch (_step) {
                0 => _whereStep(text, muted),
                1 => _whoStep(text, muted),
                2 => _timeStep(text, muted),
                _ => _likesStep(text, muted),
              },
            ],
          ),
        ),
      ],
    );
  }

  static const _nextLabels = [
    "who's going and budget",
    'time and leaves',
    'what you like',
  ];

  /// 1. Where, from where, how long and when.
  List<Widget> _whereStep(TextTheme text, TextStyle? muted) {
    final dateFormat = DateFormat('EEE, d MMM');
    final home = _homeTown;
    final town = _destinationTown;
    final to = _destinationPlace(town);
    final start = _startDate ?? _request?.startDate;
    // The journey together: from the meeting place, else from home.
    final meet = _joining.isEmpty ? null : _meet;
    final (fromName, fromAt) =
        meet != null && to != null && !isSameTown(meet, to)
        ? (meet.name, meet.at)
        : (home?.name, home?.at);
    final typed = _destinationCtrl.text.trim();
    final pickedId = _cityIdMatching(typed);
    // Typed names wait until the typing stops, so photos don't flicker.
    final place = pickedId == null && _settledTo != typed
        ? null
        : ref
              .watch(
                tripCoverProvider((
                  cityId: pickedId,
                  destination: _request?.destination ?? typed,
                  lat: town?.at.latitude,
                  lng: town?.at.longitude,
                )),
              )
              .value;
    final fromUnknown =
        _settledFrom.isNotEmpty &&
        _settledFrom == _originCtrl.text.trim() &&
        switch (ref.watch(townAtProvider(_settledFrom))) {
          AsyncData(value: null) || AsyncError() => true,
          _ => false,
        };
    return [
      const PlannerIntro(
        title: 'Where to?',
        line: 'Just the place is enough. The rest is optional.',
      ),
      _placeFields(muted),
      if (fromUnknown)
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 4),
          child: Text(
            'Couldn\'t find "$_settledFrom". Check the spelling to see your '
            'way there.',
            key: const ValueKey('from-unknown'),
            style: text.bodyMedium,
          ),
        ),
      const SizedBox(height: 18),
      if (typed.isEmpty) ...[
        _placeIdeas(),
        const SizedBox(height: 6),
      ]
      else if (place != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _placePreview(text, place, start),
        ),
      QuestionCard(
        icon: Icons.event_outlined,
        feature: FeatureTint.time,
        title: 'When and how long?',
        line: 'Dates add the weather, a packing list and what runs that day.',
        children: [
          Row(
            children: [
              Expanded(
                child: AppButton.secondary(
                  icon: Icons.event_outlined,
                  label: _startDate == null
                      ? 'Pick the first day'
                      : '${dateFormat.format(_startDate!)} – '
                            '${dateFormat.format(_startDate!.add(Duration(days: _daysCount - 1)))}',
                  onPressed: _pickStartDate,
                ),
              ),
              if (_startDate != null)
                AppIconButton(
                  icon: Icons.clear,
                  tooltip: 'Clear date',
                  onPressed: () => setState(() => _startDate = null),
                ),
            ],
          ),
          const SizedBox(height: 10),
          CountRow(
            label: 'How long',
            line: _daysCount == 1
                ? 'A day out, no night to stay'
                : '${_daysCount - 1} ${_daysCount == 2 ? 'night' : 'nights'} '
                      'to stay, nights on the road extra',
            value: '$_daysCount ${_daysCount == 1 ? 'day' : 'days'}',
            valueWidth: 64,
            fewer: 'Fewer days',
            more: 'More days',
            onMinus: _daysCount > 1
                ? () => setState(() => _daysCount--)
                : null,
            onPlus: _daysCount < maxTripDays
                ? () => setState(() => _daysCount++)
                : null,
          ),
        ],
      ),
      // After the date: where to meet depends on what goes that day.
      QuestionCard(
        icon: Icons.group_add_outlined,
        feature: FeatureTint.memories,
        title: 'Coming from different cities?',
        line: 'See where to meet, and everyone\'s own way there and home.',
        children: [
          MeetUpSection(
            starters: _startersFrom(home),
            meetPlace: _meet,
            destination: to,
            day: start,
            onChanged: (starters, meet) => setState(() {
              _joining = starters.skip(1).toList();
              _meet = meet;
              if (_people < starters.length) _travellers = starters.length;
            }),
          ),
        ],
      ),
      if (!_ownCar && to != null && fromName != null && fromAt != null)
        QuestionCard(
          icon: Icons.route_rounded,
          feature: FeatureTint.travel,
          title: '$fromName to ${to.name}',
          children: [
            WaysThereCard(
              fromName: fromName,
              from: fromAt,
              toName: to.name,
              to: to.at,
              toState: town?.state,
              day: start,
              brief: true,
            ),
          ],
        ),
    ];
  }

  /// Where to and where from.
  Widget _placeFields(TextStyle? muted) => TicketCard(
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TicketField(
            controller: _destinationCtrl,
            label: 'Going to',
            hint: 'A city or place in India',
            icon: Icons.location_on_rounded,
            textInputAction: TextInputAction.done,
            onClear: () {
              _destinationCtrl.clear();
              _cityId = null;
              _cityIdFor = null;
            },
          ),
          if (_request case final request?)
            Padding(
              padding: const EdgeInsets.fromLTRB(48, 0, 12, 10),
              child: Text(
                'Understood: ${request.summary.join(' · ')}',
                style: muted,
              ),
            ),
        ],
      ),
      TicketField(
        controller: _originCtrl,
        label: 'Starting from (optional)',
        hint: 'e.g. New Delhi, Bengaluru',
        icon: Icons.trip_origin,
        feature: FeatureTint.travel,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          setState(() {});
          _settleTowns();
        },
      ),
    ],
  );

  void _choose(City city) => setState(() {
    _destinationCtrl.text = city.name;
    _cityId = city.id;
    _cityIdFor = city.name;
    _cityAt = city.location;
  });

  /// Photos of places good to go to around the trip's date, and a way to
  /// all the others, until there's a place.
  Widget _placeIdeas() {
    final day = _startDate ?? DateTime.now();
    final cities = ref.watch(allCitiesProvider).value ?? const <City>[];
    final ideas = seasonPicks(
      cities,
      day,
      areas: ref.watch(travelAreasProvider).value ?? TravelAreas.empty,
    ).take(10).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          SectionHeader(
            title: 'Good in ${DateFormat('MMMM').format(day)}',
            actionLabel: 'All places',
            onAction: _pickCity,
            padding: EdgeInsets.zero,
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 168,
            child: ListView.separated(
              // Runs to the edges of the screen, under the page's padding.
              clipBehavior: Clip.none,
              scrollDirection: Axis.horizontal,
              itemCount: ideas.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => PhotoCard(
                title: ideas[i].name,
                subtitle: ideas[i].state,
                photoUrl: photoAtWidth(ideas[i].imageUrl, 500),
                width: 132,
                onTap: () => _choose(ideas[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// What the chosen place looks like, and what to know before going.
  Widget _placePreview(TextTheme text, City place, DateTime? start) {
    final note = ref
        .watch(travelAreasProvider)
        .value
        ?.seasonNote(place.location, start ?? DateTime.now());
    return PhotoHero(
      photoUrl: place.imageUrl,
      credit: place.photoBy,
      topSpace: 56,
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 14),
      topLeft: note == null
          ? null
          : PhotoLabel(note, icon: Icons.warning_amber_rounded, warning: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${place.name}, ${place.state}',
            style: text.titleLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 2),
          Text(
            place.blurb,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(color: Colors.white),
          ),
        ],
      ),
    );
  }

  static IconData _companionIcon(TripCompanion c) => switch (c) {
    TripCompanion.solo => Icons.person_outline_rounded,
    TripCompanion.friends => Icons.groups_outlined,
    TripCompanion.couple => Icons.favorite_outline_rounded,
    TripCompanion.family => Icons.family_restroom_rounded,
  };

  static IconData _budgetIcon(TripBudget b) => switch (b) {
    TripBudget.budget => Icons.backpack_outlined,
    TripBudget.moderate => Icons.hotel_outlined,
    TripBudget.luxury => Icons.diamond_outlined,
  };

  static IconData _paceIcon(TripPace p) => switch (p) {
    TripPace.relaxed => Icons.local_cafe_outlined,
    TripPace.moderate => Icons.directions_walk_rounded,
    TripPace.packed => Icons.bolt_rounded,
  };

  /// 2. The people and the money.
  List<Widget> _whoStep(TextTheme text, TextStyle? muted) => [
    const PlannerIntro(
      title: "Who's going?",
      line: 'This sets the pace of the days, the rooms and the costs.',
    ),
    QuestionCard(
      icon: Icons.groups_outlined,
      feature: FeatureTint.memories,
      title: 'Your group',
      children: [
        ChoiceTiles<TripCompanion>(
          values: TripCompanion.values,
          selected: _companion,
          icon: _companionIcon,
          label: (c) => c.label,
          description: (c) => c.description,
          onSelected: (c) => setState(() => _companion = c),
        ),
        const SizedBox(height: 8),
        ..._peopleRows(muted),
      ],
    ),
    QuestionCard(
      icon: Icons.account_balance_wallet_outlined,
      feature: FeatureTint.explore,
      title: 'Budget',
      line: 'Picks the kind of rooms, food and rides.',
      children: [
        ChoiceTiles<TripBudget>(
          values: TripBudget.values,
          selected: _budget,
          icon: _budgetIcon,
          label: (b) => b.label,
          description: (b) => b.description,
          onSelected: (b) => setState(() => _budget = b),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _budgetCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Your budget per person (₹, optional)',
            hintText: 'e.g. 8000, travel included',
            prefixIcon: Icon(Icons.currency_rupee),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    QuestionCard(
      icon: Icons.restaurant_rounded,
      feature: FeatureTint.safety,
      title: 'Food',
      line: 'Dishes and places to eat are picked for it.',
      children: [
        ChoiceChips<FoodPreference?>(
          values: const [null, ...FoodPreference.values],
          selected: _food,
          label: (f) => f?.label ?? 'Anything',
          onSelected: (f) => setState(() => _food = f),
        ),
      ],
    ),
  ];

  List<Widget> _peopleRows(TextStyle? muted) => [
    CountRow(
      label: 'People',
      value: '$_people',
      fewer: 'Fewer people',
      more: 'More people',
      onMinus: _people > 1
          ? () => setState(() {
              _travellers = _people - 1;
              // Someone has to be a grown-up.
              while (_childAges.length > _people - 1) {
                _childAges.removeLast();
              }
              if (_seniors > _people - _childAges.length) {
                _seniors = _people - _childAges.length;
              }
            })
          : null,
      onPlus: _people < 30
          ? () => setState(() => _travellers = _people + 1)
          : null,
    ),
    CountRow(
      key: const ValueKey('children-count'),
      label: 'Children (under 18)',
      value: '${_childAges.length}',
      fewer: 'Fewer: Children (under 18)',
      more: 'More: Children (under 18)',
      onMinus: _childAges.isEmpty
          ? null
          : () => setState(() => _childAges.removeLast()),
      // At least one grown-up.
      onPlus: _childAges.length < _people - 1
          ? () => setState(() {
              _childAges.add(8);
              if (_seniors > _people - _childAges.length) {
                _seniors = _people - _childAges.length;
              }
            })
          : null,
    ),
    if (_childAges.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < _childAges.length; i++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Child ${i + 1}: ', style: muted),
                  DropdownButton<int>(
                    key: ValueKey('child-age-$i'),
                    value: _childAges[i],
                    items: [
                      for (var a = 0; a < 18; a++)
                        DropdownMenuItem(
                          value: a,
                          child: Text(
                            a == 0 ? 'under 1' : '$a yr${a == 1 ? '' : 's'}',
                          ),
                        ),
                    ],
                    onChanged: (a) {
                      if (a == null) return;
                      setState(() {
                        _childAges[i] = a;
                        _easyIfNeeded();
                      });
                    },
                  ),
                ],
              ),
          ],
        ),
      ),
    CountRow(
      key: const ValueKey('seniors-count'),
      label: '60 or older',
      value: '$_seniors',
      fewer: 'Fewer: 60 or older',
      more: 'More: 60 or older',
      onMinus: _seniors > 0 ? () => setState(() => _seniors--) : null,
      onPlus: _seniors < _people - _childAges.length
          ? () => setState(() {
              _seniors++;
              _easyIfNeeded();
            })
          : null,
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Easy pace for elders or small kids'),
      subtitle: Text('Fewer stops a day, short walks', style: muted),
      value: _eldersOrKids,
      onChanged: (on) => setState(() => _eldersOrKids = on),
    ),
  ];

  /// 3. When they can leave, when they must be back, and what that takes in
  /// nights and office leaves.
  List<Widget> _timeStep(TextTheme text, TextStyle? muted) => [
    const PlannerIntro(
      title: 'Time and leaves',
      line: 'Fits the trip around your office. Skip it if any time is fine.',
    ),
    QuestionCard(
      icon: Icons.logout_rounded,
      feature: FeatureTint.travel,
      title: 'When can you leave home?',
      children: [
        TimeChoices(
          key: const ValueKey('leave-after'),
          value: _leaveAfter,
          options: const [
            (null, 'Any time'),
            (6 * 60, 'Not before 6 AM'),
            (18 * 60, 'After office, 6 PM'),
            (20 * 60, 'After 8 PM'),
          ],
          text: (m) => 'After ${leaveAfterText(m)}',
          onPick: () => _pickTime(
            help: 'I can leave home after',
            initial: _leaveAfter ?? 18 * 60,
          ),
          onChanged: (m) => setState(() => _leaveAfter = m),
        ),
      ],
    ),
    QuestionCard(
      icon: Icons.home_outlined,
      feature: FeatureTint.plan,
      title: 'When must you be home?',
      children: [
        TimeChoices(
          key: const ValueKey('home-by'),
          value: _homeBy,
          options: const [
            (null, 'Any time'),
            (22 * 60, 'Last day, by 10 PM'),
            (1440 + 8 * 60, 'Next morning, by 8 AM'),
          ],
          text: (m) => 'By ${homeByText(m)}',
          onPick: () async {
            final m = await _pickTime(
              help: 'Home by (before noon means the next morning)',
              initial: (_homeBy ?? 21 * 60) % 1440,
            );
            return m == null ? null : (m < 12 * 60 ? m + 1440 : m);
          },
          onChanged: (m) => setState(() => _homeBy = m),
        ),
      ],
    ),
    SoftCard(
      radius: AppRadius.lg,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Going in our own car'),
        subtitle: Text('Plan by road, no bus or train', style: muted),
        value: _ownCar,
        onChanged: (on) => setState(() => _ownCar = on),
      ),
    ),
    QuestionCard(
      icon: Icons.schedule_rounded,
      feature: FeatureTint.time,
      title: 'What that takes',
      children: [
        ..._timelineLines(text, muted),
        const SizedBox(height: 8),
        // Which days to take off, which bus after office, back in time.
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton.tertiary(
            key: const ValueKey('plan-around-leaves'),
            icon: Icons.work_history_outlined,
            label: 'Plan around office and leaves',
            onPressed: () => context.push(
              Uri(
                path: '/leave-planner',
                queryParameters: {
                  if (_destinationCtrl.text.trim().isNotEmpty)
                    'to': _destinationCtrl.text.trim(),
                  if (_originCtrl.text.trim().isNotEmpty)
                    'from': _originCtrl.text.trim(),
                },
              ).toString(),
            ),
          ),
        ),
      ],
    ),
  ];

  /// 4. Places they must see, and how they like to travel.
  List<Widget> _likesStep(TextTheme text, TextStyle? muted) {
    final suggested = _suggestedPlaces();
    return [
      const PlannerIntro(
        title: 'What do you like?',
        line: 'Tabi fills the days with places like these.',
      ),
      QuestionCard(
        icon: Icons.push_pin_outlined,
        feature: FeatureTint.explore,
        title: 'Places you must see',
        line: 'These go in first. If one can\'t fit, the plan says why.',
        children: [
          TextField(
            key: const ValueKey('must-visit'),
            controller: _mustCtrl,
            textInputAction: TextInputAction.done,
            onSubmitted: _addMustVisit,
            decoration: InputDecoration(
              hintText: 'Type a place and add it',
              suffixIcon: IconButton(
                icon: const Icon(Icons.add_rounded),
                tooltip: 'Add place',
                onPressed: () => _addMustVisit(_mustCtrl.text),
              ),
            ),
          ),
          if (_mustVisit.isNotEmpty || suggested.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in _mustVisit)
                  InputChip(
                    label: Text(name),
                    selected: true,
                    onDeleted: () => setState(() => _mustVisit.remove(name)),
                    deleteButtonTooltipMessage: 'Remove $name',
                  ),
                for (final name in suggested)
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 18),
                    label: Text(name),
                    onPressed: () => _addMustVisit(name),
                  ),
              ],
            ),
          ],
        ],
      ),
      QuestionCard(
        icon: Icons.interests_outlined,
        feature: FeatureTint.memories,
        title: 'Interests',
        line: 'Pick as many as you like.',
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final interest in _availableInterests)
                FilterChip(
                  label: Text(interest),
                  selected: _selectedInterests.contains(interest),
                  onSelected: (on) => setState(() {
                    if (on) {
                      _selectedInterests.add(interest);
                    } else {
                      _selectedInterests.remove(interest);
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
      QuestionCard(
        icon: Icons.speed_rounded,
        feature: FeatureTint.travel,
        title: 'Pace',
        children: [
          ChoiceTiles<TripPace>(
            values: TripPace.values,
            selected: _pace,
            icon: _paceIcon,
            label: (p) => p.label,
            description: (p) => p.description,
            onSelected: (p) => setState(() => _pace = p),
          ),
        ],
      ),
      QuestionCard(
        icon: Icons.hiking_rounded,
        feature: FeatureTint.map,
        title: 'Walking',
        children: [
          ChoiceChips<WalkingLevel>(
            values: WalkingLevel.values,
            selected: _walking,
            label: (w) => w.label,
            description: (w) => w.description,
            onSelected: (w) => setState(() => _walking = w),
          ),
        ],
      ),
      QuestionCard(
        icon: Icons.translate_rounded,
        feature: FeatureTint.passport,
        title: 'Plan language',
        children: [
          ChoiceChips<String>(
            values: const ['en', 'hinglish', 'hi'],
            selected: _language,
            label: (l) => switch (l) {
              'hi' => 'हिंदी (Hindi)',
              'hinglish' => 'Hinglish',
              _ => 'English',
            },
            onSelected: (l) => setState(() => _language = l),
          ),
        ],
      ),
      QuestionCard(
        icon: Icons.checklist_rounded,
        title: 'Your choices',
        children: [Text(_tailorSummary, style: text.bodyMedium)],
      ),
    ];
  }

  void _addMustVisit(String raw) {
    final name = raw.trim();
    if (name.isEmpty) return;
    setState(() {
      if (!_mustVisit.any((m) => samePlaceName(m, name))) _mustVisit.add(name);
      _mustCtrl.clear();
    });
  }

  /// The best-known checked places near the destination, to add in a tap.
  List<String> _suggestedPlaces() {
    final to = _destinationCtrl.text.trim();
    if (to.isEmpty) return const [];
    final at =
        (_cityIdMatching(to) == null ? null : _cityAt) ??
        ref.watch(transitIndexProvider).value?.matchStop(to)?.location ??
        ref.watch(routeModesCatalogProvider).value?.find(to)?.location;
    final places = ref.watch(placeCatalogProvider).value;
    if (at == null || places == null) return const [];
    final near = [...places.near(at, km: 40)]
      ..sort((a, b) => a.priority.compareTo(b.priority));
    return [
      for (final p in near)
        if (!_mustVisit.any((m) => samePlaceName(m, p.name))) p.name,
    ].take(8).toList();
  }

  Future<int?> _pickTime({required String help, required int initial}) async {
    final picked = await showTimePicker(
      context: context,
      helpText: help,
      initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    );
    return picked == null ? null : picked.hour * 60 + picked.minute;
  }

  /// Leaving, arriving, nights and office leaves, from the timetables; or
  /// what's missing to work them out.
  List<Widget> _timelineLines(TextTheme text, TextStyle? muted) {
    final to = _destinationCtrl.text.trim();
    final start = _startDate;
    if (_ownCar) {
      return [Text('In your own car you leave when you like.', style: muted)];
    }
    if (to.isEmpty || start == null || _originCtrl.text.trim().isEmpty) {
      return [
        Text(
          'Add where you go, where you start from and the first day to see '
          'when to leave, the nights and the office leaves.',
          style: muted,
        ),
      ];
    }
    final index = ref.watch(transitIndexProvider).value;
    final routes = ref.watch(routeModesCatalogProvider).value;
    if (index == null || routes == null) return const [];
    final input = _inputFor(to);
    final transit = TripPlannerService.transitFor(
      index,
      input,
      null,
      routes: routes,
    );
    final line = timelineFor(
      there: journeyThere(transit),
      back: transit.back?.toTripLegs() ?? const <TripLeg>[],
      start: start,
      days: _daysCount,
      week: ref.watch(workWeekProvider).value ?? const WorkWeek(),
      leaveAfter: input.rideAfter,
      homeBy: input.rideHomeBy,
    );
    // Starting in another city: these are the hours of the journey together.
    final away = meetsAway(input.starters, input.meetPlace)
        ? input.travelingFrom
        : null;
    if (line == null) {
      return [
        Text(
          'The app has no timetable for this journey, so it can\'t work out '
          'the hours. After planning, the trip shows the nearest stands and '
          'stations, with live times.',
          style: muted,
        ),
      ];
    }
    return [
      Column(
        key: const ValueKey('trip-timeline'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            // The ride's own time alone would read as when to leave home.
            away == null
                ? 'Leave home by ${dayTime(line.leavesHome)}: the first ride goes '
                      'at ${formatClock(line.leaves.hour * 60 + line.leaves.minute)}.'
                : 'Be in $away by ${dayTime(line.leavesHome)}: the first ride '
                      'together goes at '
                      '${formatClock(line.leaves.hour * 60 + line.leaves.minute)}. '
                      'Your own way to $away is extra.',
            style: text.bodyMedium,
          ),
          Text(
            'Get there ${dayTime(line.reaches)}.',
            style: text.bodyMedium,
          ),
          Text(
            'Start back ${dayTime(line.startsBack)}, '
            '${away == null ? 'home' : 'in $away'} ${dayTime(line.home)}.',
            style: text.bodyMedium,
          ),
          Text(line.nightsText(_daysCount), style: text.bodyMedium),
          Text(line.leavesText, style: text.bodyMedium),
          for (final problem in line.problems)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: StatusBanner(
                kind: StatusKind.warning,
                title: 'Doesn\'t fit your times',
                message: problem,
              ),
            ),
        ],
      ),
    ];
  }
}

/// The catalog city to plan around: [cityId] only while the destination
/// [text] still matches the name it was picked for ([pickedFor]), ignoring
/// case and surrounding spaces. Typing a different destination drops it, so
/// the plan isn't grounded on the old city.
String? cityIdForDestination({
  required String? cityId,
  required String? pickedFor,
  required String text,
}) {
  if (cityId == null || pickedFor == null) return null;
  return pickedFor.trim().toLowerCase() == text.trim().toLowerCase()
      ? cityId
      : null;
}

/// Opens a newly planned trip on top of the planner form.
void showGeneratedTrip(BuildContext context, String tripId) =>
    context.push('/trips/$tripId');
