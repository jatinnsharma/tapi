import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../explore/data/city_repository.dart';
import '../../explore/domain/city.dart';

final _creditedCitiesProvider = FutureProvider.autoDispose<List<City>>((
  ref,
) async {
  final cities = await ref.watch(cityRepositoryProvider).getCities();
  return [
    for (final c in cities)
      if (c.photoBy != null) c,
  ]..sort((a, b) => a.name.compareTo(b.name));
});

/// `/settings/credits`: who took each city's picture and under which licence,
/// with a link to the original, and where the maps come from.
class CreditsScreen extends ConsumerWidget {
  const CreditsScreen({super.key});

  static Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cities = ref.watch(_creditedCitiesProvider);
    final colors = AppColors.of(context);
    final link = Icon(
      Icons.open_in_new_rounded,
      size: 20,
      color: colors.textSecondary,
      semanticLabel: 'Opens the original',
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Photo and map credits')),
      body: switch (cities) {
        AsyncData(value: final cities) => ListView.builder(
          padding: AppSpacing.page,
          itemCount: cities.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppListGroup(
                    title: 'Maps',
                    children: [
                      AppListTile(
                        leading: const FeatureIcon(
                          icon: Icons.map_outlined,
                          feature: FeatureTint.map,
                          size: 40,
                        ),
                        title: '© OpenStreetMap contributors',
                        subtitle: 'Maps, bus stands, stations and many places',
                        trailing: link,
                        onTap: () =>
                            _open('https://www.openstreetmap.org/copyright'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const SectionHeader(
                    title: 'Pictures of the cities',
                    subtitle:
                        'From Wikimedia Commons. Thank you to everyone who '
                        'shared them.',
                  ),
                ],
              );
            }
            final city = cities[i - 1];
            return AppListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: SizedBox.square(
                  dimension: 48,
                  child: AppPhoto(city.imageUrl),
                ),
              ),
              title: city.name,
              subtitle: city.photoBy,
              trailing: city.photoPage == null ? null : link,
              onTap: city.photoPage == null
                  ? null
                  : () => _open(city.photoPage!),
            );
          },
        ),
        AsyncError(:final error) => Padding(
          padding: AppSpacing.page,
          child: ErrorState(
            error: error,
            onRetry: () => ref.invalidate(_creditedCitiesProvider),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
