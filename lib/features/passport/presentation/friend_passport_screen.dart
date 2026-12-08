import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../explore/data/city_repository.dart';
import '../../explore/domain/city.dart';
import '../../social/application/footprint_service.dart';
import '../application/passport_service.dart';
import '../data/passport_catalog_repository.dart';
import '../domain/passport_stamp.dart';
import '../domain/shared_passport.dart';
import 'passport_book_screen.dart';

/// A friend's passport and how it compares with the user's own. Null when
/// they don't share their footprint with the user.
typedef FriendPassport = ({
  List<PassportStamp> theirs,
  PassportComparison comparison,
});

final friendPassportProvider = FutureProvider.autoDispose
    .family<FriendPassport?, String>((ref, uid) async {
      final result = await ref.watch(footprintOfProvider(uid).future);
      final footprint = result.footprint;
      if (result.access == FootprintAccess.notShared || footprint == null) {
        return null;
      }
      final cities = await ref.watch(cityRepositoryProvider).getCities();
      final catalog = await ref.watch(passportCatalogProvider.future);
      final theirs = stampsFromShared(footprint.stamps, cities, catalog);
      final mine = await ref.watch(passportStampsProvider.future);
      return (theirs: theirs, comparison: comparePassports(mine, theirs));
    });

/// `/passport/friend/:uid`: whose cities overlap, who has been where, and
/// their passport book to flip through.
class FriendPassportScreen extends ConsumerWidget {
  const FriendPassportScreen({
    super.key,
    required this.uid,
    required this.name,
  });

  final String uid;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final passportAsync = ref.watch(friendPassportProvider(uid));

    return Scaffold(
      appBar: AppBar(title: Text("$name's passport")),
      body: passportAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => ListView(
          padding: AppSpacing.page,
          children: [
            EmptyStateCard(
              icon: Icons.cloud_off_rounded,
              title: 'Could not open this passport',
              message: 'Please try again in a moment.',
              actionLabel: 'Try again',
              onAction: () => ref.invalidate(friendPassportProvider(uid)),
            ),
          ],
        ),
        data: (passport) {
          if (passport == null) {
            return ListView(
              padding: AppSpacing.page,
              children: [
                EmptyStateCard(
                  icon: Icons.lock_outline_rounded,
                  title: '$name keeps their passport private',
                  message:
                      'Passports are shared with the map, if they choose '
                      'to share it.',
                ),
              ],
            );
          }
          if (passport.theirs.isEmpty) {
            return ListView(
              padding: AppSpacing.page,
              children: [
                EmptyStateCard(
                  icon: Icons.approval_outlined,
                  title: 'No stamps from $name yet',
                  message:
                      'Their stamps show up here after their next counted '
                      'trip.',
                ),
              ],
            );
          }
          return _Comparison(name: name, passport: passport);
        },
      ),
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison({required this.name, required this.passport});

  final String name;
  final FriendPassport passport;

  @override
  Widget build(BuildContext context) {
    final compare = passport.comparison;
    final mine = compare.both.length + compare.onlyMine.length;
    final theirs = passport.theirs.length;

    return ListView(
      padding: AppSpacing.page,
      children: [
        SoftCard(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              _Score(
                value: mine,
                label: 'You',
                detail: '${compare.mySpots} spots',
              ),
              _Score(
                value: theirs,
                label: name,
                detail: '${compare.theirSpots} spots',
              ),
              _Score(
                value: compare.both.length,
                label: 'Both',
                detail: 'cities',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text("$name's passport")),
                body: PassportBook(
                  stamps: passport.theirs,
                  holderName: name,
                  own: false,
                ),
              ),
            ),
          ),
          icon: const Icon(Icons.menu_book_rounded),
          label: Text("Open $name's passport"),
        ),
        _CitySection(title: 'You have both been to', cities: compare.both),
        _CitySection(title: 'Only $name', cities: compare.onlyTheirs),
        _CitySection(title: 'Only you', cities: compare.onlyMine),
      ],
    );
  }
}

class _Score extends StatelessWidget {
  const _Score({
    required this.value,
    required this.label,
    required this.detail,
  });

  final int value;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: text.headlineMedium?.copyWith(
              color: AppTheme.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(color: AppTheme.ink),
          ),
          Text(
            detail,
            style: text.labelSmall?.copyWith(color: AppTheme.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _CitySection extends StatelessWidget {
  const _CitySection({required this.title, required this.cities});

  final String title;
  final List<City> cities;

  @override
  Widget build(BuildContext context) {
    if (cities.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: '$title · ${cities.length}'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final city in cities)
                Chip(
                  avatar: const Icon(Icons.approval_outlined, size: 18),
                  label: Text(city.name),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
