import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/folding.dart';
import '../../../core/theme/segments.dart';
import '../../home/app_features.dart';
import '../../transit/data/place_lookup.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../transit/domain/route_modes.dart'
    show TransportMode, formatClock12;
import '../../transit/domain/ways_there.dart';
import '../data/leave_rides.dart';
import '../domain/leave_planner.dart';
import '../domain/planner_input.dart';
import '../domain/trip_leg.dart' show formatClock;
import 'planner_widgets.dart';

/// "When can I go?": the trip around office days. Pick the days off you'd
/// use and the most leaves you can take; see each way to do it (which bus
/// after office, when you get there, when you're home before office),
/// with nights, cost, tiredness and a score, and the three best picks.
class LeavePlannerScreen extends ConsumerStatefulWidget {
  const LeavePlannerScreen({
    super.key,
    this.initialFrom,
    this.initialTo,
    this.now,
  });

  final String? initialFrom;
  final String? initialTo;

  /// For tests; the time it is otherwise.
  final DateTime? now;

  @override
  ConsumerState<LeavePlannerScreen> createState() => _LeavePlannerScreenState();
}

const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Any Friday, to ask the week when office ends on Fridays.
final _aFriday = DateTime(2026, 1, 2);
const _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _date(DateTime d) =>
    '${_weekdayNames[d.weekday - 1]} ${d.day} ${_monthNames[d.month - 1]}';

String _rupees(int n) {
  final s = n.toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}

/// "6:30 PM", for a minute of the day.
String _clock(int minute) => formatClock12(formatClock(minute));

String _hours(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

String _modeWord(TransportMode mode) => switch (mode) {
  TransportMode.train => 'train',
  TransportMode.flight => 'flight',
  TransportMode.taxi => 'taxi',
  TransportMode.jeep => 'shared jeep',
  _ => 'bus',
};

class _LeavePlannerScreenState extends ConsumerState<LeavePlannerScreen> {
  late final _from = TextEditingController(text: widget.initialFrom ?? '');
  late final _to = TextEditingController(text: widget.initialTo ?? '');

  /// The weekend or holiday they chose; the next one until then.
  DateTime? _chosenDay;

  /// When the options were asked for: what left before that is gone.
  late DateTime _asked = _now;
  int _maxLeaves = 2;
  int _travellers = 1;
  TripBudget _budget = TripBudget.budget;
  LeaveChoice _choice = LeaveChoice.recommend;
  DateTime? _reachBy;
  bool _show = false;

  DateTime get _now => widget.now ?? DateTime.now();

  DateTime get _around =>
      _chosenDay ??
      nextTimeOff(ref.read(workWeekProvider).value ?? const WorkWeek(), _now);

  @override
  void initState() {
    super.initState();
    _show = _from.text.trim().isNotEmpty && _to.text.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _pickWeekend() async {
    final now = _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _around.isBefore(now) ? now : _around,
      firstDate: dateOnly(now),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Which weekend or holiday?',
    );
    if (picked != null) setState(() => _chosenDay = picked);
  }

  Future<void> _pickReachBy() async {
    final now = _now;
    final day = await showDatePicker(
      context: context,
      initialDate: _reachBy ?? _around.add(const Duration(days: 1)),
      firstDate: dateOnly(now),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Reach by which day?',
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _reachBy?.hour ?? 10, minute: 0),
      helpText: 'Reach before',
    );
    if (time == null) return;
    setState(
      () => _reachBy = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final week = ref.watch(workWeekProvider).value ?? const WorkWeek();
    final from = _from.text.trim();
    final to = _to.text.trim();
    final ready = _show && from.isNotEmpty && to.isNotEmpty;
    final block = offBlock(week, _around);
    final people = '$_travellers ${_travellers == 1 ? 'person' : 'people'}';
    final reachBy = _reachBy;

    return Scaffold(
      appBar: AppBar(title: Text(whenToGoFeature.name)),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          const PlannerIntro(
            title: 'A trip around office',
            line:
                'Which days to take off, which bus or train to catch after '
                'work, and when you are home again.',
          ),
          QuestionCard(
            title: 'Where to?',
            icon: Icons.place_outlined,
            children: [
              TextField(
                key: const ValueKey('leave-from'),
                controller: _from,
                decoration: const InputDecoration(
                  labelText: 'From',
                  prefixIcon: Icon(Icons.trip_origin_rounded),
                ),
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() => _show = false),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('leave-to'),
                controller: _to,
                decoration: const InputDecoration(
                  labelText: 'To',
                  prefixIcon: Icon(Icons.flag_outlined),
                ),
                onChanged: (_) => setState(() => _show = false),
              ),
            ],
          ),
          QuestionCard(
            title: 'Which days off?',
            icon: Icons.event_outlined,
            feature: FeatureTint.time,
            line:
                '${_date(block.start)}'
                '${block.end == block.start ? '' : ' – ${_date(block.end)}'}',
            children: [
              AppButton.secondary(
                icon: Icons.edit_calendar_outlined,
                label: 'Another weekend or holiday',
                onPressed: _pickWeekend,
              ),
              const SizedBox(height: 8),
              CountRow(
                label: 'Office leaves, at most',
                value: '$_maxLeaves',
                fewer: 'Fewer leaves',
                more: 'More leaves',
                onMinus: _maxLeaves > 0
                    ? () => setState(() => _maxLeaves--)
                    : null,
                onPlus: _maxLeaves < 6
                    ? () => setState(() => _maxLeaves++)
                    : null,
              ),
              const SizedBox(height: 8),
              ChoiceChips<LeaveChoice>(
                values: const [
                  LeaveChoice.recommend,
                  LeaveChoice.weekendOnly,
                  LeaveChoice.dayBefore,
                  LeaveChoice.dayAfter,
                  LeaveChoice.both,
                  LeaveChoice.more,
                ],
                selected: _choice,
                label: (c) => c.label,
                description: (c) => c.description,
                onSelected: (c) => setState(() => _choice = c),
              ),
            ],
          ),
          FoldingCard(
            key: const ValueKey('leave-people'),
            icon: Icons.group_outlined,
            feature: FeatureTint.travel,
            title: 'People, money, arrival',
            line:
                '$people · ${_budget.label} · '
                '${reachBy == null ? 'any arrival time' : 'there by ${dayTime(reachBy)}'}',
            children: [
              CountRow(
                label: 'People',
                value: '$_travellers',
                fewer: 'Fewer people',
                more: 'More people',
                onMinus: _travellers > 1
                    ? () => setState(() => _travellers--)
                    : null,
                onPlus: _travellers < 20
                    ? () => setState(() => _travellers++)
                    : null,
              ),
              const SizedBox(height: 12),
              AppSegments<TripBudget>(
                segments: [
                  for (final b in TripBudget.values)
                    (value: b, label: b.label, icon: null),
                ],
                selected: _budget,
                onSelected: (b) => setState(() => _budget = b),
              ),
              const SizedBox(height: 6),
              MutedText(_budget.description),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AppButton.secondary(
                      icon: Icons.schedule_rounded,
                      label: reachBy == null
                          ? 'I must be there by…'
                          : 'There by ${dayTime(reachBy)}',
                      onPressed: _pickReachBy,
                    ),
                  ),
                  if (reachBy != null)
                    AppIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Any arrival time',
                      onPressed: () => setState(() => _reachBy = null),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          _WorkWeekTile(week: week),
          const SizedBox(height: 18),
          AppButton(
            key: const ValueKey('leave-show'),
            label: 'Show my options',
            icon: Icons.search_rounded,
            expand: true,
            onPressed: from.isEmpty || to.isEmpty
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    setState(() {
                      _asked = _now;
                      _show = true;
                    });
                  },
          ),
          if (ready)
            _Results(
              query: (
                from: from,
                to: to,
                around: _around,
                maxLeaves: _maxLeaves,
                budget: _budget,
                travellers: _travellers,
                budgetPerPersonInr: null,
                reachBy: _reachBy,
                now: _asked,
                week: week,
              ),
              choice: _choice,
            ),
        ],
      ),
    );
  }
}

/// Weekly offs, office hours and time to the bus stand, kept for next time.
class _WorkWeekTile extends ConsumerWidget {
  const _WorkWeekTile({required this.week});
  final WorkWeek week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(workWeekProvider.notifier);
    final offs = [
      for (var d = 1; d <= 7; d++)
        if (week.offDays.contains(d)) _weekdayNames[d - 1],
    ].join(', ');

    final today = dateOnly(DateTime.now());
    // Past holidays don't matter any more; they stay saved but aren't shown.
    final upcoming = [
      for (final h in week.holidays)
        if (!h.isBefore(today)) h,
    ]..sort();

    Future<void> addHoliday() async {
      final picked = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: today.add(const Duration(days: 730)),
        helpText: 'A day you have off (festival, office holiday)',
      );
      if (picked == null) return;
      await notifier.save(
        week.copyWith(holidays: {...week.holidays, dateOnly(picked)}),
      );
    }

    Future<int?> pickTime(int minute) async {
      final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
      );
      return t == null ? null : t.hour * 60 + t.minute;
    }

    final friday = week.fridayEnd;
    return FoldingCard(
      key: const ValueKey('work-week'),
      icon: Icons.work_outline_rounded,
      feature: FeatureTint.plan,
      title: 'My work week',
      line:
          'Off $offs · office ${_clock(week.officeStart)} to '
          '${_clock(week.officeEnd)}'
          '${friday == null ? '' : ' (Fri ${_clock(friday)})'}'
          '${upcoming.isEmpty ? '' : ' · ${upcoming.length} holiday${upcoming.length == 1 ? '' : 's'} added'}',
      children: [
        Text('Weekly offs', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(
                label: Text(_weekdayNames[d - 1]),
                selected: week.offDays.contains(d),
                onSelected: (on) => notifier.save(
                  week.copyWith(
                    offDays: on
                        ? {...week.offDays, d}
                        : ({...week.offDays}..remove(d)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _TimeRow(
          label: 'Office starts',
          minute: week.officeStart,
          onTap: () async {
            final m = await pickTime(week.officeStart);
            if (m != null) await notifier.save(week.copyWith(officeStart: m));
          },
        ),
        _TimeRow(
          label: 'Office ends',
          minute: week.officeEnd,
          onTap: () async {
            final m = await pickTime(week.officeEnd);
            if (m != null) await notifier.save(week.copyWith(officeEnd: m));
          },
        ),
        // Many offices let people go early on a Friday: a Friday-evening
        // bus then needs no leave.
        _TimeRow(
          key: const ValueKey('friday-end'),
          label: 'Friday ends',
          line: friday == null ? 'Same as other days' : null,
          minute: week.officeEndOn(_aFriday),
          onTap: () async {
            final m = await pickTime(week.officeEndOn(_aFriday));
            if (m != null) await notifier.save(week.copyWith(fridayEnd: m));
          },
          onClear: friday == null
              ? null
              : () => notifier.save(week.copyWith(clearFridayEnd: true)),
        ),
        CountRow(
          label: 'Time to the bus stand or station',
          line: 'From office or home',
          value: '${week.toStationMinutes} min',
          valueWidth: 64,
          fewer: 'Less time to the bus stand',
          more: 'More time to the bus stand',
          onMinus: week.toStationMinutes > 15
              ? () => notifier.save(
                  week.copyWith(toStationMinutes: week.toStationMinutes - 15),
                )
              : null,
          onPlus: week.toStationMinutes < 180
              ? () => notifier.save(
                  week.copyWith(toStationMinutes: week.toStationMinutes + 15),
                )
              : null,
        ),
        const SizedBox(height: 12),
        Text('Holidays', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        const MutedText(
          '26 Jan, 15 Aug and 2 Oct count already. Add festivals and your '
          "office's holidays: one next to a weekend makes a longer trip "
          'without leave.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final h in upcoming)
              InputChip(
                label: Text(DateFormat('EEE d MMM yyyy').format(h)),
                onDeleted: () => notifier.save(
                  week.copyWith(holidays: {...week.holidays}..remove(h)),
                ),
                deleteButtonTooltipMessage: 'Remove this holiday',
              ),
            ActionChip(
              key: const ValueKey('add-holiday'),
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add a holiday'),
              onPressed: addHoliday,
            ),
          ],
        ),
      ],
    );
  }
}

/// "Office ends  6:00 PM": tap to change the time.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    super.key,
    required this.label,
    required this.minute,
    required this.onTap,
    this.line,
    this.onClear,
  });

  final String label;
  final String? line;
  final int minute;
  final VoidCallback onTap;

  /// Back to the usual time.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.card,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: text.bodyLarge),
                  if (line != null) MutedText(line!, small: true),
                ],
              ),
            ),
            Text(
              _clock(minute),
              style: text.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            if (onClear != null)
              AppIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Same as other days',
                onPressed: onClear,
              ),
          ],
        ),
      ),
    );
  }
}

class _Results extends ConsumerStatefulWidget {
  const _Results({required this.query, required this.choice});

  final LeaveQuery query;
  final LeaveChoice choice;

  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  /// Each way's card, to go to it from the best picks.
  final _cards = <String, GlobalKey>{};

  void _goTo(LeaveScenario s) {
    final card = _cards[s.label]?.currentContext;
    if (card == null) return;
    Scrollable.ensureVisible(
      card,
      duration: AppMotion.slow,
      curve: AppMotion.curve,
      alignment: 0.05,
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = widget.query;
    final choice = widget.choice;
    final async = ref.watch(leaveScenariosProvider(query));
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => const Padding(
        padding: EdgeInsets.only(top: 16),
        child: StatusBanner(
          kind: StatusKind.error,
          title: 'Couldn\'t read the timetables. Try again.',
        ),
      ),
      data: (result) {
        final all = result.scenarios;
        final shown = forChoice(all, choice);
        final picks = pickThree(all);
        final anyRide = all.any((s) => s.feasible);
        // One row for each trip that wins something, with all it wins.
        final wins = <LeaveScenario, List<String>>{};
        for (final (tag, s) in [
          ('best overall', picks.best),
          ('lowest cost', picks.cheapest),
          ('fewest leaves', picks.fewestLeaves),
        ]) {
          if (s != null) (wins[s] ??= []).add(tag);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            if (query.reachBy case final reachBy?)
              _ReachByCard(
                reachBy: reachBy,
                to: query.to,
                ways: result.reachBy,
              ),
            if (!anyRide)
              const StatusBanner(
                kind: StatusKind.warning,
                title:
                    'No bus, train or flight in the app\'s timetables fits '
                    'these days.',
                message:
                    'Tabi only shows journeys it has times for. Check HRTC or '
                    'IRCTC, or allow more leaves.',
              )
            else ...[
              if (all.every((s) => !s.feasible || s.byTaxiOnly))
                _BusesTooNote(query: query),
              const SectionHeader(
                title: 'Best picks',
                subtitle: 'The score out of 100 weighs time there, cost, '
                    'leaves and rest',
                padding: EdgeInsets.only(bottom: 12),
              ),
              AppListGroup(
                children: [
                  for (final MapEntry(key: s, value: tags) in wins.entries)
                    _PickRow(
                      tag: _sentence(tags),
                      scenario: s,
                      onTap: shown.contains(s) ? () => _goTo(s) : null,
                    ),
                ],
              ),
              if (picks.cheapest == null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: MutedText(
                    'No lowest cost: fares aren\'t listed for every ride, so '
                    'there\'s no full price to compare.',
                    small: true,
                  ),
                ),
              SectionHeader(
                title: choice == LeaveChoice.recommend
                    ? 'All the ways, best first'
                    : choice.label,
                padding: const EdgeInsets.only(top: 28, bottom: 12),
              ),
              if (shown.isEmpty)
                const MutedText(
                  'None with this choice. Try "Recommend for me" or allow '
                  'more leaves.',
                ),
              for (final s in shown)
                _ScenarioCard(
                  key: _cards.putIfAbsent(s.label, GlobalKey.new),
                  scenario: s,
                  query: query,
                ),
              const SizedBox(height: 4),
              const MutedText(
                '≈ Times and fares come from the timetables in the app and '
                'can change. Check them with HRTC, IRCTC or the airline '
                'before you book. Hotel and food costs are typical ranges.',
                small: true,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// "Best overall, lowest cost and fewest leaves".
String _sentence(List<String> parts) {
  final joined = parts.length < 2
      ? parts.join()
      : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
  return joined[0].toUpperCase() + joined.substring(1);
}

/// When a taxi is all the app has times for: a bus usually goes too, for a
/// lot less. Says so instead of leaving the taxi as the only way.
class _BusesTooNote extends ConsumerWidget {
  const _BusesTooNote({required this.query});

  final LeaveQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final from = ref.watch(townAtProvider(query.from)).value;
    final to = ref.watch(townAtProvider(query.to)).value;
    final areas = ref.watch(travelAreasProvider).value;
    final flights = ref.watch(flightNetworkProvider).value;
    final buses =
        from == null ||
        to == null ||
        areas == null ||
        flights == null ||
        waysThere(
          areas,
          flights,
          from.at,
          to.at,
          query.around,
          toName: query.to,
        ).busesRun;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: StatusBanner(
        kind: StatusKind.info,
        title: buses
            ? 'These use a taxi. A bus costs far less'
            : 'By taxi: buses don\'t run then',
        message: buses
            ? 'The app has no bus times from ${query.from} to ${query.to}. '
                  'Ask at the bus stand, or look on HRTC or redBus.'
            : null,
        actionLabel: 'All the ways to go',
        onAction: () => context.push(
          Uri(
            path: gettingAroundFeature.route,
            queryParameters: {'place': query.to},
          ).toString(),
        ),
      ),
    );
  }
}

class _ReachByCard extends StatelessWidget {
  const _ReachByCard({
    required this.reachBy,
    required this.to,
    required this.ways,
  });

  final DateTime reachBy;
  final String to;
  final List<({TimedRide ride, DateTime leaveHome, bool duringOffice})> ways;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return SoftCard(
      margin: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('To reach $to by ${dayTime(reachBy)}', style: text.titleMedium),
          const SizedBox(height: 8),
          if (ways.isEmpty)
            const MutedText(
              'Nothing in the timetables gets there by then. Try a later '
              'time.',
            ),
          for (final w in ways) ...[
            _Line(
              icon: Icons.logout_rounded,
              title: 'Leave ${dayTime(w.leaveHome)}',
              text:
                  '${w.ride.ride.title}'
                  '${w.ride.ride.boardAt == null ? '' : ' from ${w.ride.ride.boardAt}'}'
                  ' at ${dayTime(w.ride.departs)}, there '
                  '${dayTime(w.ride.arrives)}'
                  '${w.ride.ride.approximate ? ' (≈)' : ''}',
            ),
            if (w.duringOffice)
              Padding(
                padding: const EdgeInsets.only(left: 30, bottom: 8),
                child: Text(
                  'Leaves during office hours: needs a leave or half day.',
                  style: text.bodyMedium?.copyWith(color: colors.warning),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// "₹3,200–₹4,100 per person", and what of it isn't listed.
String? _costOf(LeaveScenario s) => switch (s.costPerPerson) {
  null => null,
  (final low, final high) =>
    '${_rupees(low)}–${_rupees(high)} per person'
        '${s.costComplete ? '' : ' + fares not listed'}',
};

class _PickRow extends StatelessWidget {
  const _PickRow({required this.tag, required this.scenario, this.onTap});

  final String tag;
  final LeaveScenario scenario;

  /// To its card below; null when the chosen kind of leave hides it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AppListTile(
    leading: _ScoreBadge(score: scenario.score),
    title: tag,
    subtitle: ['${scenario.label}: ${scenario.summary}', ?_costOf(scenario)]
        .join('\n'),
    subtitleLines: 4,
    trailing: onTap == null
        ? null
        : Icon(
            Icons.expand_more_rounded,
            color: AppColors.of(context).textSecondary,
          ),
    onTap: onTap,
  );
}

class _ScoreBadge extends StatelessWidget {
  const _ScoreBadge({required this.score});
  final int score;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final (bg, fg) = score >= 70
        ? (colors.successContainer, colors.success)
        : score >= 50
        ? (colors.warningContainer, colors.warning)
        : (colors.dangerContainer, colors.danger);
    return Semantics(
      label: 'Score $score out of 100, ${scoreLabel(score)}',
      excludeSemantics: true,
      child: Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Text(
          '$score',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(color: fg),
        ),
      ),
    );
  }
}

/// One way to do it: when to leave, when you're there and back, and what it
/// costs. The rest (rest, daylight, the score) opens under it.
class _ScenarioCard extends StatelessWidget {
  const _ScenarioCard({super.key, required this.scenario, required this.query});

  final LeaveScenario scenario;
  final LeaveQuery query;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final s = scenario;
    final there = s.there;
    final back = s.back;
    final cost = s.costPerPerson;
    String ride(TimedRide t) =>
        '${t.ride.title}${t.ride.boardAt == null ? '' : ' from ${t.ride.boardAt}'}'
        '${t.ride.approximate ? ' (≈)' : ''}';
    final tired = s.fatigue >= 50
        ? 'High'
        : s.fatigue >= 25
        ? 'Medium'
        : 'Low';

    return SoftCard(
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _ScoreBadge(score: s.score),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.label, style: text.titleMedium),
                    MutedText(s.feasible ? s.summary : 'Not possible'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!s.feasible)
            Text(s.problem!, style: text.bodyMedium)
          else if (there != null && back != null) ...[
            _Line(
              icon: Icons.logout_rounded,
              title: 'Leave ${dayTime(s.leaveHome!)}',
              text:
                  'For the ${_modeWord(there.ride.mode)} at '
                  '${dayTime(there.departs)}: ${ride(there)}',
            ),
            _Line(
              icon: Icons.place_outlined,
              title: 'Reach ${query.to} ${dayTime(there.arrives)}',
              text: '${_hours(there.ride.minutes)} on the way',
            ),
            _Line(
              icon: Icons.login_rounded,
              title: 'Start back ${dayTime(back.departs)}',
              text: '${ride(back)}, ${_hours(back.ride.minutes)}',
            ),
            if (cost != null)
              _Line(
                icon: Icons.currency_rupee_rounded,
                title:
                    '${_rupees(cost.$1)}–${_rupees(cost.$2)} per person'
                    '${query.travellers > 1 ? ' · ${_rupees(cost.$1 * query.travellers)}–${_rupees(cost.$2 * query.travellers)} for ${query.travellers}' : ''}',
                text:
                    'Fares, ${s.hotelNights} hotel '
                    '${s.hotelNights == 1 ? 'night' : 'nights'}, food and '
                    'local travel'
                    '${s.costComplete ? '' : ' (a fare isn\'t listed)'}',
              ),
            FoldingRow(
              title: 'More about this way',
              line: 'Score: ${scoreLabel(s.score)} · tiredness: $tired',
              children: [
                if (s.checkInNote != null)
                  _Line(icon: Icons.hotel_outlined, text: s.checkInNote!),
                _Line(
                  icon: Icons.wb_sunny_outlined,
                  text:
                      'About ${_hours(s.sightMinutes)} of daylight there'
                      '${s.placesPossible > 0 ? ', about ${s.placesPossible} places' : ''}',
                ),
                if (s.officeNote != null)
                  _Line(
                    icon: Icons.work_outline_rounded,
                    text: s.officeNote!,
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 6),
                  child: Text('Why ${s.score}?', style: text.titleSmall),
                ),
                for (final w in s.why) MutedText('• $w'),
              ],
            ),
            const SizedBox(height: 4),
            AppButton.secondary(
              label: 'Plan this trip',
              icon: Icons.auto_awesome_outlined,
              expand: true,
              onPressed: () {
                final start = dateOnly(there.arrives);
                final days = s.destinationDays.clamp(1, maxTripDays);
                context.push(
                  Uri(
                    path: '/trip-planner',
                    queryParameters: {
                      'destination': query.to,
                      'from': query.from,
                      'start':
                          '${start.year}-${start.month.toString().padLeft(2, '0')}-'
                          '${start.day.toString().padLeft(2, '0')}',
                      'days': '$days',
                    },
                  ).toString(),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// A line with an icon: what in bold ([title]), and the details under it.
class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text, this.title});

  final IconData icon;
  final String? title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null)
                Text(title!, style: Theme.of(context).textTheme.titleSmall),
              MutedText(text),
            ],
          ),
        ),
      ],
    ),
  );
}
