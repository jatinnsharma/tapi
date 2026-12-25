import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../social/application/friends_service.dart';
import '../../social/data/social_repository.dart';
import '../../social/domain/explorer_profile.dart';
import '../../weather/data/weather_repository.dart';
import '../../weather/domain/weather_model.dart';
import '../data/saved_trips_repository.dart';
import '../data/travel_seasons_repository.dart';
import '../domain/travel_seasons.dart';
import '../domain/trip_extras.dart';
import '../domain/trip_plan.dart';
import '../domain/planner_input.dart';
import '../../../core/theme/app_components.dart';
import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/domain/route_modes.dart';
import '../../transit/domain/day_transit_advice.dart';
import 'getting_there_card.dart';
import 'stays_card.dart';
import '../../places/data/place_catalog_repository.dart';
import '../domain/before_you_go.dart';
import '../domain/trip_treks.dart';
import '../../transit/data/local_rentals_repository.dart';
import '../../places/data/trek_catalog_repository.dart';

import 'package:go_router/go_router.dart';

typedef _ForecastKey = ({double lat, double lng, DateTime start, int days});

final _tripForecastProvider = FutureProvider.autoDispose
    .family<List<DailyForecast>?, _ForecastKey>((ref, key) {
      return ref
          .read(weatherRepositoryProvider)
          .getDailyForecast(key.lat, key.lng, start: key.start, days: key.days);
    });

/// Profiles of a shared trip's members, keyed by their uids joined with ','.
final _tripMembersProvider = FutureProvider.autoDispose
    .family<List<ExplorerProfile>, String>((ref, uidsKey) async {
      final social = ref.read(socialRepositoryProvider);
      final profiles = await Future.wait(
        uidsKey.split(',').where((u) => u.isNotEmpty).map((uid) async {
          try {
            return await social.getProfile(uid);
          } catch (_) {
            return null;
          }
        }),
      );
      return [for (final p in profiles) ?p];
    });

/// The "Essentials" tab of an itinerary: dates and forecast, who's going,
/// budget, packing checklist and booking links.
class TripEssentialsView extends ConsumerWidget {
  const TripEssentialsView({
    super.key,
    required this.plan,
    required this.onEdit,
    required this.onStored,
    this.header,
  });

  final TripPlan plan;

  /// Shown first and scrolls away with the rest (the trip's summary).
  final Widget? header;

  /// A change the parent should save (it stamps and persists it).
  final ValueChanged<TripPlan> onEdit;

  /// A change that's already been saved (e.g. sharing), to show.
  final ValueChanged<TripPlan> onStored;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (header case final h?) ...[h, const SizedBox(height: 14)],
        _DatesCard(plan: plan, onEdit: onEdit),
        const SizedBox(height: 14),
        GettingThereCard(plan: plan, onEdit: onEdit),
        const SizedBox(height: 14),
        StaysCard(plan: plan),
        const SizedBox(height: 14),
        _BeforeYouGoCard(plan: plan),
        const SizedBox(height: 14),
        _TreksCard(plan: plan),
        _TravellersCard(plan: plan, onStored: onStored),
        const SizedBox(height: 14),
        _BudgetCard(plan: plan, onEdit: onEdit),
        const SizedBox(height: 14),
        _MoneyCard(plan: plan, onEdit: onEdit),
        const SizedBox(height: 14),
        _PackingCard(plan: plan, onEdit: onEdit),
        const SizedBox(height: 14),
        _BookingCard(plan: plan),
      ],
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.icon, this.title, {this.trailing});

  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        ?trailing,
      ],
    );
  }
}

const _mutedStyle = TextStyle(color: AppTheme.inkMuted, height: 1.35);

// ---------------------------------------------------------------------------
// Dates & weather
// ---------------------------------------------------------------------------

class _DatesCard extends ConsumerWidget {
  const _DatesCard({required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  Future<void> _pickDate(BuildContext context) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: plan.startDate != null && !plan.startDate!.isBefore(today)
          ? plan.startDate!
          : today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 730)),
      helpText: 'First day of the trip',
    );
    if (picked != null) onEdit(plan.copyWith(startDate: picked));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final start = plan.startDate;
    final fmt = DateFormat('EEE, d MMM');
    final firstStop = plan.days
        .expand((d) => d.stops)
        .cast<TripStop?>()
        .firstWhere((_) => true, orElse: () => null);

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(
            Icons.event_outlined,
            'Dates & weather',
            trailing: start == null
                ? null
                : AppButton.tertiary(
                    label: 'Change',
                    onPressed: () => _pickDate(context),
                  ),
          ),
          const SizedBox(height: 6),
          // Dates unlock the forecast and the season's packing list, so
          // they're the first thing to ask for.
          if (start == null) ...[
            const Text(
              'Add your travel dates to see the forecast and a packing list '
              'for the season.',
              style: _mutedStyle,
            ),
            const SizedBox(height: 12),
            AppButton(
              label: 'Add dates',
              icon: Icons.event_outlined,
              onPressed: () => _pickDate(context),
            ),
          ] else ...[
            Text(
              '${fmt.format(start)} – ${fmt.format(start.add(Duration(days: plan.daysCount - 1)))}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(seasonNote(start), style: _mutedStyle),
            // Fog, monsoon roads, heat and holiday rushes for this place and
            // these dates.
            for (final alert in seasonAlertsForPlan(
              ref.watch(travelSeasonsProvider).value ?? const [],
              plan,
            )) ...[
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${alert.title}: ',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: alert.text),
                  ],
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            if (firstStop != null) ...[
              const SizedBox(height: 10),
              _Forecast(
                key: ValueKey(start),
                forecastKey: (
                  lat: firstStop.latitude,
                  lng: firstStop.longitude,
                  start: start,
                  days: plan.daysCount,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _Forecast extends ConsumerWidget {
  const _Forecast({super.key, required this.forecastKey});

  final _ForecastKey forecastKey;

  IconData _icon(int code) {
    if (code == 0) return Icons.wb_sunny_outlined;
    if (code <= 3) return Icons.cloud_queue;
    if (code == 45 || code == 48) return Icons.foggy;
    if (code >= 95) return Icons.thunderstorm_outlined;
    if (isSnowCode(code)) return Icons.ac_unit;
    return Icons.water_drop_outlined;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forecast = ref.watch(_tripForecastProvider(forecastKey));
    return forecast.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(minHeight: 2),
      ),
      error: (_, _) =>
          const Text('Forecast unavailable right now.', style: _mutedStyle),
      data: (days) {
        if (days == null || days.isEmpty) {
          return const Text(
            'The forecast opens up about 16 days before the trip.',
            style: _mutedStyle,
          );
        }
        final text = Theme.of(context).textTheme;
        final colors = AppColors.of(context);
        // Tiles grow with the text size instead of a fixed height.
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, d) in days.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Container(
                    constraints: const BoxConstraints(minWidth: 84),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          DateFormat('EEE d').format(d.date),
                          style: text.labelMedium,
                        ),
                        const SizedBox(height: 4),
                        Icon(
                          _icon(d.weatherCode),
                          color: Theme.of(context).colorScheme.primary,
                          semanticLabel: d.conditionDescription,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${d.maxTemp.round()}° / ${d.minTemp.round()}°',
                          style: text.labelLarge,
                        ),
                        if (d.rainChance != null)
                          Text(
                            '${d.rainChance}% '
                            '${isSnowCode(d.weatherCode) ? 'snow' : 'rain'}',
                            style: text.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Travelling together
// ---------------------------------------------------------------------------

class _TravellersCard extends ConsumerWidget {
  const _TravellersCard({required this.plan, required this.onStored});

  final TripPlan plan;
  final ValueChanged<TripPlan> onStored;

  Future<void> _share(BuildContext context, WidgetRef ref, String myUid) async {
    final chosen = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FriendPicker(
        initial: plan.memberUids.where((u) => u != myUid).toSet(),
      ),
    );
    if (chosen == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final stored = await ref
          .read(savedTripsListProvider.notifier)
          .setMembers(plan, chosen);
      onStored(stored);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            chosen.isEmpty
                ? 'Trip is now just yours'
                : 'Shared with ${chosen.length} friend${chosen.length == 1 ? '' : 's'}. You can both edit it.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is StateError ? e.message : 'Could not share the trip. Check your connection and try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final myUid = ref.watch(tripSyncUidProvider);
    final isOwner = myUid != null && plan.isOwnedBy(myUid);

    final Widget body;
    if (myUid == null) {
      body = const Text(
        'Sign in to back up this trip and plan it together with a friend.',
        style: _mutedStyle,
      );
    } else if (!plan.isShared) {
      body = const Text(
        'Share this trip with the friends you are travelling with. Everyone can edit stops, dates and the packing list.',
        style: _mutedStyle,
      );
    } else {
      final members = ref.watch(
        _tripMembersProvider(plan.memberUids.join(',')),
      );
      body = members.when(
        loading: () => const LinearProgressIndicator(minHeight: 2),
        error: (_, _) =>
            Text('${plan.memberUids.length} travellers', style: _mutedStyle),
        data: (profiles) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in profiles)
              Chip(
                avatar: AppAvatar(
                  initial: p.displayName.isEmpty
                      ? '?'
                      : p.displayName[0].toUpperCase(),
                  size: 24,
                ),
                label: Text(
                  '${p.uid == myUid ? 'You' : p.displayName}'
                  '${p.uid == plan.ownerUid ? ' · planner' : ''}',
                ),
              ),
          ],
        ),
      );
    }

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(
            Icons.group_outlined,
            'Travelling together',
            trailing: isOwner
                ? TextButton.icon(
                    icon: const Icon(Icons.person_add_alt, size: 18),
                    label: Text(plan.isShared ? 'Edit' : 'Share'),
                    onPressed: () => _share(context, ref, myUid),
                  )
                : null,
          ),
          const SizedBox(height: 6),
          body,
        ],
      ),
    );
  }
}

class _FriendPicker extends ConsumerStatefulWidget {
  const _FriendPicker({required this.initial});

  final Set<String> initial;

  @override
  ConsumerState<_FriendPicker> createState() => _FriendPickerState();
}

class _FriendPickerState extends ConsumerState<_FriendPicker> {
  late final Set<String> _selected = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final friends = ref.watch(acceptedFriendsProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Who is coming along?',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            const Text(
              'Friends you pick can see and edit this trip.',
              style: _mutedStyle,
            ),
            const SizedBox(height: 8),
            Flexible(
              child: friends.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Could not load your friends.'),
                ),
                data: (list) => list.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'No friends yet. Add your travel buddy first, '
                              'then share the trip.',
                              style: _mutedStyle,
                            ),
                            const SizedBox(height: 8),
                            AppButton.secondary(
                              label: 'Find friends',
                              icon: Icons.person_add_alt_1_outlined,
                              onPressed: () {
                                Navigator.of(context).pop();
                                context.push('/social');
                              },
                            ),
                          ],
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final f in list)
                            CheckboxListTile(
                              value: _selected.contains(f.uid),
                              onChanged: (v) => setState(() {
                                v == true
                                    ? _selected.add(f.uid)
                                    : _selected.remove(f.uid);
                              }),
                              secondary: AppAvatar(
                                initial: f.displayName.isEmpty
                                    ? '?'
                                    : f.displayName[0].toUpperCase(),
                                size: 36,
                              ),
                              title: Text(f.displayName),
                            ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 8),
            AppButton(
              label: 'Save',
              expand: true,
              onPressed: () => Navigator.of(context).pop(_selected.toList()),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Budget
// ---------------------------------------------------------------------------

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

class _BudgetCard extends ConsumerWidget {
  const _BudgetCard({required this.plan, required this.onEdit});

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

  /// Asks for the ₹ budget per person (empty removes it).
  Future<void> _editTarget(BuildContext context) async {
    final ctrl = TextEditingController(
      text: plan.budgetPerPersonInr?.toString() ?? '',
    );
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Budget per person'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            prefixText: '₹ ',
            hintText: 'e.g. 8000, travel included',
          ),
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
    if (value == null) return;
    final inr = int.tryParse(value.replaceAll(RegExp(r'[^0-9]'), ''));
    onEdit(
      inr == null || inr == 0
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

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(
            Icons.account_balance_wallet_outlined,
            'Budget estimate · ${plan.budget.label}',
          ),
          const SizedBox(height: 8),
          // Change the level here: the estimate, the train class and the
          // stays follow at once, without planning the trip again.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final level in TripBudget.values)
                ChoiceChip(
                  label: Text(level.label),
                  selected: plan.budget == level,
                  onSelected: (_) => onEdit(plan.copyWith(budget: level)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.budgetPerPersonInr == null
                      ? 'Your budget per person: not set'
                      : 'Your budget per person: '
                            '${formatRupees(plan.budgetPerPersonInr!)}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: () => _editTarget(context),
                child: Text(plan.budgetPerPersonInr == null ? 'Set' : 'Change'),
              ),
            ],
          ),
          if (estimate.targetNote case final note?)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(note, style: Theme.of(context).textTheme.bodyMedium),
            ),
          Row(
            children: [
              Text('Travellers', style: Theme.of(context).textTheme.bodyLarge),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                tooltip: 'Fewer travellers',
                onPressed: people > 1
                    ? () => onEdit(plan.copyWith(travellers: people - 1))
                    : null,
              ),
              Text('$people', style: Theme.of(context).textTheme.titleMedium),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                tooltip: 'More travellers',
                onPressed: people < 20
                    ? () => onEdit(plan.copyWith(travellers: people + 1))
                    : null,
              ),
            ],
          ),
          if (plan.childAges.isNotEmpty || plan.seniors > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                [
                  '${plan.adults} adult${plan.adults == 1 ? '' : 's'}',
                  if (plan.childAges.isNotEmpty)
                    '${plan.childAges.length} '
                        '${plan.childAges.length == 1 ? 'child' : 'children'} '
                        '(${plan.childAges.map((a) => a == 0 ? 'under 1' : '$a').join(', ')})',
                  if (plan.seniors > 0) '${plan.seniors} aged 60+',
                ].join(' · '),
                style: _mutedStyle,
              ),
            ),
          // People to a room: three or four is cheaper per head.
          if (estimate.nights > 0 &&
              !(plan.tourPackage?.covers.contains(TourCovers.stay) ?? false))
            Row(
              children: [
                Text('To a room', style: Theme.of(context).textTheme.bodyLarge),
                const Spacer(),
                for (final n in const [2, 3, 4])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text('$n'),
                      selected: plan.peoplePerRoom == n,
                      onSelected: (_) =>
                          onEdit(plan.copyWith(roomSharing: n)),
                    ),
                  ),
              ],
            ),
          // A group tour: what it costs and covers, so the rest is what's
          // left to pay; and how it compares with going on your own.
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('tour-package'),
              icon: const Icon(Icons.card_travel_outlined),
              label: Text(
                plan.tourPackage == null
                    ? 'Going with a group tour? Compare it'
                    : 'Change the tour',
              ),
              onPressed: () => _editTour(context),
            ),
          ),
          // Their own car: fuel from the mileage and price they give,
          // tolls and parking.
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('own-car'),
              icon: const Icon(Icons.directions_car_outlined),
              label: Text(
                plan.ownCar == null
                    ? 'Going in your own car? Add fuel, tolls, parking'
                    : 'Change car costs',
              ),
              onPressed: () => _editCar(context, suggestedKm),
            ),
          ),
          for (final MapEntry(key: id, value: town) in rentalTowns.entries)
            if (rentals?.forTown(id) case final hire?)
              Padding(
                key: ValueKey('rental-$id'),
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hire a scooter in ${town.name} instead of cabs?',
                      style: text.bodyMedium,
                    ),
                    const SizedBox(height: 4),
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
                    const SizedBox(height: 4),
                    Text(
                      [
                        ...hire.notes,
                        ?rentals?.disclaimer,
                        'Approximate, from ${hire.source}.',
                      ].join(' '),
                      style: _mutedStyle,
                    ),
                  ],
                ),
              ),
          if (tourVsDiy(plan) case final cmp?)
            Container(
              key: const ValueKey('tour-vs-diy'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Per person',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'With the tour: ${formatRupees(cmp.tour.$1)} – '
                    '${formatRupees(cmp.tour.$2)} (tour + tax + what it '
                    'leaves out)',
                  ),
                  Text(
                    'On your own: ${formatRupees(cmp.diy.$1)} – '
                    '${formatRupees(cmp.diy.$2)}'
                    '${cmp.diyHasTravel ? '' : ' + getting there'}',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tourVerdict(cmp),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          for (final line in estimate.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(line.icon, size: 18, color: AppTheme.inkMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      line.label,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    '${formatRupees(line.low)} – ${formatRupees(line.high)}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.extraPerPersonInr == null
                      ? 'Shopping & personal: not added'
                      : 'Shopping & personal: '
                            '${formatRupees(plan.extraPerPersonInr!)} each',
                  style: _mutedStyle,
                ),
              ),
              TextButton(
                key: const ValueKey('budget-extra'),
                onPressed: () => _editExtra(context),
                child: Text(plan.extraPerPersonInr == null ? 'Add' : 'Change'),
              ),
            ],
          ),
          if (estimate.carCostsMissing)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                "Add your car's mileage and the fuel price to see the fuel "
                'cost.',
                style: _mutedStyle,
              ),
            ),
          const Divider(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Text(
                '${formatRupees(estimate.low)} – ${formatRupees(estimate.high)}',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
          if (people > 1)
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${formatRupees(estimate.perPersonLow)} – ${formatRupees(estimate.perPersonHigh)} per person',
                style: _mutedStyle,
              ),
            ),
          if (estimate.days > 1)
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                key: const ValueKey('budget-per-day'),
                'About ${formatRupees(estimate.perPersonPerDayLow)} – '
                '${formatRupees(estimate.perPersonPerDayHigh)} a day per person',
                style: _mutedStyle,
              ),
            ),
          const SizedBox(height: 10),
          // Money kept aside for a missed bus, a closed road or a doctor:
          // shown on top of the total, so the lines stay what things cost.
          Row(
            children: [
              Expanded(
                child: Text('Keep aside for surprises', style: text.bodyMedium),
              ),
              for (final pct in const [0, 10, 15])
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    key: ValueKey('buffer-$pct'),
                    label: Text(pct == 0 ? 'None' : '$pct%'),
                    selected: estimate.bufferPercent == pct,
                    onSelected: (_) =>
                        onEdit(plan.copyWith(bufferPercent: pct)),
                  ),
                ),
            ],
          ),
          if (estimate.bufferPercent > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Plan for, with ${estimate.bufferPercent}% aside',
                      style: text.titleSmall,
                    ),
                  ),
                  Text(
                    key: const ValueKey('budget-with-buffer'),
                    '${formatRupees(estimate.withBufferLow)} – '
                    '${formatRupees(estimate.withBufferHigh)}',
                    style: text.titleSmall,
                  ),
                ],
              ),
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
          const SizedBox(height: 8),
          Text(
            'Rough estimate for '
            '${estimate.nights == 0 ? 'a day trip' : '${estimate.nights} night${estimate.nights == 1 ? '' : 's'}'}'
            ' at typical prices. '
            '$travelNote',
            style: _mutedStyle,
          ),
        ],
      ),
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
            Wrap(
              spacing: 8,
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Meals included: $_meals',
                    style: text.bodyLarge,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  tooltip: 'Fewer meals',
                  onPressed: _meals > 0
                      ? () => setState(() => _meals--)
                      : null,
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'More meals',
                  onPressed: _meals < 60
                      ? () => setState(() => _meals++)
                      : null,
                ),
              ],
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Cars: $_cars',
                    style: text.bodyLarge,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  tooltip: 'Fewer cars',
                  onPressed: _cars > 1 ? () => setState(() => _cars--) : null,
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'More cars',
                  onPressed: _cars < 10 ? () => setState(() => _cars++) : null,
                ),
              ],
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

// ---------------------------------------------------------------------------
// Who paid what
// ---------------------------------------------------------------------------

/// What the group has actually paid on the trip, by whom, and the fewest
/// payments that square everyone up at the end.
class _MoneyCard extends StatelessWidget {
  const _MoneyCard({required this.plan, required this.onEdit});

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
    return SoftCard(
      key: const ValueKey('money-card'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardTitle(Icons.payments_outlined, 'Who paid what'),
          const SizedBox(height: 4),
          Text(
            people.length < 2
                ? 'Add who is going, then each payment as it happens '
                      '(hotel advance, cab, dinner). Tabi works out who owes '
                      'whom.'
                : 'Each payment is shared equally unless you pick who it '
                      'was for.',
            style: _mutedStyle,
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
                dense: true,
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
            const Divider(height: 16),
            Row(
              children: [
                Expanded(child: Text('Spent so far', style: text.titleSmall)),
                Text(
                  key: const ValueKey('money-spent'),
                  formatRupees(spent),
                  style: text.titleSmall,
                ),
              ],
            ),
            Text(
              spent > estimate.withBufferHigh
                  ? 'More than the estimate (${formatRupees(estimate.withBufferHigh)} at most).'
                  : spent >= estimate.low
                  ? 'Within the estimate of ${formatRupees(estimate.low)} – '
                        '${formatRupees(estimate.high)}.'
                  : 'About ${formatRupees(estimate.low - spent)} – '
                        '${formatRupees(estimate.high - spent)} left of the '
                        'estimate.',
              style: _mutedStyle,
            ),
            const SizedBox(height: 8),
            Text('To settle up', style: text.titleSmall),
            if (settle.isEmpty)
              const Text('Everyone is square.')
            else
              for (final t in settle)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${t.from} pays ${t.to} ${formatRupees(t.amountInr)}',
                  ),
                ),
          ],
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('money-add-expense'),
              icon: const Icon(Icons.add),
              label: const Text('Add a payment'),
              onPressed: () => _editExpense(context),
            ),
          ),
        ],
      ),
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

// ---------------------------------------------------------------------------
// Packing
// ---------------------------------------------------------------------------

class _PackingCard extends ConsumerWidget {
  const _PackingCard({required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  void _toggle(String item, bool checked) {
    final next = {...plan.packingChecked};
    checked ? next.add(item) : next.remove(item);
    onEdit(plan.copyWith(packingChecked: next.toList()));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(transitIndexProvider).value;
    final catalog = ref.watch(placeCatalogProvider).value;
    final sections = packingListFor(
      plan,
      maxAltitudeM: maxAltitudeOf(plan, index: index, catalog: catalog),
    );
    final all = sections.expand((s) => s.items).toList();
    final done = all.where(plan.packingChecked.contains).length;

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(
            Icons.luggage_outlined,
            'Packing checklist',
            trailing: Text('$done / ${all.length}', style: _mutedStyle),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: all.isEmpty ? 0 : done / all.length,
              minHeight: 6,
              backgroundColor: AppTheme.sage.withValues(alpha: 0.4),
              color: AppTheme.primary,
            ),
          ),
          for (final section in sections)
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: Icon(section.icon, color: AppTheme.inkMuted, size: 20),
                title: Text(
                  section.title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                subtitle: Text(
                  '${section.items.where(plan.packingChecked.contains).length} of ${section.items.length} packed',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.of(context).textSecondary),
                ),
                children: [
                  for (final item in section.items)
                    // Full 48 px rows: easy to tick while packing.
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: plan.packingChecked.contains(item),
                      onChanged: (v) => _toggle(item, v ?? false),
                      title: Text(item),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Booking links
// ---------------------------------------------------------------------------

/// The ways that really reach the trip's destination: from the starting
/// city on the travel date when known, else whatever reaches the place at
/// all. Null (every link) while loading or for a place not in the table.
List<TransportMode>? _modesFor(WidgetRef ref, TripPlan plan) {
  final catalog = ref.watch(routeModesCatalogProvider).value;
  if (catalog == null) return null;
  final from = plan.travelingFrom;
  if (from != null && from.trim().isNotEmpty) {
    final modes = ref
        .watch(
          travelModesProvider((
            from: from,
            to: plan.destination,
            day: plan.startDate,
            budget: plan.budget,
          )),
        )
        .value;
    if (modes != null) return modes.modes;
  }
  return reachableModes(catalog, plan.destination, day: plan.startDate);
}

class _BookingCard extends ConsumerWidget {
  const _BookingCard({required this.plan});

  final TripPlan plan;

  Future<void> _open(BuildContext context, Uri url) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the link.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(transitIndexProvider).value;
    final himachal = index != null &&
        (transitBaseFor(plan, index)?.region == 'Himachal Pradesh');
    final modes = _modesFor(ref, plan);
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardTitle(
            Icons.confirmation_number_outlined,
            'Book stays & travel',
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Opens public booking sites. Nothing is booked from the app.',
              style: _mutedStyle,
            ),
          ),
          for (final link in bookingLinksFor(
            plan,
            himachal: himachal,
            modes: modes,
          ))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(link.icon, color: AppTheme.primary),
              title: Text(
                link.label,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                link.subtitle,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => _open(context, link.url),
            ),
        ],
      ),
    );
  }
}

/// "Before you go": permits and documents, cash, phone signal, roads in
/// winter and altitude, from the trip's towns and verified places.
class _BeforeYouGoCard extends ConsumerWidget {
  const _BeforeYouGoCard({required this.plan});

  final TripPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(transitIndexProvider).value;
    final catalog = ref.watch(placeCatalogProvider).value;
    final sections = beforeYouGo(plan, index: index, catalog: catalog);
    final textTheme = Theme.of(context).textTheme;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardTitle(Icons.fact_check_outlined, 'Before you go'),
          for (final section in sections) ...[
            const SizedBox(height: 10),
            Text(section.title, style: textTheme.titleSmall),
            for (final item in section.items)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $item', style: _mutedStyle),
              ),
          ],
        ],
      ),
    );
  }
}

/// Treks that start near the trip's towns, from the bundled data: how far,
/// how high, how hard, the season and whether to take a guide. Hidden when
/// none are near.
class _TreksCard extends ConsumerWidget {
  const _TreksCard({required this.plan});

  final TripPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(trekCatalogProvider).value;
    final index = ref.watch(transitIndexProvider).value;
    if (catalog == null) return const SizedBox.shrink();
    final fits = treksForPlan(plan, catalog, index);
    if (fits.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SoftCard(
        key: const ValueKey('treks-card'),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(Icons.hiking_outlined, 'Treks nearby'),
            for (final fit in fits)
              Builder(
                builder: (context) => ExpansionTile(
                  key: ValueKey('trek-${fit.trek.id}'),
                  // No lines above and below when open.
                  shape: const Border(),
                  collapsedShape: const Border(),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  title: Text(fit.trek.name, style: text.titleSmall),
                  subtitle: Text(
                    '${fit.trek.difficulty.label} · ${fit.trek.summary}',
                    style: _mutedStyle,
                  ),
                  children: [
                    for (final note in fit.notes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 16,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            const SizedBox(width: 6),
                            Expanded(child: Text(note, style: text.bodyMedium)),
                          ],
                        ),
                      ),
                    Text('Starts: ${fit.trek.start}', style: text.bodyMedium),
                    if (fit.trek.startAltitudeM case final from?)
                      Text(
                        'From about $from m to ${fit.trek.maxAltitudeM} m',
                        style: text.bodyMedium,
                      ),
                    Text(fit.trek.guide.label, style: text.bodyMedium),
                    if (fit.trek.stay case final stay?)
                      Text(stay, style: text.bodyMedium),
                    if (fit.trek.tip case final tip?)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(tip, style: text.bodyMedium),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Approximate, from ${fit.trek.source}. '
                        '${catalog.disclaimer ?? ''}',
                        style: _mutedStyle,
                      ),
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

