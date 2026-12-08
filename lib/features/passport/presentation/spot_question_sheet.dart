import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/passport_palette.dart';
import '../application/passport_backup_service.dart';
import '../data/passport_local_store.dart';
import '../domain/passport_stamp.dart';
import 'stamp_view.dart';

/// On a city page: "Which spot were you at?" for visits inside overlapping
/// spots. Hidden when there is nothing to ask.
class SpotQuestionBanner extends ConsumerWidget {
  const SpotQuestionBanner({super.key, required this.stamp});

  final PassportStamp stamp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final questions = stamp.spotQuestions;
    if (questions.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Material(
      color: PassportPalette.gold.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => askSpotQuestion(context, ref, questions.first),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.help_outline_rounded, color: AppTheme.ink),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  questions.length == 1
                      ? 'Which spot were you at?'
                      : 'Which spots were you at? (${questions.length})',
                  style: text.labelLarge?.copyWith(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.ink),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks which of the overlapping spots a visit was for, and saves the
/// answer (the passport then rebuilds with it).
Future<void> askSpotQuestion(
  BuildContext context,
  WidgetRef ref,
  SpotQuestion question,
) async {
  final chosen = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final text = Theme.of(context).textTheme;
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text('Which spot were you at?', style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              '${question.placeName} · '
              '${DateFormat.yMMMd().add_jm().format(question.when)}. '
              'These spots are right next to each other.',
              style: text.bodyMedium?.copyWith(color: AppTheme.inkMuted),
            ),
            const SizedBox(height: 8),
            for (final spot in question.candidates)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox.square(
                  dimension: 48,
                  child: Center(child: SpotSealView(spot: spot, size: 46)),
                ),
                title: Text(spot.name),
                onTap: () => Navigator.of(context).pop(spot.id),
              ),
          ],
        ),
      );
    },
  );
  if (chosen == null) return;
  await ref
      .read(passportLocalStoreProvider)
      .saveSpotChoice(question.visitKey, chosen);
  ref.invalidate(passportSpotChoicesProvider);
  unawaited(ref.read(passportBackupServiceProvider).sync());
}
