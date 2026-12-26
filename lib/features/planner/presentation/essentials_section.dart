import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/folding.dart';

/// The parts of a trip's Essentials.
enum EssentialsPart {
  dates,
  meeting,
  travel,
  stays,
  beforeYouGo,
  packing,
  treks,
  budget,
  money,
  people,
  booking,
}

/// Remembers which parts are [open] while the trip's page is up: scrolling
/// away, or looking at a day, doesn't close them.
class EssentialsOpen extends InheritedWidget {
  const EssentialsOpen({super.key, required this.open, required super.child});

  final Set<EssentialsPart> open;

  static Set<EssentialsPart>? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EssentialsOpen>()?.open;

  @override
  bool updateShouldNotify(EssentialsOpen old) => false;
}

/// One part of Essentials: a card with its answer in one line, that opens for
/// the rest. On its own, outside [EssentialsOpen], it starts open.
class EssentialsSection extends StatelessWidget {
  const EssentialsSection({
    super.key,
    required this.part,
    required this.icon,
    required this.feature,
    required this.title,
    required this.line,
    required this.children,
    this.warning,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
  });

  final EssentialsPart part;
  final IconData icon;
  final FeatureTint feature;
  final String title;
  final String line;
  final String? warning;
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final open = EssentialsOpen.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FoldingCard(
        icon: icon,
        feature: feature,
        title: title,
        line: line,
        warning: warning,
        open: open?.contains(part) ?? true,
        onToggle: (on) => on ? open?.add(part) : open?.remove(part),
        padding: padding,
        children: children,
      ),
    );
  }
}
