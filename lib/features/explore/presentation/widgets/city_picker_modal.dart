import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_components.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/components.dart';
import '../../../../core/theme/scenery.dart';
import '../../../../core/ui/cached_photo.dart';
import '../../../transit/data/ways_there_repository.dart';
import '../../../transit/domain/travel_areas.dart';
import '../../data/city_repository.dart';
import '../../domain/city.dart';
import '../city_vibes.dart';

/// Every place the app has a page for, to pick one. On Home the choice
/// becomes the place Home shows; with [forTrip] it's only handed back, so
/// planning a trip to Goa doesn't move Home there.
Future<City?> showCityPickerModal(
  BuildContext context, {
  bool forTrip = false,
}) => showModalBottomSheet<City>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => CityPickerSheet(forTrip: forTrip),
);

class CityPickerSheet extends ConsumerStatefulWidget {
  const CityPickerSheet({super.key, this.forTrip = false});

  final bool forTrip;

  @override
  ConsumerState<CityPickerSheet> createState() => _CityPickerSheetState();
}

class _CityPickerSheetState extends ConsumerState<CityPickerSheet> {
  final TextEditingController _search = TextEditingController();
  List<City>? _cities;
  CityVibe? _vibe;

  @override
  void initState() {
    super.initState();
    _load();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final all = await ref.read(cityRepositoryProvider).getCities();
    if (mounted) setState(() => _cities = all);
  }

  List<City> get _shown {
    final words = _search.text.trim().toLowerCase();
    return [
      for (final c in _cities ?? const <City>[])
        if ((_vibe == null || _vibe!.categories.contains(c.category)) &&
            (words.isEmpty ||
                c.name.toLowerCase().contains(words) ||
                c.state.toLowerCase().contains(words) ||
                prettyCityCategory(c.category).toLowerCase().contains(words)))
          c,
    ];
  }

  void _pick(City city) {
    if (!widget.forTrip) ref.read(selectedCityProvider.notifier).select(city);
    Navigator.of(context).pop(city);
  }

  void _useMyLocation() {
    ref.read(selectedCityProvider.notifier).clear();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    final shown = _shown;
    final areas = ref.watch(travelAreasProvider).value ?? TravelAreas.empty;
    final chosen = widget.forTrip ? null : ref.watch(selectedCityProvider)?.id;
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height: media.size.height * 0.86,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Semantics(
                header: true,
                child: Text(
                  widget.forTrip ? 'Where to?' : 'Look around another place',
                  style: text.headlineSmall,
                ),
              ),
            ),
            if (!widget.forTrip)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: AppButton.tertiary(
                  icon: Icons.my_location_rounded,
                  label: 'Use my location',
                  onPressed: _useMyLocation,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'City or state, e.g. Goa',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          tooltip: 'Clear',
                          onPressed: _search.clear,
                        ),
                ),
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: cityVibes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ChoiceChip(
                  avatar: Icon(cityVibes[i].icon, size: 18),
                  label: Text(cityVibes[i].label),
                  selected: _vibe == cityVibes[i],
                  showCheckmark: false,
                  // A second tap shows everything again.
                  onSelected: (on) =>
                      setState(() => _vibe = on ? cityVibes[i] : null),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: _cities == null
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: EmptyStateCard(
                        icon: Icons.travel_explore_rounded,
                        feature: FeatureTint.explore,
                        title: 'Not in this list',
                        message: widget.forTrip
                            ? 'Go back and type the name: a trip can be '
                                  'planned to any place in India.'
                            : 'Search on Home finds any town or village.',
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.only(
                        bottom: 16 + media.padding.bottom,
                      ),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => _CityRow(
                        city: shown[i],
                        note: areas.seasonNote(
                          shown[i].location,
                          DateTime.now(),
                        ),
                        selected: shown[i].id == chosen,
                        onTap: () => _pick(shown[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CityRow extends StatelessWidget {
  const _CityRow({
    required this.city,
    required this.selected,
    required this.onTap,
    this.note,
  });

  final City city;
  final String? note;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: SizedBox.square(
                  dimension: 64,
                  child: AppPhoto(photoAtWidth(city.imageUrl, 330)),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(city.name, style: text.titleMedium),
                    Text(
                      '${city.state} · ${prettyCityCategory(city.category)}',
                      style: text.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note!,
                        style: text.labelMedium?.copyWith(
                          color: colors.warning,
                        ),
                      ),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
