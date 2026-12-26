import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'components.dart';

// "From" and "to" on one card, like a ticket: the same on every screen that
// asks for a journey.

/// The card: its fields one under the other, a thin line between them, and
/// an optional button beside them ([side], to swap the two).
class TicketCard extends StatelessWidget {
  const TicketCard({super.key, required this.children, this.side});

  final List<Widget> children;
  final Widget? side;

  @override
  Widget build(BuildContext context) {
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 48, endIndent: 12),
          child,
        ],
      ],
    );
    return SoftCard(
      radius: AppRadius.lg,
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
      child: side == null
          ? fields
          : Row(
              children: [
                Expanded(child: fields),
                side!,
              ],
            ),
    );
  }
}

/// How a field on a [TicketCard] looks: a small name over a large answer.
InputDecoration ticketDecoration(
  BuildContext context, {
  required String label,
  required IconData icon,
  FeatureTint feature = FeatureTint.plan,
  String? hint,
  Widget? suffix,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  prefixIcon: Icon(icon, color: AppColors.of(context).tint(feature).fg),
  suffixIcon: suffix,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  contentPadding: const EdgeInsets.symmetric(vertical: 14),
);

/// A place to type on a [TicketCard].
class TicketField extends StatelessWidget {
  const TicketField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.feature = FeatureTint.plan,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.textInputAction,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final FeatureTint feature;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Shows a clear button while there's something to clear.
  final VoidCallback? onClear;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    textInputAction: textInputAction,
    textCapitalization: TextCapitalization.words,
    style: Theme.of(context).textTheme.titleMedium,
    decoration: ticketDecoration(
      context,
      label: label,
      hint: hint,
      icon: icon,
      feature: feature,
      suffix: onClear == null || controller.text.isEmpty
          ? null
          : IconButton(
              icon: const Icon(Icons.clear_rounded),
              tooltip: 'Clear',
              onPressed: onClear,
            ),
    ),
  );
}

/// One thing to pick on a [TicketCard] (a day): its name, the answer, and a
/// tap to change it.
class TicketRow extends StatelessWidget {
  const TicketRow({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.feature = FeatureTint.time,
  });

  final String label;
  final String value;
  final IconData icon;
  final FeatureTint feature;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.card,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Icon(icon, color: colors.tint(feature).fg),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: text.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(value, style: text.titleMedium),
                  ],
                ),
              ),
              Icon(Icons.expand_more_rounded, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
