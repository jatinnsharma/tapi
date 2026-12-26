import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../home/app_features.dart';
import '../../locations/data/location_repository.dart';
import '../../locations/domain/location.dart';
import '../../locations/presentation/place_sheet.dart';
import '../../locations/presentation/place_style.dart';
import '../../locations/presentation/place_thumb.dart';
import '../../tracking/data/adventure_repository.dart';
import '../application/wishlist_service.dart';
import '../data/wishlist_repository.dart';
import '../domain/wishlist_entry.dart';
import '../../../core/ui/confirm_destructive.dart';

/// Saved places. (Saved quests from earlier versions are ignored: quests
/// aren't part of version 1.)
final _resolvedWishlistProvider =
    FutureProvider.autoDispose<List<ExploreLocation>>((ref) async {
      final entries = await ref.watch(wishlistEntriesProvider.future);
      final locationIds = entries
          .where((e) => e.type == WishlistType.location)
          .map((e) => e.targetId)
          .toSet();
      // Looked up by id, so saved food, trek or waterfall places (which the
      // map and Home leave out) still show here.
      final saved = await ref
          .watch(locationRepositoryProvider)
          .getByIds(locationIds);
      // Keep the order they were saved in.
      final byId = {for (final l in saved) l.id: l};
      return [
        for (final e in entries)
          if (e.type == WishlistType.location && byId[e.targetId] != null)
            byId[e.targetId]!,
      ];
    });

class WishlistScreen extends ConsumerWidget {
  const WishlistScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wishlistAsync = ref.watch(_resolvedWishlistProvider);
    final visitedIds =
        ref.watch(visitedPlaceIdsProvider).value ?? const <String>{};

    return Scaffold(
      appBar: AppBar(title: Text(wishlistFeature.name)),
      body: wishlistAsync.when(
        loading: () => const _WishlistSkeleton(),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () {
            ref.invalidate(wishlistEntriesProvider);
            ref.invalidate(_resolvedWishlistProvider);
          },
        ),
        data: (places) {
          if (places.isEmpty) {
            return GateCard(
              icon: wishlistFeature.icon,
              feature: wishlistFeature.tint,
              title: 'Nothing saved yet',
              message:
                  'Tap the bookmark on a place and it waits here for your '
                  'next trip.',
              actionLabel: 'Find a place',
              onAction: () => context.push('/search'),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(wishlistEntriesProvider);
              ref.invalidate(_resolvedWishlistProvider);
            },
            child: ListView(
              padding: AppSpacing.page,
              children: [
                SectionHeader(
                  title: places.length == 1
                      ? '1 place'
                      : '${places.length} places',
                  subtitle: 'Tap one to see it and how to get there',
                ),
                for (final location in places)
                  _WishlistRow(
                    place: location,
                    title: location.nameFor(visitedIds),
                    subtitle: location.isHiddenMystery(visitedIds)
                        ? 'Mystery'
                        : [
                            location.kindLabel,
                            if (location.city.isNotEmpty) location.city,
                          ].join(' · '),
                    onTap: () => showPlaceSheet(context, place: location),
                    onRemove: () async {
                      final repository = ref.read(wishlistRepositoryProvider);
                      void refresh() {
                        ref.invalidate(wishlistKeysProvider);
                        ref.invalidate(wishlistEntriesProvider);
                        ref.invalidate(_resolvedWishlistProvider);
                      }

                      await repository.remove(
                        WishlistType.location,
                        location.id,
                      );
                      refresh();
                      if (!context.mounted) return;
                      showUndoSnackBar(
                        context,
                        message:
                            '${location.nameFor(visitedIds)} removed from your '
                            'wishlist',
                        onUndo: () async {
                          await repository.add(
                            WishlistType.location,
                            location.id,
                          );
                          refresh();
                        },
                      );
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _WishlistRow extends StatelessWidget {
  const _WishlistRow({
    required this.place,
    required this.title,
    required this.subtitle,
    required this.onRemove,
    this.onTap,
  });

  final ExploreLocation place;
  final String title;
  final String subtitle;
  final VoidCallback onRemove;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SoftCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
      onTap: onTap,
      child: Row(
        children: [
          PlaceThumb(place: place, size: 64),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium,
                ),
                const SizedBox(height: 2),
                MutedText(subtitle),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.bookmark_rounded),
            color: Theme.of(context).colorScheme.primary,
            tooltip: 'Remove from wishlist',
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _WishlistSkeleton extends StatelessWidget {
  const _WishlistSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: AppSpacing.page,
      child: Shimmer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(width: 110, height: 22),
            SizedBox(height: 16),
            SkeletonBox(height: 76, radius: 24),
            SizedBox(height: 12),
            SkeletonBox(height: 76, radius: 24),
            SizedBox(height: 12),
            SkeletonBox(height: 76, radius: 24),
          ],
        ),
      ),
    );
  }
}
