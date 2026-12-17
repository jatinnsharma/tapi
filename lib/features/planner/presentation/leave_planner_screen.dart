import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../transit/domain/route_modes.dart' show TransportMode;
import '../data/leave_rides.dart';
import '../domain/leave_planner.dart';
import '../domain/planner_input.dart';
import '../domain/trip_leg.dart' show formatClock;

/// "When can I go?": the trip around office days. Pick the days off you'd
/// use and the most leaves you can take; see each way to do it (which bus
/// after office, when you get there, when you're home before office),
/// with nights, cost, tiredness and a score, and the three best picks.
class LeavePlannerScreen extends ConsumerStatefulWidget {
  const LeavePlannerScreen({super.key, this.initialFrom, this.initialTo});

  final String? initialFrom;
  final String? initialTo;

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
  DateTime _around = DateTime.now();
  int _maxLeaves = 2;
  int _travellers = 1;
  TripBudget _budget = TripBudget.budget;
  LeaveChoice _choice = LeaveChoice.recommend;
  DateTime? _reachBy;
  bool _show = false;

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
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _around.isBefore(now) ? now : _around,
      firstDate: dateOnly(now),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Which weekend or holiday?',
    );
    if (picked != null) setState(() => _around = picked);
  }

  Future<void> _pickReachBy() async {
    final now = DateTime.now();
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
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final week = ref.watch(workWeekProvider).value ?? const WorkWeek();
    final from = _from.text.trim();
    final to = _to.text.trim();
    final ready = _show && from.isNotEmpty && to.isNotEmpty;
    final block = offBlock(week, _around);

    return Scaffold(
      appBar: AppBar(title: const Text('When can I go?')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Plan around office: which days to take off, which bus or train '
            'to catch after work, and getting home in time.',
            style: text.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('leave-from'),
            controller: _from,
            decoration: const InputDecoration(labelText: 'From'),
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => _show = false),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('leave-to'),
            controller: _to,
            decoration: const InputDecoration(labelText: 'To'),
            onChanged: (_) => setState(() => _show = false),
          ),
          const SizedBox(height: 12),
          AppButton.secondary(
            icon: Icons.event_outlined,
            label: 'Days off: ${_date(block.start)}'
                '${block.end == block.start ? '' : ' – ${_date(block.end)}'}',
            onPressed: _pickWeekend,
          ),
          const SizedBox(height: 12),
          Text('Office leaves', style: text.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in LeaveChoice.values)
                ChoiceChip(
                  label: Text(c.label),
                  selected: _choice == c,
                  onSelected: (_) => setState(() => _choice = c),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Most leaves I can take: $_maxLeaves',
                  style: text.bodyMedium,
                ),
              ),
              AppIconButton(
                icon: Icons.remove,
                tooltip: 'Fewer leaves',
                onPressed: _maxLeaves > 0
                    ? () => setState(() => _maxLeaves--)
                    : null,
              ),
              AppIconButton(
                icon: Icons.add,
                tooltip: 'More leaves',
                onPressed: _maxLeaves < 6
                    ? () => setState(() => _maxLeaves++)
                    : null,
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$_travellers ${_travellers == 1 ? 'person' : 'people'}',
                  style: text.bodyMedium,
                ),
              ),
              AppIconButton(
                icon: Icons.remove,
                tooltip: 'Fewer people',
                onPressed: _travellers > 1
                    ? () => setState(() => _travellers--)
                    : null,
              ),
              AppIconButton(
                icon: Icons.add,
                tooltip: 'More people',
                onPressed: _travellers < 20
                    ? () => setState(() => _travellers++)
                    : null,
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final b in TripBudget.values)
                ChoiceChip(
                  label: Text(b.label),
                  selected: _budget == b,
                  onSelected: (_) => setState(() => _budget = b),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: AppButton.secondary(
                  icon: Icons.flag_outlined,
                  label: _reachBy == null
                      ? 'Reach by a time (optional)'
                      : 'Reach by ${dayTime(_reachBy!)}',
                  onPressed: _pickReachBy,
                ),
              ),
              if (_reachBy != null)
                AppIconButton(
                  icon: Icons.clear,
                  tooltip: 'Any arrival time',
                  onPressed: () => setState(() => _reachBy = null),
                ),
            ],
          ),
          _WorkWeekTile(week: week),
          const SizedBox(height: 8),
          AppButton(
            key: const ValueKey('leave-show'),
            label: 'Show my options',
            icon: Icons.search_rounded,
            expand: true,
            onPressed: from.isEmpty || to.isEmpty
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    setState(() => _show = true);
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

    return ExpansionTile(
      key: const ValueKey('work-week'),
      tilePadding: EdgeInsets.zero,
      title: const Text('My work week'),
      subtitle: Text(
        'Off: $offs · Office ${formatClock(week.officeStart)}–'
        '${formatClock(week.officeEnd)}'
        '${week.fridayEnd == null ? '' : ' (Fri ${formatClock(week.fridayEnd!)})'}'
        ' · ${week.toStationMinutes} min to the bus stand'
        '${upcoming.isEmpty ? '' : ' · ${upcoming.length} holiday${upcoming.length == 1 ? '' : 's'} added'}',
      ),
      children: [
        Wrap(
          spacing: 6,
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
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Office starts'),
          trailing: Text(formatClock(week.officeStart)),
          onTap: () async {
            final m = await pickTime(week.officeStart);
            if (m != null) await notifier.save(week.copyWith(officeStart: m));
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Office ends'),
          trailing: Text(formatClock(week.officeEnd)),
          onTap: () async {
            final m = await pickTime(week.officeEnd);
            if (m != null) await notifier.save(week.copyWith(officeEnd: m));
          },
        ),
        // Many offices let people go early on a Friday: a Friday-evening
        // bus then needs no leave.
        ListTile(
          key: const ValueKey('friday-end'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Friday ends'),
          subtitle: week.fridayEnd == null
              ? const Text('Same as other days')
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(formatClock(week.officeEndOn(_aFriday))),
              if (week.fridayEnd != null)
                AppIconButton(
                  icon: Icons.close,
                  tooltip: 'Same as other days',
                  onPressed: () =>
                      notifier.save(week.copyWith(clearFridayEnd: true)),
                ),
            ],
          ),
          onTap: () async {
            final m = await pickTime(week.officeEndOn(_aFriday));
            if (m != null) await notifier.save(week.copyWith(fridayEnd: m));
          },
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Office or home to the bus stand / station: '
                '${week.toStationMinutes} min',
              ),
            ),
            AppIconButton(
              icon: Icons.remove,
              tooltip: 'Less time to the bus stand',
              onPressed: week.toStationMinutes > 15
                  ? () => notifier.save(
                      week.copyWith(toStationMinutes: week.toStationMinutes - 15),
                    )
                  : null,
            ),
            AppIconButton(
              icon: Icons.add,
              tooltip: 'More time to the bus stand',
              onPressed: week.toStationMinutes < 180
                  ? () => notifier.save(
                      week.copyWith(toStationMinutes: week.toStationMinutes + 15),
                    )
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Holidays',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '26 Jan, 15 Aug and 2 Oct count already. Add festivals and your '
            "office's holidays: a holiday next to a weekend makes a longer "
            'trip without leave.',
          ),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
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
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Add a holiday'),
                onPressed: addHoliday,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({required this.query, required this.choice});

  final LeaveQuery query;
  final LeaveChoice choice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            if (query.reachBy case final reachBy?)
              _ReachByCard(
                reachBy: reachBy,
                to: query.to,
                ways: result.reachBy,
              ),
            if (!anyRide)
              StatusBanner(
                kind: StatusKind.warning,
                title: 'No bus, train or flight in the app\'s timetables '
                    'fits these days.',
                message:
                    'Tabi only shows journeys it has times for. Check HRTC or '
                    'IRCTC, or allow more leaves.',
              )
            else ...[
              Text('Best picks', style: text.titleMedium),
              const SizedBox(height: 8),
              for (final (tag, s) in [
                ('A · Best overall', picks.best),
                ('B · Lowest cost', picks.cheapest),
                ('C · Fewest leaves', picks.fewestLeaves),
              ])
                if (s != null)
                  _PickRow(tag: tag, scenario: s)
                else if (tag.startsWith('B'))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'B · Lowest cost: fares aren\'t listed for every ride, '
                      'so there\'s no full price to compare.',
                      style: text.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
              const SizedBox(height: 16),
              Text(
                choice == LeaveChoice.recommend
                    ? 'All the ways, best first'
                    : choice.label,
                style: text.titleMedium,
              ),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                Text(
                  'None with this choice. Try "Recommend for me" or allow '
                  'more leaves.',
                  style: text.bodyMedium,
                ),
              for (final s in shown)
                _ScenarioCard(
                  key: ValueKey('scenario-${s.label}'),
                  scenario: s,
                  query: query,
                ),
              const SizedBox(height: 8),
              Text(
                '≈ Times and fares come from the timetables in the app and '
                'can change. Check them with HRTC, IRCTC or the airline '
                'before you book. Hotel and food costs are typical ranges.',
                style: text.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ],
          ],
        );
      },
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('To reach $to by ${dayTime(reachBy)}', style: text.titleSmall),
            const SizedBox(height: 6),
            if (ways.isEmpty)
              Text(
                'Nothing in the timetables gets there by then. Try a later '
                'time.',
                style: text.bodyMedium,
              ),
            for (final w in ways) ...[
              Text(
                'Leave ${dayTime(w.leaveHome)} → ${w.ride.ride.title}'
                '${w.ride.ride.boardAt == null ? '' : ' from ${w.ride.ride.boardAt}'}'
                ' at ${dayTime(w.ride.departs)} → there ${dayTime(w.ride.arrives)}'
                '${w.ride.ride.approximate ? ' (≈)' : ''}',
                style: text.bodyMedium,
              ),
              if (w.duringOffice)
                Text(
                  'Leaves during office hours: needs a leave or half day.',
                  style: text.bodySmall?.copyWith(color: colors.warning),
                ),
              const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({required this.tag, required this.scenario});
  final String tag;
  final LeaveScenario scenario;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cost = scenario.costPerPerson;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _Card(
        child: Row(
          children: [
            _ScoreBadge(score: scenario.score),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tag, style: text.labelLarge),
                  Text('${scenario.label} · ${scenario.summary}'),
                  if (cost != null)
                    Text(
                      '${_rupees(cost.$1)}–${_rupees(cost.$2)} per person'
                      '${scenario.costComplete ? '' : ' + fares not listed'}',
                      style: text.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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
        width: 52,
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Text(
          '$score',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(color: fg, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.card,
        side: BorderSide(color: colors.border),
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
  }
}

class _ScenarioCard extends StatelessWidget {
  const _ScenarioCard({super.key, required this.scenario, required this.query});

  final LeaveScenario scenario;
  final LeaveQuery query;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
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

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Card(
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
                      Text(
                        s.feasible ? scoreLabel(s.score) : 'Not possible',
                        style: text.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!s.feasible)
              Text(s.problem!, style: text.bodyMedium)
            else if (there != null && back != null) ...[
              Text(s.summary, style: text.bodyMedium),
              const SizedBox(height: 8),
              _Line(
                icon: Icons.logout_rounded,
                text:
                    'Leave ${dayTime(s.leaveHome!)} for the '
                    '${_modeWord(there.ride.mode)}: ${ride(there)} at '
                    '${dayTime(there.departs)}',
              ),
              _Line(
                icon: Icons.place_outlined,
                text:
                    'Reach ${query.to} ${dayTime(there.arrives)} '
                    '(${_hours(there.ride.minutes)} on the way)',
              ),
              if (s.checkInNote != null)
                _Line(icon: Icons.hotel_outlined, text: s.checkInNote!),
              _Line(
                icon: Icons.wb_sunny_outlined,
                text:
                    'About ${_hours(s.sightMinutes)} of daylight there'
                    '${s.placesPossible > 0 ? ' · about ${s.placesPossible} places' : ''}',
              ),
              _Line(
                icon: Icons.login_rounded,
                text:
                    'Leave ${query.to} ${dayTime(back.departs)}: ${ride(back)} '
                    '(${_hours(back.ride.minutes)})',
              ),
              if (s.officeNote != null)
                _Line(icon: Icons.work_outline, text: s.officeNote!),
              if (cost != null)
                _Line(
                  icon: Icons.currency_rupee_rounded,
                  text:
                      '${_rupees(cost.$1)}–${_rupees(cost.$2)} per person: '
                      '${s.costComplete ? 'fares' : 'fares listed'}, '
                      '${s.hotelNights} hotel '
                      '${s.hotelNights == 1 ? 'night' : 'nights'}, food and '
                      'local travel'
                      '${s.costComplete ? '' : ' (a fare isn\'t listed)'}'
                      '${query.travellers > 1 ? ' · ${_rupees(cost.$1 * query.travellers)}–${_rupees(cost.$2 * query.travellers)} for ${query.travellers}' : ''}',
                ),
              _Line(icon: Icons.battery_3_bar_rounded, text: 'Tiredness: $tired'),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Why ${s.score}?', style: text.bodyMedium),
                children: [
                  for (final w in s.why)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('• $w', style: text.bodySmall),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
              AppButton.secondary(
                label: 'Plan this trip',
                icon: Icons.auto_awesome_outlined,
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
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.textSecondary),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
