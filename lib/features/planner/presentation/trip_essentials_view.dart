import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/folding.dart';
import '../../places/data/place_catalog_repository.dart';
import '../../places/data/trek_catalog_repository.dart';
import '../../social/application/friends_service.dart';
import '../../social/data/social_repository.dart';
import '../../social/domain/explorer_profile.dart';
import '../../transit/data/place_lookup.dart';
import '../../transit/data/route_modes_repository.dart';
import '../../transit/data/transit_repository.dart';
import '../../transit/data/ways_there_repository.dart';
import '../../transit/domain/day_transit_advice.dart';
import '../../transit/domain/route_modes.dart';
import '../../transit/domain/ways_there.dart';
import '../../weather/data/weather_repository.dart';
import '../../weather/domain/weather_model.dart';
import '../../weather/presentation/weather_icon.dart';
import '../data/saved_trips_repository.dart';
import '../data/travel_seasons_repository.dart';
import '../domain/before_you_go.dart';
import '../domain/travel_seasons.dart';
import '../domain/trip_extras.dart';
import '../domain/trip_groups.dart';
import '../domain/trip_plan.dart';
import '../domain/trip_treks.dart';
import 'essentials_section.dart';
import 'getting_there_card.dart';
import 'meeting_up_card.dart';
import 'stays_card.dart';
import 'trip_budget_section.dart';
import 'trip_packing.dart';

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

/// The "Essentials" half of a trip's page, as a sliver: everything around the
/// days themselves. Each part shows its answer in one line and opens for the
/// rest.
class TripEssentialsView extends StatelessWidget {
  const TripEssentialsView({
    super.key,
    required this.plan,
    required this.open,
    required this.onEdit,
    required this.onStored,
  });

  final TripPlan plan;

  /// The parts that are open, kept by the page around this.
  final Set<EssentialsPart> open;

  /// A change the parent should save (it stamps and persists it).
  final ValueChanged<TripPlan> onEdit;

  /// A change that's already been saved (e.g. sharing), to show.
  final ValueChanged<TripPlan> onStored;

  @override
  Widget build(BuildContext context) {
    return EssentialsOpen(
      open: open,
      child: SliverList.list(
        children: [
          _DatesSection(plan: plan, onEdit: onEdit),
          if (plan.starters.length > 1)
            MeetingUpCard(
              key: const ValueKey(EssentialsPart.meeting),
              plan: plan,
              onEdit: onEdit,
            ),
          GettingThereCard(
            key: const ValueKey(EssentialsPart.travel),
            plan: plan,
            onEdit: onEdit,
          ),
          StaysCard(key: const ValueKey(EssentialsPart.stays), plan: plan),
          const _GroupTitle('Get ready'),
          _BeforeYouGoSection(plan: plan),
          _PackingSection(plan: plan, onEdit: onEdit),
          _TreksSection(plan: plan),
          const _GroupTitle('Money'),
          TripBudgetSection(plan: plan, onEdit: onEdit),
          WhoPaidSection(plan: plan, onEdit: onEdit),
          const _GroupTitle('Friends and tickets'),
          _TravellersSection(plan: plan, onStored: onStored),
          _BookingSection(plan: plan),
        ],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => SectionHeader(
    title: title,
    padding: const EdgeInsets.only(top: 12, bottom: 10),
  );
}

// ---------------------------------------------------------------------------
// Dates & weather
// ---------------------------------------------------------------------------

class _DatesSection extends ConsumerWidget {
  const _DatesSection({required this.plan, required this.onEdit});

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
    final dates = tripDates(plan);
    final fmt = DateFormat('EEE d MMM');
    final days = plan.daysCount;
    final firstStop = plan.days.expand((d) => d.stops).firstOrNull;
    final text = Theme.of(context).textTheme;

    return EssentialsSection(
      part: EssentialsPart.dates,
      icon: Icons.event_outlined,
      feature: FeatureTint.time,
      title: 'Dates & weather',
      line: dates == null
          ? 'Add your dates to see the weather'
          : '${fmt.format(dates.start)} – ${fmt.format(dates.end)} · '
                '$days ${days == 1 ? 'day' : 'days'}',
      children: [
        // Dates unlock the forecast and the season's packing list, so
        // they're the first thing to ask for.
        if (start == null) ...[
          const MutedText(
            'With your travel dates you see the forecast, which roads and '
            'buses are open, and what to pack.',
          ),
          const SizedBox(height: 12),
          AppButton(
            label: 'Add dates',
            icon: Icons.event_outlined,
            expand: true,
            onPressed: () => _pickDate(context),
          ),
        ] else ...[
          if (firstStop != null) ...[
            _Forecast(
              key: ValueKey(start),
              forecastKey: (
                lat: firstStop.latitude,
                lng: firstStop.longitude,
                start: start,
                days: plan.daysCount,
              ),
            ),
            const SizedBox(height: 12),
          ],
          MutedText(
            seasonNote(
              start,
              rush: !seasonAlertsForPlan(
                ref.watch(travelSeasonsProvider).value ?? const [],
                plan,
              ).any((a) => a.title == 'Year-end rush'),
              hills:
                  firstStop != null &&
                  inHills(LatLng(firstStop.latitude, firstStop.longitude)),
            ),
          ),
          // Fog, monsoon roads, heat and holiday rushes for this place and
          // these dates.
          for (final alert in seasonAlertsForPlan(
            ref.watch(travelSeasonsProvider).value ?? const [],
            plan,
          )) ...[
            const SizedBox(height: 12),
            Text(alert.title, style: text.titleSmall),
            const SizedBox(height: 2),
            Text(alert.text, style: text.bodyMedium),
          ],
          const SizedBox(height: 12),
          AppButton.secondary(
            label: 'Change dates',
            icon: Icons.edit_calendar_outlined,
            expand: true,
            onPressed: () => _pickDate(context),
          ),
        ],
      ],
    );
  }
}

class _Forecast extends ConsumerWidget {
  const _Forecast({super.key, required this.forecastKey});

  final _ForecastKey forecastKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forecast = ref.watch(_tripForecastProvider(forecastKey));
    return forecast.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(minHeight: 2),
      ),
      error: (_, _) => const MutedText('Forecast unavailable right now.'),
      data: (days) {
        if (days == null || days.isEmpty) {
          return const MutedText(
            'The forecast opens up about 16 days before the trip.',
          );
        }
        final text = Theme.of(context).textTheme;
        final colors = AppColors.of(context);
        final tint = colors.tint(FeatureTint.travel);
        // Tiles grow with the text size instead of a fixed height.
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, d) in days.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Container(
                    constraints: const BoxConstraints(minWidth: 84),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: tint.bg,
                      borderRadius: AppRadius.card,
                    ),
                    child: Column(
                      children: [
                        Text(
                          DateFormat('EEE d').format(d.date),
                          style: text.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        Icon(
                          weatherIcon(d.weatherCode),
                          color: tint.fg,
                          semanticLabel: d.conditionDescription,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${d.maxTemp.round()}° / ${d.minTemp.round()}°',
                          style: text.titleSmall,
                        ),
                        if (d.rainChance != null)
                          Text(
                            '${d.rainChance}% '
                            '${isSnowCode(d.weatherCode) ? 'snow' : 'rain'}',
                            style: text.bodySmall,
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

class _TravellersSection extends ConsumerWidget {
  const _TravellersSection({required this.plan, required this.onStored});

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
      body = const MutedText(
        'Sign in (on the Me tab) to back up this trip and plan it together '
        'with a friend.',
      );
    } else if (!plan.isShared) {
      body = const MutedText(
        'Share this trip with the friends you are travelling with. Everyone '
        'can edit stops, dates and the packing list.',
      );
    } else {
      final members = ref.watch(
        _tripMembersProvider(plan.memberUids.join(',')),
      );
      body = members.when(
        loading: () => const LinearProgressIndicator(minHeight: 2),
        error: (_, _) =>
            MutedText('${plan.memberUids.length} travellers'),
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

    return EssentialsSection(
      part: EssentialsPart.people,
      icon: Icons.group_outlined,
      feature: FeatureTint.passport,
      title: 'Plan it with friends',
      line: plan.isShared
          ? '${plan.memberUids.length} people can edit this trip'
          : 'Only you can see this trip',
      children: [
        body,
        if (isOwner) ...[
          const SizedBox(height: 12),
          AppButton.secondary(
            label: plan.isShared ? 'Add or remove people' : 'Choose friends',
            icon: Icons.person_add_alt_1_outlined,
            expand: true,
            onPressed: () => _share(context, ref, myUid),
          ),
        ],
      ],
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
            const MutedText('Friends you pick can see and edit this trip.'),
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
                            const MutedText(
                              'No friends yet. Add your travel buddy first, '
                              'then share the trip.',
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
// Packing
// ---------------------------------------------------------------------------

class _PackingSection extends ConsumerWidget {
  const _PackingSection({required this.plan, required this.onEdit});

  final TripPlan plan;
  final ValueChanged<TripPlan> onEdit;

  void _toggle(String item, bool checked) {
    final next = {...plan.packingChecked};
    checked ? next.add(item) : next.remove(item);
    onEdit(plan.copyWith(packingChecked: next.toList()));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = watchPackingList(ref, plan);
    final all = sections.expand((s) => s.items).toList();
    final done = all.where(plan.packingChecked.contains).length;

    return EssentialsSection(
      part: EssentialsPart.packing,
      icon: Icons.luggage_outlined,
      feature: FeatureTint.memories,
      title: 'Packing',
      line: done == all.length
          ? 'All packed'
          : '$done of ${all.length} packed',
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: all.isEmpty ? 0 : done / all.length,
            minHeight: 8,
          ),
        ),
        const SizedBox(height: 4),
        for (final section in sections)
          FoldingRow(
            icon: section.icon,
            title: section.title,
            line:
                '${section.items.where(plan.packingChecked.contains).length} '
                'of ${section.items.length} packed',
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
      ],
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

class _BookingSection extends ConsumerWidget {
  const _BookingSection({required this.plan});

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
    return EssentialsSection(
      part: EssentialsPart.booking,
      icon: Icons.confirmation_number_outlined,
      feature: FeatureTint.travel,
      title: 'Book tickets and stays',
      line: 'Links to the booking sites',
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: MutedText(
            'You book and pay on their own sites. Tabi never takes money.',
          ),
        ),
        for (final link in bookingLinksFor(
          plan,
          himachal: himachal,
          modes: modes,
        ))
          AppListTile(
            leading: Icon(
              link.icon,
              color: AppColors.of(context).tint(FeatureTint.travel).fg,
            ),
            title: link.label,
            subtitle: link.subtitle,
            trailing: Icon(
              Icons.open_in_new_rounded,
              size: 18,
              color: AppColors.of(context).textSecondary,
            ),
            onTap: () => _open(context, link.url),
          ),
      ],
    );
  }
}

/// "Before you go": permits and documents, cash, phone signal, roads in
/// winter and altitude, from the trip's towns and verified places.
class _BeforeYouGoSection extends ConsumerWidget {
  const _BeforeYouGoSection({required this.plan});

  final TripPlan plan;

  static IconData _icon(String title) => switch (title) {
    'Permits & documents' => Icons.badge_outlined,
    'Book ahead' => Icons.confirmation_number_outlined,
    'Steps & access' => Icons.accessible_rounded,
    'Cash' => Icons.payments_outlined,
    'Phone signal' => Icons.signal_cellular_alt_rounded,
    'Roads & season' => Icons.ac_unit_rounded,
    'Altitude' => Icons.terrain_rounded,
    _ => Icons.savings_outlined,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(transitIndexProvider).value;
    final catalog = ref.watch(placeCatalogProvider).value;
    final sections = beforeYouGo(
      plan,
      index: index,
      catalog: catalog,
      areas: ref.watch(travelAreasProvider).value,
      at: destinationOf(
        plan,
        ref.watch(townAtProvider(plan.destination)).value,
      )?.at,
    );
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return EssentialsSection(
      part: EssentialsPart.beforeYouGo,
      icon: Icons.fact_check_outlined,
      feature: FeatureTint.safety,
      title: 'Before you go',
      line: sections.map((s) => s.title).join(', '),
      children: [
        for (final (i, section) in sections.indexed) ...[
          if (i > 0) const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                _icon(section.title),
                size: 22,
                color: colors.tint(FeatureTint.safety).fg,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(section.title, style: text.titleSmall),
                    for (final item in section.items)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(item, style: text.bodyMedium),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Treks that start near the trip's towns, from the bundled data: how far,
/// how high, how hard, the season and whether to take a guide. Hidden when
/// none are near.
class _TreksSection extends ConsumerWidget {
  const _TreksSection({required this.plan});

  final TripPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(trekCatalogProvider).value;
    final index = ref.watch(transitIndexProvider).value;
    if (catalog == null) return const SizedBox.shrink();
    final fits = treksForPlan(plan, catalog, index);
    if (fits.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return EssentialsSection(
      key: const ValueKey('treks-card'),
      part: EssentialsPart.treks,
      icon: Icons.hiking_outlined,
      feature: FeatureTint.map,
      title: 'Treks nearby',
      line: fits.length == 1 ? fits.single.trek.name : '${fits.length} treks',
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      children: [
        for (final fit in fits)
          FoldingRow(
            key: ValueKey('trek-${fit.trek.id}'),
            title: fit.trek.name,
            line: '${fit.trek.difficulty.label} · ${fit.trek.summary}',
            children: [
              for (final note in fit.notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: AppColors.of(context).warning,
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
                padding: const EdgeInsets.only(top: 6),
                child: MutedText(
                  'Approximate, from ${fit.trek.source}. '
                  '${catalog.disclaimer ?? ''}',
                  small: true,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
