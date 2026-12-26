import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/ai_status.dart';
import '../../core/theme/app_components.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/scenery.dart';
import '../ai/application/ai_places_service.dart';
import '../locations/domain/location.dart';
import '../locations/presentation/place_sheet.dart';
import '../preferences/application/preferences_service.dart';
import '../../core/ui/friendly_error.dart';

class AiRecommendationCard extends ConsumerStatefulWidget {
  const AiRecommendationCard({super.key, required this.nearbyLocations});

  final List<ExploreLocation> nearbyLocations;

  @override
  ConsumerState<AiRecommendationCard> createState() =>
      _AiRecommendationCardState();
}

class _AiRecommendationCardState extends ConsumerState<AiRecommendationCard> {
  String? _recommendation;
  bool _isLoading = false;
  String? _error;

  Future<void> _fetchRecommendation() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final aiService = ref.read(aiPlacesServiceProvider);
      final prefs = ref.read(userPreferencesProvider).value;

      final rec = await aiService.getHomeRecommendation(
        nearby: widget.nearbyLocations,
        preferences: prefs,
      );

      if (mounted) {
        setState(() {
          _recommendation = rec;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyError(e);
          _isLoading = false;
        });
      }
    }
  }

  /// The nearby place the AI's text recommends, if it names one. Picks the
  /// longest matching name so "Sukhna Lake Viewpoint" wins over "Sukhna Lake".
  ExploreLocation? _mentionedPlace(String text) {
    final lower = text.toLowerCase();
    ExploreLocation? best;
    for (final place in widget.nearbyLocations) {
      final name = place.name.toLowerCase();
      if (name.length < 4 || !lower.contains(name)) continue;
      if (best == null || name.length > best.name.length) best = place;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final aiReady = ref.watch(aiReadyProvider);

    if (!aiReady) {
      return const SizedBox.shrink();
    }

    final text = Theme.of(context).textTheme;
    return SoftCard(
      margin: const EdgeInsets.symmetric(vertical: 16),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const FeatureIcon(
                icon: Icons.auto_awesome_rounded,
                feature: FeatureTint.explore,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Where to go next', style: text.titleMedium),
              ),
              if (_recommendation != null && !_isLoading)
                AppIconButton(
                  icon: Icons.refresh_rounded,
                  onPressed: _fetchRecommendation,
                  tooltip: 'Another idea',
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_isLoading)
            const _RecommendationSkeleton()
          else if (_error != null)
            StatusBanner(
              kind: StatusKind.error,
              title: 'No idea right now',
              message: _error,
              actionLabel: 'Try again',
              onAction: _fetchRecommendation,
            )
          else if (_recommendation != null) ...[
            Text(_recommendation!, style: text.bodyLarge),
            if (_mentionedPlace(_recommendation!) case final place?) ...[
              const SizedBox(height: 12),
              AppButton(
                label: 'See ${place.name}',
                icon: Icons.place_outlined,
                onPressed: () => showPlaceSheet(context, place: place),
              ),
            ],
          ] else ...[
            const MutedText(
              'An idea for today from the places around you, written by AI.',
            ),
            const SizedBox(height: 12),
            AppButton.secondary(
              label: 'Give me an idea',
              icon: Icons.auto_awesome_rounded,
              onPressed: _fetchRecommendation,
            ),
          ],
        ],
      ),
    );
  }
}

/// Shimmering text-line placeholders shown while the recommendation loads.
class _RecommendationSkeleton extends StatelessWidget {
  const _RecommendationSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(height: 14),
          SizedBox(height: 10),
          SkeletonBox(height: 14),
          SizedBox(height: 10),
          SkeletonBox(width: 160, height: 14),
        ],
      ),
    );
  }
}
