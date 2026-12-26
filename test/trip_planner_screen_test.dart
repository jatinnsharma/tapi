import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/planner/presentation/trip_planner_screen.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SlowPlanner extends Fake implements TripPlannerService {
  final calls = <PlannerInput>[];
  final completer = Completer<TripPlan>();

  @override
  Future<TripPlan> generatePlan(PlannerInput input) {
    calls.add(input);
    return completer.future;
  }
}

Future<_SlowPlanner> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final planner = _SlowPlanner();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [tripPlannerServiceProvider.overrideWithValue(planner)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const TripPlannerScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return planner;
}

Finder _planButton() => find.widgetWithText(FilledButton, 'Plan my trip');

void main() {
  testWidgets('Plan my trip is always visible, and needs only a destination', (
    tester,
  ) async {
    await _pump(tester);
    expect(_planButton(), findsOneWidget);
    expect(tester.widget<FilledButton>(_planButton()).onPressed, isNull);
    // The optional questions are a tap away, not in the way.
    for (final step in ['1. Where', '2. Who', '3. Time', '4. Likes']) {
      expect(find.text(step), findsOneWidget);
    }
    expect(find.text('Budget'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Varanasi');
    await tester.pump();
    expect(tester.widget<FilledButton>(_planButton()).onPressed, isNotNull);
  });

  testWidgets('four steps, with the plan button on each', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final planner = await _pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Hampi');
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('planner-next')));
    await tester.pumpAndSettle();
    expect(find.text("Who's going?"), findsOneWidget);
    expect(_planButton(), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('step-2')));
    await tester.pumpAndSettle();
    expect(find.text('When can you leave home?'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-around-leaves')), findsOneWidget);
    // No start or date yet: says what's missing, guesses nothing.
    expect(find.textContaining('Add where you go'), findsOneWidget);
    await tester.tap(find.text('After office, 6 PM'));
    await tester.tap(find.text('Next morning, by 8 AM'));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('step-3')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('must-visit')),
      'Vittala Temple',
    );
    await tester.tap(find.byTooltip('Add place'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Vittala Temple'), findsOneWidget);
    // The same place again isn't added twice.
    await tester.enterText(
      find.byKey(const ValueKey('must-visit')),
      'vittala temple',
    );
    await tester.tap(find.byTooltip('Add place'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsOneWidget);

    await tester.tap(_planButton());
    await tester.pump();
    final asked = planner.calls.single;
    expect(asked.destination, 'Hampi');
    expect(asked.leaveAfter, 18 * 60);
    expect(asked.homeBy, 1440 + 8 * 60);
    expect(asked.mustVisit, ['Vittala Temple']);
    await tester.tap(find.text('Cancel'));
    planner.completer.completeError(StateError('late'));
    await tester.pumpAndSettle();
  });

  testWidgets('the time step says when to leave, the nights and the leaves', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final index = TransitIndex.fromJson(
      jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
          as Map<String, dynamic>,
    );
    final routes = RouteModesCatalog.fromJson(
      jsonDecode(File('assets/data/route_modes.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    Future<void> open(String from, String to) async {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('$from-$to'),
          overrides: [
            tripPlannerServiceProvider.overrideWithValue(_SlowPlanner()),
            transitIndexProvider.overrideWith((ref) async => index),
            routeModesCatalogProvider.overrideWith((ref) async => routes),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: TripPlannerScreen(
              initialDestination: to,
              initialFrom: from,
              initialStart: DateTime(2027, 1, 4),
              initialDays: 3,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('step-2')));
      await tester.pumpAndSettle();
    }

    await open('Chandigarh', 'Reckong Peo');
    expect(find.byKey(const ValueKey('trip-timeline')), findsOneWidget);
    expect(find.textContaining('2 nights to stay'), findsOneWidget);
    expect(find.textContaining('Office leaves: '), findsOneWidget);

    // The door time and the bus time, so nobody leaves home at bus time.
    expect(
      find.text('Leave home by Sun 5:15 PM: the first ride goes at 6:00 PM.'),
      findsOneWidget,
    );
    expect(find.text('Get there Mon 6:20 AM.'), findsOneWidget);
    expect(find.textContaining('Start back Wed 11:30 AM'), findsOneWidget);

    // Home by 10 PM: an earlier way back is picked, not just a warning.
    await tester.tap(find.text('Last day, by 10 PM'));
    await tester.pumpAndSettle();
    expect(
      find.text('Start back Wed 7:15 AM, home Wed 10:00 PM.'),
      findsOneWidget,
    );
    expect(find.text("Doesn't fit your times"), findsNothing);

    // Nothing leaves that late: said, not hidden.
    await tester.tap(find.text('After 8 PM'));
    await tester.pumpAndSettle();
    expect(find.text("Doesn't fit your times"), findsOneWidget);
    expect(find.textContaining('No later one is listed'), findsOneWidget);

    // No timetable for this one: nothing is made up.
    await open('Bengaluru', 'Hampi');
    expect(find.byKey(const ValueKey('trip-timeline')), findsNothing);
    expect(find.textContaining('has no timetable for this'), findsOneWidget);
  });

  testWidgets('every step fits a 320 dp phone and meets the guidelines', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(ValueKey('step-$i')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'step $i');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }
    semantics.dispose();
  });

  testWidgets('days go from 1 to 10 with a stepper', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);
    expect(find.text('3 days'), findsOneWidget);
    await tester.tap(find.byTooltip('More days'));
    await tester.tap(find.byTooltip('More days'));
    await tester.tap(find.byTooltip('More days'));
    await tester.pump();
    expect(find.text('6 days'), findsOneWidget);
  });

  testWidgets('planning shows progress, and Cancel saves nothing', (
    tester,
  ) async {
    final planner = await _pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Varanasi');
    await tester.pump();
    await tester.tap(_planButton());
    await tester.pump();

    expect(planner.calls.single.destination, 'Varanasi');
    // With no saved preference, the budget level starts at Budget.
    expect(planner.calls.single.budget, TripBudget.budget);
    expect(find.text('Planning Varanasi'), findsOneWidget);
    expect(find.textContaining('Finding the best places'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('Where to?'), findsOneWidget);

    // The plan arriving late is dropped: still on the form, no error.
    planner.completer.completeError(StateError('late'));
    await tester.pumpAndSettle();
    expect(find.text('Where to?'), findsOneWidget);
    expect(find.text('Trip not planned'), findsNothing);
  });

  testWidgets('meets tap-target, label and contrast guidelines', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  testWidgets('fits a 320 dp phone at 1.3x text without overflow', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
