import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/components.dart';
import '../../../../core/theme/scenery.dart';
import '../../../../core/ui/cached_photo.dart';
import '../../../transit/data/ways_there_repository.dart';
import '../../data/city_distance.dart';
import '../../data/city_repository.dart';
import '../../domain/city.dart';
import 'city_picker_modal.dart';

class NearbyCitiesSection extends ConsumerWidget {
  const NearbyCitiesSection({super.key, required this.userLocation});

  final LatLng? userLocation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(cityRepositoryProvider);

    return FutureBuilder<List<City>>(
      future: userLocation != null
          // More than are shown: the nearest by road may not be the nearest
          // across the ridge.
          ? repo.getNearbyCities(userLocation!, limit: 30)
          : repo.getCities().then((all) => all.take(8).toList()),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const SizedBox.shrink();
        }

        final from = userLocation;
        final road = from == null
            ? const <String, int>{}
            : ref.watch(cityRoadKmProvider(roughSpot(from))).value ?? const {};
        final cities = from == null
            ? snapshot.data!
            : nearestFirst(snapshot.data!, from, road).take(8).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: userLocation == null
                  ? 'Popular destinations'
                  : 'Cities near you',
              actionLabel: 'All cities',
              onAction: () => showCityPickerModal(context),
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 6),
            ),
            SizedBox(
              height: CityPhotoCard.rowHeight,
              child: ListView.separated(
                padding: CityPhotoCard.rowPadding,
                scrollDirection: Axis.horizontal,
                itemCount: cities.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final city = cities[index];
                  return CityPhotoCard(
                    city: city,
                    badge: from == null ? null : kmAwayLabel(from, city, road),
                    onTap: () => context.push('/city/${city.id}'),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A city's photo with its name and state, and an optional badge in the
/// corner ("120 km by road"). Used by the Home city rows.
class CityPhotoCard extends ConsumerWidget {
  const CityPhotoCard({
    super.key,
    required this.city,
    required this.onTap,
    this.badge,
    this.width = 160,
  });

  /// A row of these cards, with room under them for the shadow.
  static const rowHeight = 222.0;
  static const rowPadding = EdgeInsets.fromLTRB(20, 0, 20, 18);

  final City city;
  final String? badge;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PhotoCard(
    title: city.name,
    subtitle: city.state,
    badge: badge,
    warning: ref
        .watch(travelAreasProvider)
        .value
        ?.seasonNote(city.location, DateTime.now()),
    // A card this size needs no more than the 500 px picture.
    photoUrl: photoAtWidth(city.imageUrl, 500),
    width: width,
    onTap: onTap,
  );
}
