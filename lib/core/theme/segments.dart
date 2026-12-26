import 'package:flutter/material.dart';

import 'app_theme.dart';

typedef Segment<T> = ({T value, String label, IconData? icon});

/// Two or three views of one page, side by side: the one on show lifts off a
/// soft track. Fills the width it's given.
class AppSegments<T> extends StatelessWidget {
  const AppSegments({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
  });

  final List<Segment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          children: [
            for (final s in segments)
              Expanded(
                child: _SegmentButton(
                  label: s.label,
                  icon: s.icon,
                  selected: s.value == selected,
                  onTap: () => onSelected(s.value),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ink = selected ? scheme.primary : colors.textSecondary;
    final still = MediaQuery.disableAnimationsOf(context);
    final shape = BorderRadius.circular(AppRadius.xl);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: shape,
        // The track's edge is part of the button: a finger-sized target
        // around a slimmer pill.
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: AnimatedContainer(
            duration: still ? Duration.zero : AppMotion.fast,
            curve: AppMotion.curve,
            constraints: const BoxConstraints(minHeight: 40),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? colors.surface : Colors.transparent,
              borderRadius: shape,
              boxShadow: selected ? AppElevation.card : AppElevation.level0,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: ink),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.labelLarge?.copyWith(color: ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
