import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/ui/friendly_error.dart';
import '../../explore/presentation/widgets/city_picker_modal.dart';
import '../../places/data/place_catalog_repository.dart';
import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../data/leave_rides.dart' show workWeekProvider;
import '../data/saved_trips_repository.dart';
import '../data/trip_planner_service.dart';
import '../domain/leave_planner.dart' show WorkWeek, dayTime;
import '../domain/must_visit.dart' show samePlaceName;
import '../domain/planner_input.dart';
import '../domain/trip_leg.dart' show TripLeg, formatClock;
import '../domain/trip_request_parser.dart';
import '../domain/trip_timing.dart';
import '../../preferences/application/preferences_service.dart';
import '../../preferences/domain/preference_mapping.dart';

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

  void _onDestinationChanged() => setState(() {});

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
    _destinationCtrl.removeListener(_onDestinationChanged);
    _destinationCtrl.dispose();
    _originCtrl.dispose();
    _budgetCtrl.dispose();
    _mustCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCity() async {
    final city = await showCityPickerModal(context, ref);
    if (city != null) {
      setState(() {
        _destinationCtrl.text = city.name;
        _cityId = city.id;
        _cityIdFor = city.name;
        _cityAt = city.location;
      });
    }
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
  PlannerInput _inputFor(String dest) => PlannerInput(
    destination: dest,
    cityId: _cityIdMatching(dest),
    daysCount: _daysCount,
    companion: _companion,
    pace: _pace,
    budget: _budget,
    interests: _selectedInterests.toList(),
    travelingFrom: _originCtrl.text.trim().isEmpty
        ? null
        : _originCtrl.text.trim(),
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
            ? _PlanningProgress(
                destination: destination,
                onCancel: _cancelGeneration,
              )
            : _buildForm(context),
        bottomNavigationBar: _isGenerating
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: AppButton(
                    label: 'Plan my trip',
                    icon: Icons.auto_awesome,
                    expand: true,
                    onPressed: destination.isEmpty ? null : _generateItinerary,
                  ),
                ),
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
          child: _StepBar(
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
              if (_step < _steps.length - 1) ...[
                const SizedBox(height: 20),
                AppButton.secondary(
                  key: const ValueKey('planner-next'),
                  label: 'Next: ${_nextLabels[_step]}',
                  icon: Icons.arrow_forward_rounded,
                  onPressed: () => setState(() => _step++),
                ),
              ],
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
    return [
      const _Label('Where to?'),
      TextField(
        controller: _destinationCtrl,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          hintText: 'A city or place in India',
          prefixIcon: const Icon(Icons.location_on_outlined),
          suffixIcon: _destinationCtrl.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Clear',
                  onPressed: () {
                    _destinationCtrl.clear();
                    _cityId = null;
                    _cityIdFor = null;
                  },
                ),
        ),
      ),
      if (_request case final request?)
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 4),
          child: Text(
            'Understood: ${request.summary.join(' · ')}',
            style: muted,
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: AppButton.tertiary(
          label: 'Choose from popular cities',
          icon: Icons.travel_explore,
          onPressed: _pickCity,
        ),
      ),
      const SizedBox(height: 12),
      const _Label('Starting from (optional)'),
      TextField(
        controller: _originCtrl,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          hintText: 'e.g. New Delhi, Bengaluru',
          prefixIcon: Icon(Icons.trip_origin),
        ),
      ),
      const SizedBox(height: 16),
      const _Label('How many days?'),
      Row(
        children: [
          AppIconButton(
            icon: Icons.remove_circle_outline,
            tooltip: 'Fewer days',
            onPressed: _daysCount > 1
                ? () => setState(() => _daysCount--)
                : null,
          ),
          SizedBox(
            width: 80,
            child: Text(
              '$_daysCount ${_daysCount == 1 ? 'day' : 'days'}',
              textAlign: TextAlign.center,
              style: text.titleMedium,
            ),
          ),
          AppIconButton(
            icon: Icons.add_circle_outline,
            tooltip: 'More days',
            onPressed: _daysCount < maxTripDays
                ? () => setState(() => _daysCount++)
                : null,
          ),
        ],
      ),
      Text(
        _daysCount == 1
            ? 'A day out, no night to stay.'
            : '${_daysCount - 1} ${_daysCount == 2 ? 'night' : 'nights'} to '
                  'stay. Nights on the road are extra.',
        style: muted,
      ),
      const SizedBox(height: 16),
      const _Label('When? (optional)'),
      Row(
        children: [
          Expanded(
            child: AppButton.secondary(
              icon: Icons.event_outlined,
              label: _startDate == null
                  ? 'Pick a start date'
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
      const SizedBox(height: 4),
      Text('Dates add a weather forecast and a packing list.', style: muted),
    ];
  }

  /// 2. The people and the money.
  List<Widget> _whoStep(TextTheme text, TextStyle? muted) => [
    const _Label("Who's going?"),
    _Choices<TripCompanion>(
      values: TripCompanion.values,
      selected: _companion,
      label: (c) => c.label,
      description: (c) => c.description,
      onSelected: (c) => setState(() => _companion = c),
    ),
    const SizedBox(height: 16),
    Row(
      children: [
        Expanded(child: Text('People', style: text.bodyLarge)),
        AppIconButton(
          icon: Icons.remove_circle_outline,
          tooltip: 'Fewer people',
          onPressed: _people > 1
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
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$_people',
            textAlign: TextAlign.center,
            style: text.titleMedium,
          ),
        ),
        AppIconButton(
          icon: Icons.add_circle_outline,
          tooltip: 'More people',
          onPressed: _people < 30
              ? () => setState(() => _travellers = _people + 1)
              : null,
        ),
      ],
    ),
    _CountRow(
      key: const ValueKey('children-count'),
      label: 'Children (under 18)',
      count: _childAges.length,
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
    _CountRow(
      key: const ValueKey('seniors-count'),
      label: '60 or older',
      count: _seniors,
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
    const SizedBox(height: 8),
    const SizedBox(height: 8),
    const _Label('Budget'),
    _Choices<TripBudget>(
      values: TripBudget.values,
      selected: _budget,
      label: (b) => b.label,
      description: (b) => b.description,
      onSelected: (b) => setState(() => _budget = b),
    ),
    const SizedBox(height: 12),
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
    const SizedBox(height: 16),
    const _Label('Food'),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: const Text('Anything'),
          selected: _food == null,
          onSelected: (_) => setState(() => _food = null),
        ),
        for (final f in FoodPreference.values)
          ChoiceChip(
            label: Text(f.label),
            selected: _food == f,
            onSelected: (_) => setState(() => _food = f),
          ),
      ],
    ),
    const SizedBox(height: 8),
  ];

  /// 3. When they can leave, when they must be back, and what that takes in
  /// nights and office leaves.
  List<Widget> _timeStep(TextTheme text, TextStyle? muted) => [
    const _Label('When can you leave home?'),
    _TimeChoices(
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
    const SizedBox(height: 16),
    const _Label('When must you be home?'),
    _TimeChoices(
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
    const SizedBox(height: 16),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Going in our own car'),
      subtitle: Text('Plan by road, no bus or train', style: muted),
      value: _ownCar,
      onChanged: (on) => setState(() => _ownCar = on),
    ),
    const SizedBox(height: 16),
    const _Label('What that takes'),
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
  ];

  /// 4. Places they must see, and how they like to travel.
  List<Widget> _likesStep(TextTheme text, TextStyle? muted) {
    final suggested = _suggestedPlaces();
    return [
      const _Label('Places you must see'),
      TextField(
        key: const ValueKey('must-visit'),
        controller: _mustCtrl,
        textInputAction: TextInputAction.done,
        onSubmitted: _addMustVisit,
        decoration: InputDecoration(
          hintText: 'Type a place and add it',
          prefixIcon: const Icon(Icons.push_pin_outlined),
          suffixIcon: IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Add place',
            onPressed: () => _addMustVisit(_mustCtrl.text),
          ),
        ),
      ),
      const SizedBox(height: 8),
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
      const SizedBox(height: 4),
      Text(
        'These go in first. If one can\'t fit, the plan says why.',
        style: muted,
      ),
      const SizedBox(height: 16),
      const _Label('Interests'),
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
      const SizedBox(height: 16),
      const _Label('Pace'),
      _Choices<TripPace>(
        values: TripPace.values,
        selected: _pace,
        label: (p) => p.label,
        description: (p) => p.description,
        onSelected: (p) => setState(() => _pace = p),
      ),
      const SizedBox(height: 16),
      const _Label('Walking'),
      _Choices<WalkingLevel>(
        values: WalkingLevel.values,
        selected: _walking,
        label: (w) => w.label,
        description: (w) => w.description,
        onSelected: (w) => setState(() => _walking = w),
      ),
      const SizedBox(height: 16),
      const _Label('Plan language'),
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('English'),
            selected: _language == 'en',
            onSelected: (_) => setState(() => _language = 'en'),
          ),
          ChoiceChip(
            label: const Text('Hinglish'),
            selected: _language == 'hinglish',
            onSelected: (_) => setState(() => _language = 'hinglish'),
          ),
          ChoiceChip(
            label: const Text('हिंदी (Hindi)'),
            selected: _language == 'hi',
            onSelected: (_) => setState(() => _language = 'hi'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      const _Label('Your choices'),
      Text(_tailorSummary, style: muted),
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
    final transit = TripPlannerService.transitFor(
      index,
      _inputFor(to),
      null,
      routes: routes,
    );
    final line = timelineFor(
      there: journeyThere(transit),
      back: transit.back?.toTripLegs() ?? const <TripLeg>[],
      start: start,
      days: _daysCount,
      week: ref.watch(workWeekProvider).value ?? const WorkWeek(),
      leaveAfter: _leaveAfter,
      homeBy: _homeBy,
    );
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
            'Leave home by ${dayTime(line.leavesHome)}: the first ride goes '
            'at ${formatClock(line.leaves.hour * 60 + line.leaves.minute)}.',
            style: text.bodyMedium,
          ),
          Text(
            'Get there ${dayTime(line.reaches)}.',
            style: text.bodyMedium,
          ),
          Text(
            'Start back ${dayTime(line.startsBack)}, home ${dayTime(line.home)}.',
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

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

/// Single choice as chips, with the selected option's one-line description
/// underneath, so every group explains itself the same way.
class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.values,
    required this.selected,
    required this.label,
    required this.description,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final String Function(T) description;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(label(v)),
                selected: v == selected,
                onSelected: (_) => onSelected(v),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          description(selected),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppColors.of(context).textSecondary),
        ),
      ],
    );
  }
}

/// Full-screen progress while the plan is made (it can take a minute or
/// two): what's happening now, and Cancel.
class _PlanningProgress extends StatefulWidget {
  const _PlanningProgress({required this.destination, required this.onCancel});

  final String destination;
  final VoidCallback onCancel;

  @override
  State<_PlanningProgress> createState() => _PlanningProgressState();
}

class _PlanningProgressState extends State<_PlanningProgress> {
  static const _stepEvery = Duration(seconds: 6);
  late final Timer _timer;
  int _step = 0;

  List<String> get _steps => [
    'Finding the best places in ${widget.destination}…',
    'Checking opening hours…',
    'Working out routes between stops…',
    'Adding places to eat…',
    'Almost there…',
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_stepEvery, (_) {
      if (_step < _steps.length - 1) setState(() => _step++);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox.square(
              dimension: 48,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 24),
            Text(
              'Planning ${widget.destination}',
              textAlign: TextAlign.center,
              style: text.headlineSmall,
            ),
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: AnimatedSwitcher(
                duration: AppMotion.base,
                child: Text(
                  _steps[_step],
                  key: ValueKey(_step),
                  textAlign: TextAlign.center,
                  style: text.bodyLarge?.copyWith(color: colors.textSecondary),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This can take a minute or two.',
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 32),
            AppButton.secondary(label: 'Cancel', onPressed: widget.onCancel),
          ],
        ),
      ),
    );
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

/// The four steps, each a tap away.
class _StepBar extends StatelessWidget {
  const _StepBar({
    required this.steps,
    required this.current,
    required this.onTap,
  });

  final List<String> steps;
  final int current;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    return Row(
      children: [
        for (final (i, name) in steps.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == current,
              label: 'Step ${i + 1} of ${steps.length}: $name',
              excludeSemantics: true,
              child: InkWell(
                key: ValueKey('step-$i'),
                onTap: () => onTap(i),
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${i + 1}. $name',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelLarge?.copyWith(
                          color: i == current
                              ? scheme.primary
                              : colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: i <= current
                              ? scheme.primary
                              : scheme.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A few usual times as chips, and "Other time" for any other.
class _TimeChoices extends StatelessWidget {
  const _TimeChoices({
    super.key,
    required this.value,
    required this.options,
    required this.text,
    required this.onPick,
    required this.onChanged,
  });

  final int? value;
  final List<(int?, String)> options;
  final String Function(int minutes) text;
  final Future<int?> Function() onPick;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final own = value != null && !options.any((o) => o.$1 == value);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (minutes, label) in options)
          ChoiceChip(
            label: Text(label),
            selected: value == minutes,
            onSelected: (_) => onChanged(minutes),
          ),
        ChoiceChip(
          label: Text(own ? text(value!) : 'Other time'),
          selected: own,
          onSelected: (_) async {
            final picked = await onPick();
            if (picked != null) onChanged(picked);
          },
        ),
      ],
    );
  }
}

/// "Children  − 2 +": a small counter.
class _CountRow extends StatelessWidget {
  const _CountRow({
    super.key,
    required this.label,
    required this.count,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final int count;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(child: Text(label, style: text.bodyLarge)),
        AppIconButton(
          icon: Icons.remove_circle_outline,
          tooltip: 'Fewer: $label',
          onPressed: onMinus,
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$count',
            textAlign: TextAlign.center,
            style: text.titleMedium,
          ),
        ),
        AppIconButton(
          icon: Icons.add_circle_outline,
          tooltip: 'More: $label',
          onPressed: onPlus,
        ),
      ],
    );
  }
}
