import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../data/trip_cover.dart';

// The pieces the trip planner's four steps are built from: every question
// sits on its own card, and each kind of answer looks the same everywhere.

/// The heading of a step: what it asks and why it's worth answering.
class PlannerIntro extends StatelessWidget {
  const PlannerIntro({super.key, required this.title, required this.line});

  final String title;
  final String line;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: text.headlineSmall),
          ),
          const SizedBox(height: 4),
          Text(
            line,
            style: text.bodyMedium?.copyWith(
              color: AppColors.of(context).textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// One question on a card of its own: a coloured icon, the question, what
/// the answer changes, and the answers.
class QuestionCard extends StatelessWidget {
  const QuestionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.line,
    this.feature = FeatureTint.plan,
  });

  final String title;
  final String? line;
  final IconData icon;
  final FeatureTint feature;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SoftCard(
      radius: AppRadius.lg,
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FeatureIcon(icon: icon, feature: feature, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: text.titleMedium),
                    ),
                    if (line != null)
                      Text(
                        line!,
                        style: text.bodySmall?.copyWith(
                          color: AppColors.of(context).textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

/// One of a few answers as tiles with an icon, and the chosen one's meaning
/// underneath.
class ChoiceTiles<T> extends StatelessWidget {
  const ChoiceTiles({
    super.key,
    required this.values,
    required this.selected,
    required this.icon,
    required this.label,
    required this.description,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final IconData Function(T) icon;
  final String Function(T) label;
  final String Function(T) description;
  final ValueChanged<T> onSelected;

  /// The narrowest a tile can be with its word whole.
  static const _minTile = 74.0;
  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final width =
                (box.maxWidth - _gap * (values.length - 1)) / values.length;
            final perRow = width >= _minTile * scale ? values.length : 2;
            return Column(
              children: [
                for (var i = 0; i < values.length; i += perRow) ...[
                  if (i > 0) const SizedBox(height: _gap),
                  Row(
                    children: [
                      for (var j = i; j < i + perRow; j++) ...[
                        if (j > i) const SizedBox(width: _gap),
                        Expanded(
                          child: j < values.length
                              ? _tile(context, values[j])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Text(
          description(selected),
          style: text.bodyMedium?.copyWith(
            color: AppColors.of(context).textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, T value) {
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    final on = value == selected;
    final ink = on ? scheme.onPrimaryContainer : colors.textSecondary;
    return Semantics(
      button: true,
      selected: on,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: on ? scheme.primaryContainer : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.card,
          side: BorderSide(
            color: on ? scheme.primary : colors.border,
            width: on ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelected(value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
            child: Column(
              children: [
                Icon(icon(value), size: 24, color: ink),
                const SizedBox(height: 6),
                Text(
                  label(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: on ? scheme.onPrimaryContainer : colors.textPrimary,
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

/// One of a few answers as chips, with the chosen one's meaning underneath.
class ChoiceChips<T> extends StatelessWidget {
  const ChoiceChips({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.description,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final String Function(T)? description;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final v in values)
            ChoiceChip(
              label: Text(label(v)),
              selected: v == selected,
              onSelected: (_) => onSelected(v),
            ),
        ],
      ),
      if (description != null) ...[
        const SizedBox(height: 8),
        Text(
          description!(selected),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: AppColors.of(context).textSecondary,
          ),
        ),
      ],
    ],
  );
}

/// A few usual times as chips, and "Other time" for any other.
class TimeChoices extends StatelessWidget {
  const TimeChoices({
    super.key,
    required this.value,
    required this.options,
    required this.text,
    required this.onPick,
    required this.onChanged,
  });

  final int? value;
  final List<(int?, String)> options;
  final String Function(int minutes) text;
  final Future<int?> Function() onPick;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final own = value != null && !options.any((o) => o.$1 == value);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (minutes, label) in options)
          ChoiceChip(
            label: Text(label),
            selected: value == minutes,
            onSelected: (_) => onChanged(minutes),
          ),
        ChoiceChip(
          label: Text(own ? text(value!) : 'Other time'),
          selected: own,
          onSelected: (_) async {
            final picked = await onPick();
            if (picked != null) onChanged(picked);
          },
        ),
      ],
    );
  }
}

/// "Children  − 2 +": a small counter, with an optional line under its name.
class CountRow extends StatelessWidget {
  const CountRow({
    super.key,
    required this.label,
    required this.value,
    required this.fewer,
    required this.more,
    required this.onMinus,
    required this.onPlus,
    this.line,
    this.valueWidth = 40,
  });

  final String label;
  final String? line;
  final String value;

  /// What the buttons are called ("Fewer days", "More days").
  final String fewer;
  final String more;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final double valueWidth;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: text.bodyLarge),
              if (line != null)
                Text(
                  line!,
                  style: text.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
            ],
          ),
        ),
        AppIconButton(
          icon: Icons.remove_circle_outline,
          tooltip: fewer,
          onPressed: onMinus,
        ),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: valueWidth),
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: text.titleMedium,
          ),
        ),
        AppIconButton(
          icon: Icons.add_circle_outline,
          tooltip: more,
          onPressed: onPlus,
        ),
      ],
    );
  }
}

/// The four steps, each a tap away.
class PlannerStepBar extends StatelessWidget {
  const PlannerStepBar({
    super.key,
    required this.steps,
    required this.current,
    required this.onTap,
  });

  final List<String> steps;
  final int current;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    return Row(
      children: [
        for (final (i, name) in steps.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == current,
              label: 'Step ${i + 1} of ${steps.length}: $name',
              excludeSemantics: true,
              child: InkWell(
                key: ValueKey('step-$i'),
                onTap: () => onTap(i),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${i + 1}. $name',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelLarge?.copyWith(
                          color: i == current
                              ? scheme.primary
                              : colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      AnimatedContainer(
                        duration: AppMotion.base,
                        height: 4,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: i <= current ? scheme.primary : colors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The planner's buttons: on to the next question, or plan with what's there.
/// Planning waits only for a place, and says so.
class PlannerActions extends StatelessWidget {
  const PlannerActions({
    super.key,
    required this.onPlan,
    this.nextLabel,
    this.onNext,
  });

  /// Null until there's a place to plan.
  final VoidCallback? onPlan;

  /// What the next step asks; null on the last one.
  final String? nextLabel;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.hairline)),
        boxShadow: colors.isDark ? AppElevation.level0 : AppElevation.card,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final roomy = box.maxWidth / scale >= 300;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onPlan == null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Say where you want to go, then plan it.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      if (onNext != null) ...[
                        Expanded(
                          flex: 2,
                          child: Semantics(
                            label: 'Next: $nextLabel',
                            button: true,
                            excludeSemantics: true,
                            onTap: onNext,
                            child: AppButton.secondary(
                              key: const ValueKey('planner-next'),
                              label: 'Next',
                              icon: roomy ? Icons.arrow_forward_rounded : null,
                              expand: true,
                              onPressed: onNext,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        flex: 3,
                        child: AppButton(
                          label: 'Plan my trip',
                          icon: roomy ? Icons.auto_awesome : null,
                          expand: true,
                          onPressed: onPlan,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Full-screen progress while the plan is made (it can take a minute or
/// two): the place, what's done, what's happening now, and Cancel.
class PlanningProgress extends ConsumerStatefulWidget {
  const PlanningProgress({
    super.key,
    required this.destination,
    required this.onCancel,
    this.cityId,
  });

  final String destination;
  final String? cityId;
  final VoidCallback onCancel;

  @override
  ConsumerState<PlanningProgress> createState() => _PlanningProgressState();
}

class _PlanningProgressState extends ConsumerState<PlanningProgress> {
  static const _stepEvery = Duration(seconds: 6);
  late final Timer _timer;
  int _step = 0;

  List<String> get _steps => [
    'Finding the best places in ${widget.destination}',
    'Checking opening hours',
    'Working out routes between stops',
    'Adding places to eat',
    'Putting the days together',
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_stepEvery, (_) {
      if (_step < _steps.length - 1) setState(() => _step++);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final city = ref
        .watch(
          tripCoverProvider((
            cityId: widget.cityId,
            destination: widget.destination,
            lat: null,
            lng: null,
          )),
        )
        .value;
    return SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          PhotoHero(
            photoUrl: city?.imageUrl,
            credit: city?.photoBy,
            topSpace: 110,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Planning ${widget.destination}',
                  style: text.headlineSmall?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text(
                  'This can take a minute or two.',
                  style: text.bodyMedium?.copyWith(color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SoftCard(
            radius: AppRadius.lg,
            child: Column(
              children: [
                for (final (i, name) in _steps.indexed)
                  Semantics(
                    liveRegion: i == _step,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: 24,
                            child: i == _step
                                ? const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : Icon(
                                    i < _step
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    color: i < _step
                                        ? colors.success
                                        : colors.border,
                                    semanticLabel: i < _step ? 'Done' : null,
                                  ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              name,
                              style: text.bodyLarge?.copyWith(
                                color: i <= _step
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                                fontWeight: i == _step ? FontWeight.w600 : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: AppButton.secondary(
              label: 'Cancel',
              onPressed: widget.onCancel,
            ),
          ),
        ],
      ),
    );
  }
}
