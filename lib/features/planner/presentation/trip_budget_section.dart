import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/folding.dart';
import '../../transit/data/local_rentals_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../domain/planner_input.dart';
import '../domain/trip_extras.dart';
import '../domain/trip_plan.dart';
import 'essentials_section.dart';

// The money half of a trip's Essentials: what it should cost, and who has
// paid what so far.

/// Whole rupees typed by the traveller ("₹3,500" → 3500); null when empty
/// or zero.
int? _rupees(String text) {
  final v = int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), ''));
  return v == null || v == 0 ? null : v;
}

/// Asks for one ₹ amount; null when cancelled, 0 when cleared.
Future<int?> _askRupees(
  BuildContext context, {
  required String title,
  required String hint,
  int? initial,
}) async {
  final ctrl = TextEditingController(text: initial?.toString() ?? '');
  final value = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(prefixText: '₹ ', hintText: hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(ctrl.text),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  if (value == null) return null;
  return _rupees(value) ?? 0;
}

/// What the trip should cost: the answer on top, then what it's made of, and
/// everything that changes it.
class TripBudgetSection extends ConsumerWidget {
  const TripBudgetSection({super.key, required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  Future<void> _editExtra(BuildContext context) async {
    final inr = await _askRupees(
      context,
      title: 'Shopping & personal, per person',
      hint: 'e.g. 1500 (shawls, souvenirs, tips)',
      initial: plan.extraPerPersonInr,
    );
    if (inr == null) return;
    onEdit(
      inr == 0
          ? plan.copyWith(clearExtraPerPerson: true)
          : plan.copyWith(extraPerPersonInr: inr),
    );
  }

  Future<void> _editCar(BuildContext context, int? suggestedKm) async {
    final result = await showModalBottomSheet<(OwnCar?,)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CarForm(
        initial: plan.ownCar,
        suggestedKm: suggestedKm,
        people: plan.travellerCount,
      ),
    );
    if (result == null) return;
    final (car,) = result;
    onEdit(
      car == null
          ? plan.copyWith(clearOwnCar: true)
          : plan.copyWith(ownCar: car),
    );
  }

  Future<void> _editTarget(BuildContext context) async {
    final inr = await _askRupees(
      context,
      title: 'Budget per person',
      hint: 'e.g. 8000, travel included',
      initial: plan.budgetPerPersonInr,
    );
    if (inr == null) return;
    onEdit(
      inr == 0
          ? plan.copyWith(clearBudgetPerPerson: true)
          : plan.copyWith(budgetPerPersonInr: inr),
    );
  }

  Future<void> _editTour(BuildContext context) async {
    final result = await showModalBottomSheet<(TourPackage?,)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TourForm(initial: plan.tourPackage),
    );
    if (result == null) return;
    final (tour,) = result;
    onEdit(
      tour == null
          ? plan.copyWith(clearTourPackage: true)
          : plan.copyWith(tourPackage: tour),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estimate = estimateBudget(plan);
    final people = plan.travellerCount;
    final text = Theme.of(context).textTheme;
    // The road distance from the bundled routes, to fill in the car form.
    final index = ref.watch(transitIndexProvider).value;
    final carFrom = index?.matchStop(plan.travelingFrom);
    final carTo = index?.matchStop(plan.destination);
    final suggestedKm = carFrom != null && carTo != null
        ? index!.roadKm(carFrom.id, carTo.id)
        : null;
    final tour = plan.tourPackage;
    // Scooter hire in the towns the trip is based in, with the days there.
    final rentals = ref.watch(rentalCatalogProvider).value;
    final rentalTowns = <String, ({String name, int days})>{};
    if (index != null && rentals != null && plan.ownCar == null) {
      for (var i = 0; i < plan.days.length; i++) {
        final base = dayBasesFor(plan, i, index).startFrom;
        if (base == null || rentals.forTown(base.id) == null) continue;
        final had = rentalTowns[base.id];
        rentalTowns[base.id] = (name: base.town, days: (had?.days ?? 0) + 1);
      }
    }
    final unpriced = [
      for (final l in estimate.unpricedLegs) '${l.from ?? '?'} → ${l.to ?? '?'}',
    ];
    final travelNote = !estimate.travelIncluded
        ? 'Getting to ${plan.destination} is not included.'
        : unpriced.isEmpty
        ? 'Bus fares are as listed for the suggested journey.'
        : 'Bus fares as listed; not included: ${unpriced.join(', ')}.';
    String range(int low, int high) =>
        '${formatRupees(low)} – ${formatRupees(high)}';

    return EssentialsSection(
      key: const ValueKey('budget-card'),
      part: EssentialsPart.budget,
      icon: Icons.account_balance_wallet_outlined,
      feature: FeatureTint.plan,
      title: 'Budget',
      line:
          '${range(estimate.perPersonLow, estimate.perPersonHigh)} '
          '${people > 1 ? 'per person' : 'in all'}',
      children: [
        _Answer(
          label: people > 1 ? 'For all $people of you' : 'For the whole trip',
          amount: range(estimate.low, estimate.high),
          lines: [
            if (people > 1)
              '${range(estimate.perPersonLow, estimate.perPersonHigh)} per '
                  'person',
            if (estimate.days > 1)
              'About '
                  '${range(estimate.perPersonPerDayLow, estimate.perPersonPerDayHigh)}'
                  ' a day per person',
            ?estimate.targetNote,
          ],
        ),
        const SizedBox(height: 16),
        // Change the level here: the estimate, the train class and the stays
        // follow at once, without planning the trip again.
        Text('Comfort', style: text.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final level in TripBudget.values)
              ChoiceChip(
                label: Text(level.label),
                selected: plan.budget == level,
                onSelected: (_) => onEdit(plan.copyWith(budget: level)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        CountRow(
          label: 'Travellers',
          detail: plan.childAges.isEmpty && plan.seniors == 0
              ? null
              : [
                  '${plan.adults} adult${plan.adults == 1 ? '' : 's'}',
                  if (plan.childAges.isNotEmpty)
                    '${plan.childAges.length} '
                        '${plan.childAges.length == 1 ? 'child' : 'children'} '
                        '(${plan.childAges.map((a) => a == 0 ? 'under 1' : '$a').join(', ')})',
                  if (plan.seniors > 0) '${plan.seniors} aged 60+',
                ].join(' · '),
          count: people,
          fewer: 'Fewer travellers',
          more: 'More travellers',
          min: 1,
          max: 20,
          onChanged: (n) => onEdit(plan.copyWith(travellers: n)),
        ),
        // People to a room: three or four is cheaper per head.
        if (estimate.nights > 0 &&
            !(tour?.covers.contains(TourCovers.stay) ?? false))
          _ChipsRow(
            label: 'People to a room',
            chips: [
              for (final n in const [2, 3, 4])
                ChoiceChip(
                  label: Text('$n'),
                  selected: plan.peoplePerRoom == n,
                  onSelected: (_) => onEdit(plan.copyWith(roomSharing: n)),
                ),
            ],
          ),
        const SizedBox(height: 16),
        Text('Where the money goes', style: text.titleSmall),
        const SizedBox(height: 4),
        for (final line in estimate.lines)
          _CostRow(
            icon: line.icon,
            label: line.label,
            amount: range(line.low, line.high),
          ),
        if (estimate.carCostsMissing)
          const MutedText(
            "Add your car's mileage and the fuel price to see the fuel cost.",
          ),
        const SizedBox(height: 8),
        // Money kept aside for a missed bus, a closed road or a doctor: shown
        // on top of the total, so the lines stay what things cost.
        _ChipsRow(
          label: 'Extra for surprises',
          chips: [
            for (final pct in const [0, 10, 15])
              ChoiceChip(
                key: ValueKey('buffer-$pct'),
                label: Text(pct == 0 ? 'None' : '$pct%'),
                selected: estimate.bufferPercent == pct,
                onSelected: (_) => onEdit(plan.copyWith(bufferPercent: pct)),
              ),
          ],
        ),
        if (estimate.bufferPercent > 0)
          _CostRow(
            key: const ValueKey('budget-with-buffer'),
            icon: Icons.savings_outlined,
            label: 'Total with ${estimate.bufferPercent}% extra',
            amount: range(estimate.withBufferLow, estimate.withBufferHigh),
            strong: true,
          ),
        // A booked tour: the booking amount paid and what's left.
        if (tour?.advancePerPersonInr case final paid?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              key: const ValueKey('tour-left-to-pay'),
              'Tour: ${formatRupees(paid)} paid per person, '
              '${formatRupees(tour!.leftToPayPerPersonInr)} left to pay'
              '${people > 1 ? ' (${formatRupees(tour.leftToPayPerPersonInr * people)} for all $people)' : ''}.',
              style: text.bodyMedium,
            ),
          ),
        const Divider(height: 24),
        Text('Make it yours', style: text.titleSmall),
        _EditRow(
          key: const ValueKey('budget-target'),
          icon: Icons.flag_outlined,
          label: 'Your limit per person',
          value: plan.budgetPerPersonInr == null
              ? 'Not set'
              : formatRupees(plan.budgetPerPersonInr!),
          onTap: () => _editTarget(context),
        ),
        _EditRow(
          key: const ValueKey('budget-extra'),
          icon: Icons.shopping_bag_outlined,
          label: 'Shopping and personal',
          value: plan.extraPerPersonInr == null
              ? 'Not added'
              : '${formatRupees(plan.extraPerPersonInr!)} each',
          onTap: () => _editExtra(context),
        ),
        // Their own car: fuel from the mileage and price they give, tolls
        // and parking.
        _EditRow(
          key: const ValueKey('own-car'),
          icon: Icons.directions_car_outlined,
          label: 'Going in your own car?',
          value: plan.ownCar == null
              ? 'Add fuel, tolls and parking'
              : 'Fuel, tolls and parking added',
          onTap: () => _editCar(context, suggestedKm),
        ),
        // A group tour: what it costs and covers, so the rest is what's left
        // to pay; and how it compares with going on your own.
        _EditRow(
          key: const ValueKey('tour-package'),
          icon: Icons.card_travel_outlined,
          label: 'Going with a group tour?',
          value: tour == null
              ? 'Compare its price'
              : '${formatRupees(tour.pricePerPersonInr)} per person',
          onTap: () => _editTour(context),
        ),
        if (tourVsDiy(plan) case final cmp?)
          _Answer(
            key: const ValueKey('tour-vs-diy'),
            label: 'Tour or on your own, per person',
            lines: [
              'With the tour: ${range(cmp.tour.$1, cmp.tour.$2)} (tour + tax '
                  '+ what it leaves out)',
              'On your own: ${range(cmp.diy.$1, cmp.diy.$2)}'
                  '${cmp.diyHasTravel ? '' : ' + getting there'}',
              tourVerdict(cmp),
            ],
          ),
        for (final MapEntry(key: id, value: town) in rentalTowns.entries)
          if (rentals?.forTown(id) case final hire?)
            FoldingRow(
              key: ValueKey('rental-$id'),
              icon: Icons.two_wheeler_rounded,
              title: 'Hire a scooter in ${town.name}?',
              line: plan.localRental?.town == town.name
                  ? '${plan.localRental!.label}, instead of cabs'
                  : 'Often cheaper than cabs',
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final o in hire.options)
                      FilterChip(
                        label: Text(
                          '${o.label}: ${formatRupees(o.perDayLow)}–'
                          '${formatRupees(o.perDayHigh)} a day',
                        ),
                        selected:
                            plan.localRental?.label == o.label &&
                            plan.localRental?.town == town.name,
                        onSelected: (on) => onEdit(
                          on
                              ? plan.copyWith(
                                  localRental: LocalRental(
                                    town: town.name,
                                    label: o.label,
                                    perDayLow: o.perDayLow,
                                    perDayHigh: o.perDayHigh,
                                    days: town.days,
                                  ),
                                )
                              : plan.copyWith(clearLocalRental: true),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                MutedText(
                  [
                    ...hire.notes,
                    ?rentals?.disclaimer,
                    'Approximate, from ${hire.source}.',
                  ].join(' '),
                ),
              ],
            ),
        const SizedBox(height: 8),
        MutedText(
          'Rough estimate for '
          '${estimate.nights == 0 ? 'a day trip' : '${estimate.nights} night${estimate.nights == 1 ? '' : 's'}'}'
          ' at typical prices. $travelNote',
          small: true,
        ),
      ],
    );
  }
}

/// The number people came for, on a soft panel.
class _Answer extends StatelessWidget {
  const _Answer({
    super.key,
    required this.label,
    required this.lines,
    this.amount,
  });

  final String label;
  final String? amount;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tint = AppColors.of(context).tint(FeatureTint.plan);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: tint.bg, borderRadius: AppRadius.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelMedium?.copyWith(color: tint.fg)),
          if (amount case final amount?)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(amount, style: text.headlineSmall),
            ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(line, style: text.bodyMedium),
            ),
        ],
      ),
    );
  }
}

/// One cost: what it is and how much.
class _CostRow extends StatelessWidget {
  const _CostRow({
    super.key,
    required this.icon,
    required this.label,
    required this.amount,
    this.strong = false,
  });

  final IconData icon;
  final String label;
  final String amount;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.of(context).textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label, style: strong ? text.titleSmall : text.bodyMedium),
          ),
          const SizedBox(width: 8),
          Text(amount, style: strong ? text.titleSmall : text.labelLarge),
        ],
      ),
    );
  }
}

/// A name and a few choices, which go under it when there's no room beside.
class _ChipsRow extends StatelessWidget {
  const _ChipsRow({required this.label, required this.chips});

  final String label;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodyLarge),
      Wrap(spacing: 6, children: chips),
    ],
  );
}

/// Something the traveller can add or change: its name and what it is now.
class _EditRow extends StatelessWidget {
  const _EditRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              Icon(icon, color: colors.textSecondary),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: text.bodyLarge),
                      MutedText(value),
                    ],
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// How many: a name, and the number between a minus and a plus.
class CountRow extends StatelessWidget {
  const CountRow({
    super.key,
    required this.label,
    required this.count,
    required this.fewer,
    required this.more,
    required this.max,
    required this.onChanged,
    this.min = 0,
    this.detail,
  });

  final String label;
  final String? detail;
  final int count;
  final int min;
  final int max;

  /// What the two buttons do, for tooltips and screen readers.
  final String fewer;
  final String more;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: text.bodyLarge),
              if (detail case final detail?) MutedText(detail),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.remove_circle_outline_rounded),
          tooltip: fewer,
          onPressed: count > min ? () => onChanged(count - 1) : null,
        ),
        Text('$count', style: text.titleMedium),
        IconButton(
          icon: const Icon(Icons.add_circle_outline_rounded),
          tooltip: more,
          onPressed: count < max ? () => onChanged(count + 1) : null,
        ),
      ],
    );
  }
}

/// A group tour's price, tax, what it covers and meals included.
class _TourForm extends StatefulWidget {
  const _TourForm({this.initial});
  final TourPackage? initial;

  @override
  State<_TourForm> createState() => _TourFormState();
}

class _TourFormState extends State<_TourForm> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _price = TextEditingController(
    text: widget.initial?.pricePerPersonInr.toString() ?? '',
  );
  late int _gst = widget.initial?.gstPercent ?? 5;
  late final Set<TourCovers> _covers = {
    ...(widget.initial?.covers ??
        const {TourCovers.travel, TourCovers.stay, TourCovers.localTransport}),
  };
  late int _meals = widget.initial?.mealsIncluded ?? 0;
  late final _advance = TextEditingController(
    text: widget.initial?.advancePerPersonInr?.toString() ?? '',
  );

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _advance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final price = int.tryParse(_price.text.replaceAll(RegExp(r'[^0-9]'), ''));
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Group tour', style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              'From the tour\'s brochure. The budget then shows only what '
              'you still pay, and how it compares with going on your own.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Tour name (optional)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('tour-price'),
              controller: _price,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Price per person, before tax',
                prefixText: '₹ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text('Tax (GST)', style: text.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final g in const [0, 5, 18])
                  ChoiceChip(
                    label: Text('$g%'),
                    selected: _gst == g,
                    onSelected: (_) => setState(() => _gst = g),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('The tour covers', style: text.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in TourCovers.values)
                  FilterChip(
                    label: Text(c.label),
                    selected: _covers.contains(c),
                    onSelected: (on) => setState(
                      () => on ? _covers.add(c) : _covers.remove(c),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            CountRow(
              label: 'Meals included',
              count: _meals,
              fewer: 'Fewer meals',
              more: 'More meals',
              max: 60,
              onChanged: (n) => setState(() => _meals = n),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('tour-advance'),
              controller: _advance,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Booking amount paid per person (optional)',
                prefixText: '₹ ',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (widget.initial != null)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop((null,)),
                    child: const Text('Remove tour'),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('tour-save'),
                  onPressed: price == null || price <= 0
                      ? null
                      : () => Navigator.of(context).pop((
                          TourPackage(
                            pricePerPersonInr: price,
                            gstPercent: _gst,
                            covers: _covers,
                            mealsIncluded: _meals,
                            name: _name.text.trim().isEmpty
                                ? null
                                : _name.text.trim(),
                            advancePerPersonInr: _rupees(_advance.text),
                          ),
                        )),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The group's own car: distance, mileage, fuel price, tolls and parking.
/// Only the distance can come from Tabi's route data; the rest is the
/// traveller's.
class _CarForm extends StatefulWidget {
  const _CarForm({this.initial, this.suggestedKm, required this.people});
  final OwnCar? initial;
  final int? suggestedKm;
  final int people;

  @override
  State<_CarForm> createState() => _CarFormState();
}

class _CarFormState extends State<_CarForm> {
  late final _km = TextEditingController(
    text: '${widget.initial?.kmOneWay ?? widget.suggestedKm ?? ''}',
  );
  late final _kmpl = TextEditingController(
    text: widget.initial?.kmPerLitre == null
        ? ''
        : _trim(widget.initial!.kmPerLitre!),
  );
  late final _fuel = TextEditingController(
    text: widget.initial?.fuelPerLitreInr?.toString() ?? '',
  );
  late final _tolls = TextEditingController(
    text: widget.initial?.tollsOneWayInr?.toString() ?? '',
  );
  late final _parking = TextEditingController(
    text: widget.initial?.parkingPerDayInr?.toString() ?? '',
  );
  late final _local = TextEditingController(
    text: widget.initial?.localKmPerDay?.toString() ?? '',
  );
  late int _cars = widget.initial?.cars ?? (widget.people / 5).ceil();

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    for (final c in [_km, _kmpl, _fuel, _tolls, _parking, _local]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? prefix,
    String? suffix,
    String? helper,
    Key? key,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      key: key,
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        prefixText: prefix,
        suffixText: suffix,
        helperText: helper,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kmpl = double.tryParse(_kmpl.text.replaceAll(',', '.'));
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Own car', style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              "Your car's numbers: fuel prices and tolls change, so use "
              "today's. The budget adds them instead of bus fares and cabs.",
              style: text.bodyMedium,
            ),
            const SizedBox(height: 12),
            _field(
              _km,
              'Distance one way',
              suffix: 'km',
              key: const ValueKey('car-km'),
              helper: widget.suggestedKm != null &&
                      widget.initial?.kmOneWay == null
                  ? 'About ${widget.suggestedKm} km by road (route data)'
                  : null,
            ),
            _field(
              _local,
              'Driving around there, per day (optional)',
              suffix: 'km',
            ),
            _field(
              _kmpl,
              'Mileage',
              suffix: 'km per litre',
              key: const ValueKey('car-kmpl'),
            ),
            _field(
              _fuel,
              'Fuel price',
              prefix: '₹ ',
              suffix: 'a litre',
              key: const ValueKey('car-fuel'),
            ),
            _field(_tolls, 'Tolls one way (optional)', prefix: '₹ '),
            _field(_parking, 'Parking per day (optional)', prefix: '₹ '),
            CountRow(
              label: 'Cars',
              count: _cars,
              fewer: 'Fewer cars',
              more: 'More cars',
              min: 1,
              max: 10,
              onChanged: (n) => setState(() => _cars = n),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (widget.initial != null)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop((null,)),
                    child: const Text('Not by car'),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('car-save'),
                  onPressed: () => Navigator.of(context).pop((
                    OwnCar(
                      kmOneWay: _rupees(_km.text),
                      kmPerLitre: kmpl == null || kmpl <= 0 ? null : kmpl,
                      fuelPerLitreInr: _rupees(_fuel.text),
                      tollsOneWayInr: _rupees(_tolls.text),
                      parkingPerDayInr: _rupees(_parking.text),
                      localKmPerDay: _rupees(_local.text),
                      cars: _cars,
                    ),
                  )),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What the group has actually paid on the trip, by whom, and the fewest
/// payments that square everyone up at the end.
class WhoPaidSection extends StatelessWidget {
  const WhoPaidSection({super.key, required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  Future<void> _addPerson(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add a person'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Name, e.g. Rahul'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(ctrl.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    final n = name?.trim() ?? '';
    final people = groupPeople(plan.groupNames, plan.expenses);
    if (n.isEmpty || people.contains(n)) return;
    onEdit(plan.copyWith(groupNames: [...plan.groupNames, n]));
  }

  Future<void> _editExpense(BuildContext context, [TripExpense? old]) async {
    final people = groupPeople(plan.groupNames, plan.expenses);
    final result = await showModalBottomSheet<(TripExpense?,)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ExpenseForm(initial: old, people: people),
    );
    if (result == null) return;
    final (expense,) = result;
    final rest = [
      for (final e in plan.expenses)
        if (e.id != old?.id) e,
    ];
    onEdit(
      plan.copyWith(
        expenses: expense == null ? rest : [...rest, expense],
        // Someone new who paid joins the group.
        groupNames: groupPeople(plan.groupNames, [?expense]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final people = groupPeople(plan.groupNames, plan.expenses);
    final spent = totalSpent(plan.expenses);
    final settle = settleUp(plan.groupNames, plan.expenses);
    final estimate = estimateBudget(plan);
    return EssentialsSection(
      key: const ValueKey('money-card'),
      part: EssentialsPart.money,
      icon: Icons.payments_outlined,
      feature: FeatureTint.explore,
      title: 'Who paid what',
      line: plan.expenses.isEmpty
          ? 'Split the costs with your group'
          : '${formatRupees(spent)} spent so far',
      children: [
        MutedText(
          people.length < 2
              ? 'Add who is going, then each payment as it happens (hotel '
                    'advance, cab, dinner). Tabi works out who owes whom.'
              : 'Each payment is shared equally unless you pick who it was '
                    'for.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in people)
              InputChip(
                label: Text(p),
                // Someone in a payment stays until that payment goes.
                onDeleted:
                    plan.expenses.any(
                      (e) => e.paidBy == p || e.sharedBy.contains(p),
                    )
                    ? null
                    : () => onEdit(
                        plan.copyWith(
                          groupNames: [
                            for (final n in plan.groupNames)
                              if (n != p) n,
                          ],
                        ),
                      ),
                deleteButtonTooltipMessage: 'Remove $p',
              ),
            ActionChip(
              key: const ValueKey('money-add-person'),
              avatar: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: const Text('Add person'),
              onPressed: () => _addPerson(context),
            ),
          ],
        ),
        if (plan.expenses.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final e in [...plan.expenses]
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt)))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.label.isEmpty ? 'Payment' : e.label),
              subtitle: Text(
                '${e.paidBy} paid · '
                '${e.sharedBy.isEmpty ? 'shared by all' : 'for ${e.sharedBy.join(', ')}'}'
                ' · ${DateFormat('EEE d MMM').format(e.createdAt)}',
              ),
              trailing: Text(formatRupees(e.amountInr), style: text.labelLarge),
              onTap: () => _editExpense(context, e),
            ),
          const SizedBox(height: 8),
          _Answer(
            key: const ValueKey('money-spent'),
            label: 'Spent so far',
            amount: formatRupees(spent),
            lines: [
              spent > estimate.withBufferHigh
                  ? 'More than the estimate '
                        '(${formatRupees(estimate.withBufferHigh)} at most).'
                  : spent >= estimate.low
                  ? 'Within the estimate of ${formatRupees(estimate.low)} – '
                        '${formatRupees(estimate.high)}.'
                  : 'About ${formatRupees(estimate.low - spent)} – '
                        '${formatRupees(estimate.high - spent)} left of the '
                        'estimate.',
            ],
          ),
          const SizedBox(height: 12),
          Text('To settle up', style: text.titleSmall),
          const SizedBox(height: 4),
          if (settle.isEmpty)
            Text('Everyone is square.', style: text.bodyMedium)
          else
            for (final t in settle)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${t.from} pays ${t.to} ${formatRupees(t.amountInr)}',
                  style: text.bodyMedium,
                ),
              ),
        ],
        const SizedBox(height: 12),
        AppButton.secondary(
          key: const ValueKey('money-add-expense'),
          icon: Icons.add_rounded,
          label: 'Add a payment',
          expand: true,
          onPressed: () => _editExpense(context),
        ),
      ],
    );
  }
}

/// One payment: what for, how much, who paid and who it was for.
class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm({this.initial, required this.people});
  final TripExpense? initial;
  final List<String> people;

  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  late final _label = TextEditingController(text: widget.initial?.label ?? '');
  late final _amount = TextEditingController(
    text: widget.initial?.amountInr.toString() ?? '',
  );
  late final _newName = TextEditingController();
  late String? _paidBy =
      widget.initial?.paidBy ??
      (widget.people.isEmpty ? null : widget.people.first);

  /// Empty: everyone.
  late final Set<String> _for = {...?widget.initial?.sharedBy};

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    _newName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final amount = _rupees(_amount.text);
    final typed = _newName.text.trim();
    final payer = widget.people.isEmpty ? typed : _paidBy;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.initial == null ? 'Add a payment' : 'Payment',
              style: text.titleLarge,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('expense-label'),
              controller: _label,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'For what',
                hintText: 'e.g. Hotel advance, cab to Chitkul',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('expense-amount'),
              controller: _amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text('Paid by', style: text.titleSmall),
            const SizedBox(height: 4),
            if (widget.people.isEmpty)
              TextField(
                key: const ValueKey('expense-payer'),
                controller: _newName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Name, e.g. Me'),
                onChanged: (_) => setState(() {}),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in widget.people)
                    ChoiceChip(
                      label: Text(p),
                      selected: _paidBy == p,
                      onSelected: (_) => setState(() => _paidBy = p),
                    ),
                ],
              ),
            if (widget.people.length > 1) ...[
              const SizedBox(height: 12),
              Text('For', style: text.titleSmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Everyone'),
                    selected: _for.isEmpty,
                    onSelected: (_) => setState(_for.clear),
                  ),
                  for (final p in widget.people)
                    FilterChip(
                      label: Text(p),
                      selected: _for.contains(p),
                      onSelected: (on) => setState(() {
                        on ? _for.add(p) : _for.remove(p);
                        // Everyone ticked is the same as everyone.
                        if (_for.length == widget.people.length) _for.clear();
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (widget.initial != null)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop((null,)),
                    child: const Text('Delete'),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('expense-save'),
                  onPressed: amount == null || payer == null || payer.isEmpty
                      ? null
                      : () => Navigator.of(context).pop((
                          TripExpense(
                            id:
                                widget.initial?.id ??
                                DateTime.now().microsecondsSinceEpoch
                                    .toString(),
                            label: _label.text.trim(),
                            amountInr: amount,
                            paidBy: payer,
                            sharedBy: _for.toList(),
                            createdAt:
                                widget.initial?.createdAt ?? DateTime.now(),
                          ),
                        )),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

