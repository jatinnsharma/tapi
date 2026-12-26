import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../auth/application/auth_service.dart';
import '../data/tour_repository.dart';
import '../domain/curated_tour.dart';
import 'tour_detail_screen.dart';

/// "Community tours" on a city's page. Hidden when signed out or without
/// Firebase, and when the city has none.
class CityToursSection extends ConsumerWidget {
  const CityToursSection({super.key, required this.cityId});

  final String cityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn =
        ref.watch(firebaseReadyProvider) &&
        ref.watch(authStateProvider).value != null;
    if (!signedIn) return const SizedBox.shrink();

    final tours = ref.watch(cityToursProvider(cityId)).value;
    if (tours == null || tours.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          title: 'Community tours',
          subtitle: 'Walks other travellers made',
          padding: EdgeInsets.only(bottom: 12),
        ),
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(110) + 28,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.only(bottom: 14),
            itemCount: tours.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => _TourCard(tours[i]),
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }
}

class _TourCard extends StatelessWidget {
  const _TourCard(this.tour);

  final CuratedTour tour;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 240,
    child: SoftCard(
      padding: const EdgeInsets.all(14),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => TourDetailScreen(tour: tour)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const FeatureIcon(
                icon: Icons.tour_outlined,
                feature: FeatureTint.map,
                size: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tour.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const Spacer(),
          MutedText(
            '${tour.stops.length} stops · '
            '${tour.stopToStopKm.toStringAsFixed(1)} km',
          ),
          MutedText('by ${tour.creatorName}'),
        ],
      ),
    ),
  );
}
