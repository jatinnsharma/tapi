import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';
import '../theme/components.dart';

/// Shown for an address the app doesn't have: an old or mistyped link.
class PageNotFoundScreen extends StatelessWidget {
  const PageNotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: SingleChildScrollView(
          padding: AppSpacing.page,
          child: EmptyStateCard(
            icon: Icons.wrong_location_outlined,
            feature: FeatureTint.explore,
            title: 'This page isn\'t here',
            message: 'The link may be old or mistyped. Your trips are safe.',
            actionLabel: 'Go to Home',
            onAction: () => context.go('/explore'),
          ),
        ),
      ),
    );
  }
}
