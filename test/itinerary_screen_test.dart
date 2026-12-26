import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/config/feature_flags.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/locations/data/place_photos_service.dart';
import 'package:real_world_exploration/features/planner/data/opening_hours_service.dart';
import 'package:real_world_exploration/features/planner/data/saved_trips_repository.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/planner/presentation/itinerary_detail_screen.dart';
import 'package:real_world_exploration/features/tracking/data/directions_service.dart';

TripStop _stop(String id, String name, {bool done = false}) => TripStop(
  id: id,
  placeName: name,
  description: 'About $name.',
  timeSlot: 'Morning',
  durationMinutes: 60,
  latitude: 25.3,
  longitude: 83.0,
  category: 'heritage',
  isCompleted: done,
  xpReward: 70,
);

final _plan = TripPlan(
  id: 't1',
  title: 'Varanasi',
  destination: 'Varanasi',
  daysCount: 2,
  createdAt: DateTime(2026, 11, 1),
  days: [
    TripDayPlan(
      dayNumber: 1,
      title: 'The ghats',
      stops: [
        _stop('a', 'Assi Ghat', done: true),
        _stop('b', 'Kashi Vishwanath'),
        _stop('c', 'Dashashwamedh Ghat'),
      ],
      foodSuggestions: const ['Kachori at Ram Bhandar'],
    ),
    const TripDayPlan(dayNumber: 2, title: 'Sarnath', stops: []),
  ],
);

/// No network: routing fails, so the map falls back to straight lines.
class _NoRoutes extends Fake implements DirectionsService {}

/// Saved trips in memory: a reorder saves without a database.
class _Trips extends SavedTripsNotifier {
  final saved = <TripPlan>[];

  @override
  Future<List<TripPlan>> build() async => const [];

  @override
  Future<TripPlan> updatePlan(TripPlan plan) async {
    saved.add(plan);
    return plan;
  }
}

Future<void> _pump(WidgetTester tester, {TripPlan? plan}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dayOpeningHoursProvider.overrideWith((ref, _) async => const {}),
        placePhotosProvider.overrideWith((ref, _) async => const []),
        directionsServiceProvider.overrideWithValue(_NoRoutes()),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: ItineraryDetailScreen(plan: plan ?? _plan),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

/// The Plan list (vertical), scrolled until [finder] is built and shown:
/// the trip summary and the reorder row sit above the stops.
Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );

void main() {
  // Hidden in the app for now (see FeatureFlags); these tests cover the
  // screens as they look with it on.
  setUp(() {
    FeatureFlags.xp = true;
  });
  tearDown(() {
    FeatureFlags.xp = false;
  });
  testWidgets('one main action: go to the next stop not done', (tester) async {
    await _pump(tester);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Essentials'), findsOneWidget);
    expect(find.text('Saved on this phone'), findsOneWidget);
    expect(find.text('Go to stop 2: Kashi Vishwanath'), findsOneWidget);
    expect(find.text('+70 XP when you get there'), findsOneWidget);
    // No per-row Go buttons or tiny reorder icons any more.
    expect(find.textContaining('XP · Go'), findsNothing);
    expect(find.byTooltip('Move up'), findsNothing);
    // Rows are comfortably tappable.
    final row = find.byKey(const ValueKey('stop-b'));
    await _scrollTo(tester, row);
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
  });

  testWidgets('before the trip the main action is getting ready', (
    tester,
  ) async {
    await _pump(
      tester,
      plan: _plan.copyWith(
        startDate: DateTime.now().add(const Duration(days: 20)),
      ),
    );
    expect(find.textContaining('Go to stop'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('get-ready')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Getting there & back'), findsOneWidget);
    expect(find.byKey(const ValueKey('get-ready')), findsNothing);
  });

  testWidgets('a stop opens a sheet with its details and edits', (
    tester,
  ) async {
    await _pump(tester);
    await _scrollTo(tester, find.byKey(const ValueKey('stop-b')));
    await tester.tap(find.byKey(const ValueKey('stop-b')));
    await tester.pumpAndSettle();
    expect(find.text('About Kashi Vishwanath.'), findsOneWidget);
    expect(find.text('Mark done'), findsOneWidget);
    expect(find.text('Move earlier'), findsOneWidget);
    expect(find.text('Move later'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('Go here · +70 XP'), findsOneWidget);
  });

  testWidgets('an empty day offers to plan it, with no dead Go button', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Day 2'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nothing planned for this day'), findsOneWidget);
    expect(find.text('Plan this day'), findsOneWidget);
    expect(find.textContaining('Go to stop'), findsNothing);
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

  group('reorder (360 dp, text 1.3x)', () {
    final longNames = _plan.copyWith(
      days: [
        _plan.days.first.copyWith(
          stops: [
            _stop('a', 'Shri Kashi Vishwanath Temple and Corridor Complex'),
            _stop('b', 'Dashashwamedh Ghat Evening Ganga Aarti Viewpoint'),
            _stop('c', 'Ramnagar Fort Museum'),
          ],
        ),
        _plan.days.last,
      ],
    );

    Future<void> pumpSmall(WidgetTester tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dayOpeningHoursProvider.overrideWith((ref, _) async => const {}),
            placePhotosProvider.overrideWith((ref, _) async => const []),
            directionsServiceProvider.overrideWithValue(_NoRoutes()),
            savedTripsListProvider.overrideWith(_Trips.new),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: ItineraryDetailScreen(plan: longNames),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    /// Every handle and chevron lies inside its stop's card.
    void expectInsideCards(WidgetTester tester, Finder icons) {
      final count = icons.evaluate().length;
      expect(count, greaterThan(0));
      for (var i = 0; i < count; i++) {
        final one = icons.at(i);
        final icon = tester.getRect(one);
        final card = tester.getRect(
          find.ancestor(of: one, matching: find.byType(Material)).first,
        );
        expect(card.contains(icon.topLeft), isTrue);
        expect(card.contains(icon.bottomRight - const Offset(0.1, 0.1)), isTrue);
      }
    }

    Future<void> scrollTo(WidgetTester tester, Finder finder) =>
        _scrollTo(tester, finder);

    testWidgets('no handles until Reorder; then one per stop, in the card', (
      tester,
    ) async {
      await pumpSmall(tester);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
      expect(tester.takeException(), isNull);

      await scrollTo(tester, find.text('Reorder'));
      await tester.tap(find.text('Reorder'));
      await tester.pump(const Duration(milliseconds: 300));
      await scrollTo(tester, find.byIcon(Icons.drag_handle_rounded).last);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(3));
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      expect(tester.takeException(), isNull);
      expectInsideCards(tester, find.byIcon(Icons.drag_handle_rounded));
      // The handles are comfortable to grab.
      expect(
        tester.getSize(find.byIcon(Icons.drag_handle_rounded).first).width,
        greaterThanOrEqualTo(24),
      );

      await scrollTo(tester, find.text('Done'));
      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
      await scrollTo(tester, find.byIcon(Icons.chevron_right_rounded).first);
      expectInsideCards(tester, find.byIcon(Icons.chevron_right_rounded));
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging a handle changes the order', (tester) async {
      await pumpSmall(tester);
      await scrollTo(tester, find.text('Reorder'));
      await tester.tap(find.text('Reorder'));
      await tester.pump(const Duration(milliseconds: 300));
      final handle = find.byIcon(Icons.drag_handle_rounded).first;
      await scrollTo(tester, handle);
      await tester.pump();
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      final rowHeight = tester
          .getSize(find.byKey(const ValueKey('reorder-a')))
          .height;
      await gesture.moveBy(Offset(0, rowHeight * 1.6));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();
      final first = tester.getTopLeft(
        find.byKey(const ValueKey('reorder-b')),
      );
      final moved = tester.getTopLeft(
        find.byKey(const ValueKey('reorder-a')),
      );
      expect(moved.dy, greaterThan(first.dy));
    });
  });
}

