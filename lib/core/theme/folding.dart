import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'components.dart';
import 'scenery.dart';

/// A card that says what it holds, with one line about it, and opens when
/// tapped. What's inside is built only once it's open.
class FoldingCard extends StatelessWidget {
  const FoldingCard({
    super.key,
    required this.icon,
    required this.feature,
    required this.title,
    required this.line,
    required this.children,
    this.warning,
    this.open = false,
    this.onToggle,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
  });

  final IconData icon;
  final FeatureTint feature;
  final String title;

  /// The answer in a few words, so there's often no need to open it.
  final String line;

  /// Something in here that needs doing something about.
  final String? warning;
  final List<Widget> children;

  /// Whether it starts open.
  final bool open;
  final ValueChanged<bool>? onToggle;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return SoftCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: AppRadius.card,
        child: ExpansionTile(
          // No lines above and below when open.
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
          childrenPadding: padding,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          initiallyExpanded: open,
          onExpansionChanged: onToggle,
          iconColor: colors.textSecondary,
          collapsedIconColor: colors.textSecondary,
          leading: FeatureIcon(icon: icon, feature: feature, size: 44),
          title: Text(title, style: text.titleMedium),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line,
                style: text.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
              if (warning case final warning?)
                Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: colors.warning,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        warning,
                        style: text.labelMedium?.copyWith(
                          color: colors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          children: children,
        ),
      ),
    );
  }
}

/// A part of a card that opens when tapped: for what only some people need
/// (all the buses, the luggage rules).
class FoldingRow extends StatelessWidget {
  const FoldingRow({
    super.key,
    required this.title,
    required this.children,
    this.line,
    this.icon,
    this.open = false,
  });

  final String title;
  final String? line;
  final IconData? icon;
  final List<Widget> children;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      initiallyExpanded: open,
      iconColor: colors.textSecondary,
      collapsedIconColor: colors.textSecondary,
      leading: icon == null ? null : Icon(icon, color: colors.textSecondary),
      title: Text(title, style: text.titleSmall),
      subtitle: line == null
          ? null
          : Text(
              line!,
              style: text.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
      children: children,
    );
  }
}
