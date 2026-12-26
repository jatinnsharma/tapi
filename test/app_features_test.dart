import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:real_world_exploration/core/router/app_router.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/home/app_features.dart';
import 'package:real_world_exploration/features/home/features_screen.dart';
import 'package:real_world_exploration/features/onboarding/application/onboarding_service.dart';

/// Every path the app answers to: "/settings/credits", "/trips".
Set<String> _paths(List<RouteBase> routes, [String parent = '']) => {
  for (final r in routes) ...[
    if (r is GoRoute) ...{
      if (r.path.startsWith('/')) r.path else '$parent/${r.path}',
      ..._paths(
        r.routes,
        r.path.startsWith('/') ? r.path : '$parent/${r.path}',
      ),
    } else if (r is StatefulShellRoute)
      for (final b in r.branches) ..._paths(b.routes, parent)
    else
      ..._paths(r.routes, parent),
  ],
};

void main() {
  final all = [for (final g in featureGroups()) ...g.features];

  test('every feature says what it does and has a name of its own', () {
    expect(all.length, greaterThan(15));
    final names = [for (final f in all) f.name];
    expect(names.toSet(), hasLength(names.length));
    for (final f in all) {
      expect(f.what, endsWith('.'), reason: f.name);
      expect(f.what.length, inInclusiveRange(20, 90), reason: f.name);
    }
  });

  test('what Home shows is also in the full list', () {
    expect(all, containsAll(homeFeatures));
  });

  test('every feature opens a page the app has', () {
    final container = ProviderContainer(
      overrides: [
        onboardingCompletedProvider.overrideWith(
          () => OnboardingNotifier(initial: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    final paths = _paths(router.configuration.routes);
    for (final f in all) {
      expect(paths, contains(f.route), reason: f.name);
    }
    expect(paths, containsAll(['/features', '/settings/credits']));
  });

  testWidgets('Everything in Tabi: a row per feature, and a tap opens it', (
    tester,
  ) async {
    final opened = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const FeaturesScreen()),
        for (final route in {for (final f in all) f.route})
          GoRoute(
            path: route,
            builder: (_, _) {
              opened.add(route);
              return Scaffold(appBar: AppBar(title: Text('AT $route')));
            },
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    for (final f in all) {
      final row = find.byKey(ValueKey('feature-${f.name}'));
      await tester.scrollUntilVisible(row, 200);
      expect(row, findsOneWidget, reason: f.name);
    }
    await tester.tap(find.byKey(ValueKey('feature-${settingsFeature.name}')));
    await tester.pumpAndSettle();
    expect(find.text('AT /settings'), findsOneWidget);
    expect(opened, ['/settings']);
  });

  testWidgets('Everything in Tabi fits a small phone with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: AppTheme.light, home: const FeaturesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
