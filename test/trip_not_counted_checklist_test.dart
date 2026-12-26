import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/config/feature_flags.dart';
import 'package:real_world_exploration/features/tracking/domain/adventure_session.dart';
import 'package:real_world_exploration/features/tracking/presentation/trip_not_counted_checklist.dart';

void main() {
  // Hidden in the app for now (see FeatureFlags); these tests cover the
  // screens as they look with it on.
  setUp(() {
    FeatureFlags.xp = true;
  });
  tearDown(() {
    FeatureFlags.xp = false;
  });
  testWidgets(
    'TripNotCountedChecklist displays failed checklist when too short',
    (tester) async {
      final session = AdventureSession(
        id: 'test-session-1',
        title: 'Short Walk',
        startedAt: DateTime.now().subtract(const Duration(minutes: 1)),
        endedAt: DateTime.now(),
        status: AdventureStatus.unverified,
        trekMeters: 50,
        trekSeconds: 60,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripNotCountedChecklist(
              session: session,
              xpNotice: 'This trip had too little trekking to count.',
            ),
          ),
        ),
      );

      expect(find.text('What a trip needs to count'), findsOneWidget);
      expect(find.text('At least 200 m on foot (you walked 50 m)'), findsOneWidget);
      // The rules come from TripGuard, so the copy can't drift from them.
      expect(find.text('At least 2 minutes on foot (yours: 1 min 0 s)'), findsOneWidget);
      expect(find.text('How XP works'), findsOneWidget);

      // Tap "How XP works" to ensure modal opens
      await tester.tap(find.text('How XP works'));
      await tester.pumpAndSettle();

      expect(find.text('How Tabi XP works'), findsOneWidget);
      expect(find.text('Minimum 200 m & 2 minutes'), findsOneWidget);
      expect(find.textContaining('up to 1,500 XP a day'), findsOneWidget);
      expect(find.textContaining('at least 100 meters away'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('How Tabi XP works'), findsNothing);
    },
  );
}
