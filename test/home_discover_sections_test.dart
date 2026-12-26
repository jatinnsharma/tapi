import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/features/explore/data/city_repository.dart';
import 'package:real_world_exploration/features/explore/domain/season_picks.dart';
import 'package:real_world_exploration/features/home/home_discover_sections.dart';

const _delhi = LatLng(28.6139, 77.2090);

Future<void> _pump(WidgetTester tester, Widget child) async {
  // The city list is big enough that the bundle decodes it off the test's
  // fake clock, so load it for real first.
  final cities = CityRepository();
  await tester.runAsync(cities.getCities);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [cityRepositoryProvider.overrideWithValue(cities)],
      child: MaterialApp(
        home: Scaffold(body: ListView(children: [child])),
      ),
    ),
  );
  // Bundled JSON loads off the first frame.
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  test('every month has a season with city kinds', () {
    for (var m = 1; m <= 12; m++) {
      expect(seasonFor(m).categories, isNotEmpty, reason: 'month $m');
    }
    expect(seasonFor(12).categories, contains('beach'));
    expect(seasonFor(5).categories, contains('hill_station'));
  });

  testWidgets('quick actions name each tool', (tester) async {
    await _pump(tester, const HomeQuickActions());
    for (final label in ['Trip planner', 'When can I go?', 'Wishlist']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
  });

  testWidgets('weekend getaways: only cities 80 to 350 km away', (
    tester,
  ) async {
    await _pump(tester, const WeekendGetawaysSection(from: _delhi));
    expect(find.text('Weekend getaways'), findsOneWidget);
    // Alwar is about 130 km from Delhi; Gurugram (25 km) is too close.
    expect(find.text('Alwar & Sariska'), findsOneWidget);
    expect(find.text('Gurugram'), findsNothing);
  });

  testWidgets('weekend getaways hide without a location', (tester) async {
    await _pump(tester, const WeekendGetawaysSection(from: null));
    expect(find.text('Weekend getaways'), findsNothing);
  });

  testWidgets('seasonal picks are named for the month', (tester) async {
    await _pump(
      tester,
      SeasonalPicksSection(from: _delhi, now: DateTime(2026, 12, 12)),
    );
    expect(find.text('Good in December'), findsOneWidget);
  });

  testWidgets('a vibe chip switches the cities shown', (tester) async {
    await _pump(tester, const ExploreByVibeSection(from: _delhi));
    expect(find.text('Explore by vibe'), findsOneWidget);
    // Hills first: Lansdowne is the nearest hill station to Delhi.
    expect(find.text('Lansdowne'), findsOneWidget);

    await tester.tap(find.text('Heritage'));
    await tester.pump();
    expect(find.text('Lansdowne'), findsNothing);
  });

  testWidgets('fog heads-up on the northern plains in December', (
    tester,
  ) async {
    await _pump(
      tester,
      SeasonHeadsUpSection(from: _delhi, now: DateTime(2026, 12, 12)),
    );
    expect(find.text('Fog'), findsOneWidget);
  });

  testWidgets('no heads-up when nothing applies', (tester) async {
    await _pump(
      tester,
      SeasonHeadsUpSection(from: _delhi, now: DateTime(2026, 3, 10)),
    );
    expect(find.text('Heads-up this season'), findsNothing);
  });
}
