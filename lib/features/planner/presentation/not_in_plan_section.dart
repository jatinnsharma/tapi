import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/left_out_places.dart';

/// "Not in this plan (13)": the places the planner had but didn't use,
/// grouped by why, each with "Add to Day N" and "Save for next trip".
class NotInPlanSection extends StatelessWidget {
  const NotInPlanSection({
    super.key,
    required this.places,
    required this.dayNumber,
    required this.onAdd,
    required this.onSave,
  });

  final List<LeftOutPlace> places;

  /// The day "Add to Day N" adds to (the one being looked at).
  final int dayNumber;
  final ValueChanged<LeftOutPlace> onAdd;
  final ValueChanged<LeftOutPlace> onSave;

  @override
  Widget build(BuildContext context) {
    if (places.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final groups = <LeftOutReason, List<LeftOutPlace>>{};
    for (final p in places) {
      groups.putIfAbsent(p.reason, () => []).add(p);
    }
    return Card(
      margin: const EdgeInsets.only(top: 20),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: const ValueKey('not-in-plan'),
        title: Text('Not in this plan (${places.length})'),
        subtitle: Text(
          'Places nearby the plan left out, and why',
          style: text.bodySmall?.copyWith(color: colors.textSecondary),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final reason in LeftOutReason.values)
            if (groups[reason] case final list?) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  '${reason.label} (${list.length})',
                  style: text.titleSmall,
                ),
              ),
              for (final p in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: text.bodyLarge),
                      Text(
                        p.detail,
                        style: text.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      Wrap(
                        spacing: 4,
                        children: [
                          TextButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text('Add to Day $dayNumber'),
                            onPressed: () => onAdd(p),
                          ),
                          TextButton.icon(
                            icon: const Icon(
                              Icons.bookmark_add_outlined,
                              size: 18,
                            ),
                            label: const Text('Save for next trip'),
                            onPressed: () => onSave(p),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
        ],
      ),
    );
  }
}
