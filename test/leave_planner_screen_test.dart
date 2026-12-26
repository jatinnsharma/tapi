import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/planner/presentation/leave_planner_screen.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/route_modes.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The timetables that ship with the app.
final _index = TransitIndex.fromJson(
  jsonDecode(File(TransitRepository.assetPath).readAsStringSync())
      as Map<String, dynamic>,
);
final _routes = RouteModesCatalog.fromJson(
  jsonDecode(File('assets/data/route_modes.json').readAsStringSync())
      as Map<String, dynamic>,
);

/// Opens "When can I go?".
Future<void> _open(
  WidgetTester tester, {
  String? from = 'Chandigarh',
  String? to = 'Manali',
  Size size = const Size(400, 6000),
  DateTime? now,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        transitIndexProvider.overrideWith((ref) async => _index),
        routeModesCatalogProvider.overrideWith((ref) async => _routes),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: LeavePlannerScreen(
          initialFrom: from,
          initialTo: to,
          now: now ?? DateTime(2027, 1, 13, 10), // a Wednesday
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('asks only where first; the button waits for both places', (
    tester,
  ) async {
    await _open(tester, from: null, to: null);
    expect(find.text('A trip around office'), findsOneWidget);
    expect(find.text('Where to?'), findsOneWidget);
    expect(find.text('Which days off?'), findsOneWidget);
    // Kept folded, with what is chosen written on it.
    expect(find.text('People, money, arrival'), findsOneWidget);
    expect(find.textContaining('1 person · '), findsOneWidget);
    expect(
      find.textContaining('Off Sat, Sun · office 9:30 AM'),
      findsOneWidget,
    );
    expect(find.text('Weekly offs'), findsNothing);

    FilledButton show() => tester.widget<FilledButton>(
      find.descendant(
        of: find.byKey(const ValueKey('leave-show')),
        matching: find.byType(FilledButton),
      ),
    );
    expect(show().onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('leave-from')),
      'Chandigarh',
    );
    await tester.pump();
    expect(show().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('leave-to')), 'Manali');
    await tester.pump();
    expect(show().onPressed, isNotNull);

    expect(find.text('Best picks'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('leave-show')));
    await tester.pumpAndSettle();
    expect(find.text('Best picks'), findsOneWidget);
    expect(find.textContaining('Best overall'), findsOneWidget);
    expect(find.textContaining('ewest leaves'), findsOneWidget);
    expect(find.text('All the ways, best first'), findsOneWidget);
  });

  testWidgets('on a Saturday it plans the next weekend, not the past days', (
    tester,
  ) async {
    await _open(
      tester,
      from: 'Chandigarh',
      to: 'Reckong Peo',
      now: DateTime(2026, 12, 26, 16, 15),
    );
    expect(find.text('Sat 2 Jan – Sun 3 Jan'), findsOneWidget);
    expect(find.textContaining('Best overall'), findsOneWidget);
    expect(find.textContaining(' 24 Dec'), findsNothing);
    expect(find.textContaining(' 25 Dec'), findsNothing);
  });

  testWidgets('where only a taxi has times, it says a bus costs far less', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('These use a taxi. A bus costs far less'), findsOneWidget);
    expect(find.text('All the ways to go'), findsOneWidget);
  });

  testWidgets('where buses have times, those are used', (tester) async {
    await _open(tester, to: 'Reckong Peo');
    expect(find.text('These use a taxi. A bus costs far less'), findsNothing);
    expect(find.textContaining('HRTC'), findsWidgets);
  });

  testWidgets('leaves count up and down, and stop at none', (tester) async {
    await _open(tester, from: null, to: null);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Fewer leaves'));
      await tester.pump();
    }
    final fewer = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.remove_circle_outline).first,
        matching: find.byType(IconButton),
      ),
    );
    expect(fewer.onPressed, isNull);
  });

  testWidgets('the work week opens, and what is changed is on its line', (
    tester,
  ) async {
    await _open(tester, from: null, to: null);
    await tester.tap(find.text('My work week'));
    await tester.pumpAndSettle();
    expect(find.text('Weekly offs'), findsOneWidget);
    expect(find.text('Office starts'), findsOneWidget);
    expect(find.text('Same as other days'), findsOneWidget);

    // Saturday is a working day here.
    await tester.tap(find.widgetWithText(FilterChip, 'Sat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My work week'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Off Sun · office'), findsOneWidget);
  });

  testWidgets('somewhere without a timetable says so, and invents nothing', (
    tester,
  ) async {
    await _open(tester, from: 'Nowhereville', to: 'Otherville');
    expect(find.textContaining('No bus, train or flight'), findsOneWidget);
    expect(find.text('Best picks'), findsNothing);
  });

  testWidgets('fits a small phone with large text, and can be read', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, size: const Size(320, 700));
    final handle = tester.ensureSemantics();
    for (var i = 0; i < 14; i++) {
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    handle.dispose();
  });
}
