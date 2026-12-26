import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../../core/theme/segments.dart';
import '../../auth/application/auth_service.dart';
import '../application/friend_challenge_service.dart';
import '../application/friends_service.dart';
import '../domain/friend_challenge.dart';
import '../../../core/ui/confirm_destructive.dart';
import '../../../core/ui/friendly_error.dart';

class FriendChallengesSection extends ConsumerWidget {
  const FriendChallengesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final challengesAsync = ref.watch(friendChallengesProvider);
    final myUid = ref.watch(authStateProvider).value?.uid ?? '';

    return challengesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (challenges) {
        final activeOrPending = challenges
            .where(
              (c) =>
                  c.status == FriendChallengeStatus.active ||
                  c.status == FriendChallengeStatus.pending,
            )
            .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: 'Friend challenges',
              subtitle: 'Who walks the distance first?',
              actionLabel: 'Challenge',
              onAction: () => _openNewChallengeDialog(context, ref),
              padding: const EdgeInsets.only(top: 24, bottom: 12),
            ),
            if (activeOrPending.isEmpty)
              const AppListGroup(
                children: [
                  AppListTile(
                    leading: FeatureIcon(
                      icon: Icons.sports_score_rounded,
                      feature: FeatureTint.explore,
                      size: 44,
                    ),
                    title: 'No challenge running',
                    subtitle: 'Pick a friend and 3, 5 or 10 km for the week.',
                  ),
                ],
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: activeOrPending.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final challenge = activeOrPending[index];
                  return _ChallengeCard(challenge: challenge, myUid: myUid);
                },
              ),
          ],
        );
      },
    );
  }

  void _openNewChallengeDialog(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => const _NewChallengeSheet(),
    );
  }
}

class _ChallengeCard extends ConsumerWidget {
  const _ChallengeCard({required this.challenge, required this.myUid});

  final FriendChallenge challenge;
  final String myUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.read(friendChallengeServiceProvider);
    final isChallenger = challenge.challengerUid == myUid;
    final otherName = challenge.otherName(myUid);
    final isPending = challenge.status == FriendChallengeStatus.pending;
    final targetMeters = double.tryParse(challenge.targetValue) ?? 5000;
    final targetKm = targetMeters / 1000;

    final myVal = challenge.myProgress(myUid);
    final theirVal = challenge.theirProgress(myUid);
    final myRatio = (myVal / targetMeters).clamp(0.0, 1.0);
    final theirRatio = (theirVal / targetMeters).clamp(0.0, 1.0);

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const FeatureIcon(
                icon: Icons.bolt_rounded,
                feature: FeatureTint.explore,
                size: 44,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      challenge.type == ChallengeGoalType.moreTrekKm
                          ? '${targetKm.toStringAsFixed(1)} km on foot'
                          : 'First to reach '
                                '${challenge.targetPlaceName ?? 'the place'}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    MutedText(
                      isPending
                          ? (isChallenger
                                ? 'Waiting for $otherName to accept'
                                : '$otherName challenged you!')
                          : 'Race with $otherName',
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isPending && !isChallenger) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final ok = await confirmDestructive(
                        context,
                        title: 'Decline this challenge?',
                        message: 'Your friend will see that you declined.',
                        confirmLabel: 'Decline',
                      );
                      if (ok) await service.declineChallenge(challenge.id);
                    },
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => service.acceptChallenge(challenge.id),
                    child: const Text('Accept'),
                  ),
                ),
              ],
            ),
          ] else if (!isPending) ...[
            const SizedBox(height: 14),
            _Progress(
              name: 'You',
              meters: myVal,
              ratio: myRatio,
              targetKm: targetKm,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 10),
            _Progress(
              name: otherName,
              meters: theirVal,
              ratio: theirRatio,
              targetKm: targetKm,
              color: AppColors.of(context).tint(FeatureTint.memories).fg,
            ),
          ],
        ],
      ),
    );
  }
}

/// How far one of the two has walked.
class _Progress extends StatelessWidget {
  const _Progress({
    required this.name,
    required this.meters,
    required this.ratio,
    required this.targetKm,
    required this.color,
  });

  final String name;
  final double meters;
  final double ratio;
  final double targetKm;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(name, style: Theme.of(context).textTheme.labelLarge),
          ),
          MutedText(
            '${(meters / 1000).toStringAsFixed(1)} of '
            '${targetKm.toStringAsFixed(1)} km',
          ),
        ],
      ),
      const SizedBox(height: 4),
      ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: LinearProgressIndicator(
          value: ratio,
          minHeight: 8,
          backgroundColor: AppColors.of(context).surfaceMuted,
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    ],
  );
}

class _NewChallengeSheet extends ConsumerStatefulWidget {
  const _NewChallengeSheet();

  @override
  ConsumerState<_NewChallengeSheet> createState() => _NewChallengeSheetState();
}

class _NewChallengeSheetState extends ConsumerState<_NewChallengeSheet> {
  String? _selectedFriendUid;
  String? _selectedFriendName;
  double _distanceKm = 5.0;
  bool _submitting = false;

  @override
  Widget build(BuildContext context) {
    final friendsAsync = ref.watch(acceptedFriendsProvider);
    final text = Theme.of(context).textTheme;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Challenge a friend', style: text.titleLarge),
          const SizedBox(height: 4),
          const MutedText('Who will walk the distance first, in 7 days?'),
          const SizedBox(height: 20),
          Text('Friend', style: text.titleSmall),
          const SizedBox(height: 8),
          friendsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) =>
                Text('Could not load friends. ${friendlyError(e)}'),
            data: (friends) {
              if (friends.isEmpty) {
                return const MutedText(
                  'Add a friend on the Friends page first, then challenge '
                  'them.',
                );
              }
              return DropdownButtonFormField<String>(
                initialValue: _selectedFriendUid,
                hint: const Text('Choose a friend'),
                items: [
                  for (final f in friends)
                    DropdownMenuItem(value: f.uid, child: Text(f.displayName)),
                ],
                onChanged: (uid) {
                  final match = friends.firstWhere((f) => f.uid == uid);
                  setState(() {
                    _selectedFriendUid = uid;
                    _selectedFriendName = match.displayName;
                  });
                },
              );
            },
          ),
          const SizedBox(height: 20),
          Text('Distance', style: text.titleSmall),
          const SizedBox(height: 8),
          AppSegments<double>(
            segments: const [
              (value: 3.0, label: '3 km', icon: null),
              (value: 5.0, label: '5 km', icon: null),
              (value: 10.0, label: '10 km', icon: null),
            ],
            selected: _distanceKm,
            onSelected: (km) => setState(() => _distanceKm = km),
          ),
          const SizedBox(height: 24),
          AppButton(
            label: 'Send challenge',
            expand: true,
            loading: _submitting,
            onPressed: _selectedFriendUid == null
                ? null
                : () async {
                    setState(() => _submitting = true);
                    await ref
                        .read(friendChallengeServiceProvider)
                        .sendTrekChallenge(
                          friendUid: _selectedFriendUid!,
                          friendName: _selectedFriendName ?? 'Friend',
                          targetKm: _distanceKm,
                        );
                    if (context.mounted) Navigator.of(context).pop();
                  },
          ),
        ],
      ),
    );
  }
}
