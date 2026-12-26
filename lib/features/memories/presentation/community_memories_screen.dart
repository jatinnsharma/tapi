import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/firebase_status.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/segments.dart';
import '../../auth/application/auth_service.dart';
import '../../home/app_features.dart';
import '../data/shared_memory_service.dart';
import '../domain/shared_memory.dart';
import 'memory_viewer.dart';

/// Photos and videos other explorers have shared: what your friends shared
/// with you, or everything shared publicly.
class CommunityMemoriesScreen extends ConsumerStatefulWidget {
  const CommunityMemoriesScreen({super.key});

  @override
  ConsumerState<CommunityMemoriesScreen> createState() =>
      _CommunityMemoriesScreenState();
}

class _CommunityMemoriesScreenState
    extends ConsumerState<CommunityMemoriesScreen> {
  bool _friendsOnly = true;

  @override
  Widget build(BuildContext context) {
    final firebaseReady = ref.watch(firebaseReadyProvider);
    final user = firebaseReady ? ref.watch(authStateProvider).value : null;

    return Scaffold(
      appBar: AppBar(title: Text(communityFeature.name)),
      body: !firebaseReady || user == null
          ? GateCard(
              icon: communityFeature.icon,
              feature: communityFeature.tint,
              title: 'Sign in to see shared memories',
              message:
                  'Photos and videos your friends and other explorers chose '
                  'to share.',
              actionLabel: firebaseReady ? 'Sign in' : null,
              onAction: firebaseReady ? () => context.push('/login') : null,
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: AppSegments<bool>(
                    segments: const [
                      (
                        value: true,
                        label: 'Friends',
                        icon: Icons.group_outlined,
                      ),
                      (
                        value: false,
                        label: 'Everyone',
                        icon: Icons.public_rounded,
                      ),
                    ],
                    selected: _friendsOnly,
                    onSelected: (v) => setState(() => _friendsOnly = v),
                  ),
                ),
                Expanded(child: _Feed(friendsOnly: _friendsOnly)),
              ],
            ),
    );
  }
}

class _Feed extends ConsumerWidget {
  const _Feed({required this.friendsOnly});

  final bool friendsOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feedAsync = ref.watch(communityMemoriesProvider(friendsOnly));

    return feedAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Shimmer(
          child: GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < 6; i++) const SkeletonBox(radius: 22),
            ],
          ),
        ),
      ),
      error: (error, _) => ErrorState(
        error: error,
        onRetry: () => ref.invalidate(communityMemoriesProvider(friendsOnly)),
      ),
      data: (memories) {
        if (memories.isEmpty) {
          return GateCard(
            icon: communityFeature.icon,
            feature: communityFeature.tint,
            title: friendsOnly
                ? 'Nothing from your friends yet'
                : 'Nothing shared yet',
            message: friendsOnly
                ? 'What friends share from a trip shows up here. You can '
                      'share yours from Memories.'
                : 'What explorers share with everyone shows up here.',
            actionLabel: friendsOnly ? 'Open my memories' : null,
            onAction: friendsOnly ? () => memoriesFeature.open(context) : null,
          );
        }
        return RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(communityMemoriesProvider(friendsOnly)),
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 260,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.82,
            ),
            itemCount: memories.length,
            itemBuilder: (context, i) => _Tile(memory: memories[i]),
          ),
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.memory});

  final SharedMemory memory;

  @override
  Widget build(BuildContext context) {
    // Flat tile, no border or shadow: the photo is the design.
    return Semantics(
      button: true,
      label:
          '${memory.isVideo ? 'Video' : 'Photo'} by ${memory.displayName}'
          '${memory.caption?.isNotEmpty == true ? ': ${memory.caption}' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SharedMemoryViewerScreen(memory: memory),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (memory.isVideo)
                const ColoredBox(
                  color: Color(0xFF1B1F1D),
                  child: Center(
                    child: Icon(
                      Icons.play_circle_fill_rounded,
                      color: Colors.white,
                      size: 52,
                    ),
                  ),
                )
              else
                Hero(
                  tag: 'shared-${memory.id}',
                  child: Image.network(
                    memory.url,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                        ? child
                        : const Shimmer(
                            child: SkeletonBox(
                              height: double.infinity,
                              radius: 0,
                            ),
                          ),
                    errorBuilder: (_, _, _) => ColoredBox(
                      color: AppColors.of(context).surfaceMuted,
                      child: const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              // Author and caption, readable on any photo.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 28, 12, 10),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xCC000000)],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        memory.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(color: Colors.white),
                      ),
                      if (memory.caption != null && memory.caption!.isNotEmpty)
                        Text(
                          memory.caption!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: Colors.white70),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
