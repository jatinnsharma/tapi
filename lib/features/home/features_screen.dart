import 'package:flutter/material.dart';

import '../../core/theme/app_components.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/scenery.dart';
import 'app_features.dart';

/// "Everything in Tabi": each thing the app does with one plain sentence on
/// what it is for, so nothing stays hidden behind an icon.
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Everything in Tabi')),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          for (final group in featureGroups()) ...[
            SectionHeader(title: group.title, subtitle: group.line),
            AppListGroup(
              children: [
                for (final f in group.features)
                  FeatureTile(f, key: ValueKey('feature-${f.name}')),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }
}

/// One thing the app does as a row: its icon, its name and what it's for.
class FeatureTile extends StatelessWidget {
  const FeatureTile(this.feature, {super.key, this.news});

  final AppFeature feature;

  /// Something waiting there ("2 new").
  final String? news;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppListTile(
      leading: FeatureIcon(icon: feature.icon, feature: feature.tint),
      title: feature.name,
      subtitle: feature.what,
      subtitleLines: 4,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (news case final news?)
            Badge(label: Text(news), backgroundColor: colors.danger),
          Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
        ],
      ),
      onTap: () => feature.open(context),
    );
  }
}
