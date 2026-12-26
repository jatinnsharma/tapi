import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/router/page_not_found.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/transit/domain/drive_time.dart';

const _chitkul = LatLng(31.3512, 78.4360);
const _kaza = LatLng(32.2276, 78.0710);
const _delhi = LatLng(28.6139, 77.2090);
const _jaipur = LatLng(26.9124, 75.7873);
const _manali = LatLng(32.2432, 77.1892);

double _hours(LatLng from, LatLng to, double km, double routedHours) =>
    realDriveTime(
      meters: km * 1000,
      routed: Duration(minutes: (routedHours * 60).round()),
      from: from,
      to: to,
    ).inMinutes /
    60;

void main() {
  // The kilometres and hours are what the routing server answers (December
  // 2026); the ranges are what the drives take in real life.
  test('hill roads take as long as they really do', () {
    expect(_hours(_chitkul, _kaza, 258, 3.3), inInclusiveRange(8.5, 10));
    expect(_hours(_delhi, _manali, 534, 7.1), inInclusiveRange(11, 14.5));
  });

  test('the plains stay as they are, and slower answers stand', () {
    expect(_hours(_delhi, _jaipur, 285, 3.6), inInclusiveRange(4.5, 5.5));
    // Across town in traffic.
    expect(_hours(_delhi, _delhi, 6, 0.5), 0.5);
    expect(_hours(_chitkul, _kaza, 258, 12), 12);
  });

  testWidgets('an address the app does not have offers the way home', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/no-such-page',
      errorBuilder: (_, _) => const PageNotFoundScreen(),
      routes: [
        GoRoute(path: '/explore', builder: (_, _) => const Text('Home')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    );
    await tester.pumpAndSettle();
    expect(find.text('This page isn\'t here'), findsOneWidget);
    expect(find.textContaining('GoException'), findsNothing);
    await tester.tap(find.text('Go to Home'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });
}
